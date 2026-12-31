import Foundation
import AxiomMath
import AxiomDocument

/// A single action evaluates every right-hand side against the same immutable
/// prior workspace. Applying results only happens after parsing and evaluation
/// succeed, so an error never publishes half an action.
enum WorkspaceActions {
    private enum Step: Hashable { case list(Int), matrix(Int, Int) }
    private enum Selector { case list(MathExpression), matrix(MathExpression, MathExpression) }
    private struct Target { let name: String; let selectors: [Selector] }
    private struct Write { let path: [Step]; let value: EvaluatedMathValue }
    private final class WriteNode {
        var value: EvaluatedMathValue?
        var children: [Step:WriteNode] = [:]
    }
    private struct Update { let name: String; let original: EvaluatedMathValue; let tree: WriteNode }
    private struct TableColumn { let block: Int; let column: Int }

    static func perform(_ source: String, in document: WorkspaceDocument, context: WorkspaceActionContext, mathModules: [any MathFunctionModule]) throws -> WorkspaceDocument {
        _ = try document.validated()
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let evaluation = try ActionEventEvaluation(engine: engine, document: document, context: context)
        let program = try ActionProgram(source, document: document)
        try program.validate(using: engine)
        let actions = try program.assignments(using: evaluation)
        var updates: [Update] = []
        var positions: [String:Int] = [:]
        var writeCount = 0, nodeCount = 0
        for action in actions {
            try Task.checkCancellation()
            let target = try parseTarget(action.target, engine: engine)
            guard action.locals[target.name] == nil, context.bindings[target.name] == nil else {
                throw AutomationError.invalidArgument("Action parameters and event inputs are read-only; assign a document variable instead of " + target.name)
            }
            let value = try evaluation.evaluate(action.expression, locals: action.locals, namespace: action.namespace + "/rhs")
            let original = target.selectors.isEmpty ? nil : try engine.evaluated(.symbol(target.name))
            let resolvedWrites = try writes(target, value: value, original: original) { expression, position in
                try evaluation.evaluate(expression, locals: action.locals, namespace: action.namespace + "/index" + String(position)).value
            }
            if resolvedWrites.isEmpty { continue }
            let position: Int
            if let existing = positions[target.name] { position = existing }
            else {
                position = updates.count; positions[target.name] = position
                updates.append(.init(name: target.name, original: original ?? value, tree: WriteNode()))
            }
            for write in resolvedWrites {
                writeCount += 1
                if writeCount & 1023 == 0 { try Task.checkCancellation() }
                guard writeCount <= 100_000 else { throw MathError.resourceLimit("An action may replace at most 100000 collection entries") }
                try insert(write, into: updates[position].tree, name: target.name, nodeCount: &nodeCount)
            }
        }
        var result = document
        result.actionState = evaluation.nextState
        var expected: [String:EvaluatedMathValue] = [:]
        var tableUpdates: [Int:[Int:[Double]]] = [:]
        for update in updates {
            let evaluated = try applying(update.tree, to: update.original)
            let value = evaluated.value
            try validateTargetName(update.name, document: document)
            if let column = try tableColumn(update.name, document: document) {
                guard let list = value.listValue else { throw AutomationError.invalidArgument("A table column action requires a list: " + update.name) }
                let numbers = try list.map { try binary64Storage($0, target: "table column " + update.name) }
                tableUpdates[column.block, default: [:]][column.column] = numbers
                expected[update.name] = .init(.list(numbers.map(MathValue.real)))
            } else {
                result = try replacing(update.name, evaluated: evaluated, in: result, context: engine)
                expected[update.name] = hasSlider(update.name, document: document) ? .init(.real(try value.requireReal())) : evaluated
            }
        }
        for (block, columns) in tableUpdates {
            try Task.checkCancellation()
            guard var table = result.blocks[block].table, let count = columns.values.first?.count,
                  columns.values.allSatisfy({ $0.count == count }) else { throw AutomationError.invalidArgument("Simultaneously assigned table columns must have equal lengths") }
            if count != table.rows.count {
                guard columns.count == table.columns.count else { throw AutomationError.invalidArgument("Changing a table's row count requires every column to be assigned a list of the same length in the same action") }
                table.rows = Array(repeating: Array(repeating: "", count: table.columns.count), count: count)
            }
            for (column, values) in columns {
                for row in values.indices { table.rows[row][column] = String(values[row]) }
            }
            result.blocks[block].table = table
        }
        let candidate = try result.validated()
        // Constructors can refer to globals that this same action changes.
        // Verify the final workspace, not only each literal in the prior one.
        let finalEngine = try WorkspaceEvaluator.makeEngine(candidate, mathModules: mathModules).0
        try WorkspaceSliders.validate(candidate, engine: finalEngine)
        for (name, value) in expected {
            try Task.checkCancellation()
            let actual = try finalEngine.evaluated(.symbol(name))
            guard actual.value == value.value, actual.origin == value.origin else {
                throw AutomationError.notSupported("The action's editable representation changes the value, type or angle source of " + name + " in the resulting workspace")
            }
        }
        return candidate
    }

    private static func replacing(_ name: String, evaluated: EvaluatedMathValue, in document: WorkspaceDocument, context: MathEngine) throws -> WorkspaceDocument {
        let value = evaluated.value
        try validateTargetName(name, document: document)
        if let result = try WorkspaceGeometryBindings.replacing(name, value: value, in: document, context: context) { return result }
        let definitions = document.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition).filter { $0.name == name && $0.parameters == nil }
        let hadScalarMirror = document.variables.keys.contains { MathEngine.canonicalIdentifier($0) == name }
        let stored: EvaluatedMathValue
        var result = document
        if hasSlider(name, document: document) {
            // Sliders are explicitly binary64 controls with visible bounds.
            let number = try binary64Storage(value, target: "slider " + name)
            result = try WorkspaceEvaluator.replacingVariableUnchecked(name, value: number, in: document)
            if definitions.isEmpty { return result }
            stored = .init(.real(number))
        } else {
            stored = evaluated
            // Explicit document variables already preserve the binary64 type.
            // Source definitions must go through the typed literal path below.
            if case .real(let number) = value, definitions.isEmpty, !evaluated.hasSource {
                return try WorkspaceEvaluator.replacingVariableUnchecked(name, value: number, in: document)
            }
        }
        let source = try literal(stored.value, evaluated: stored)
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("An assigned value exceeds the one-megabyte editable-expression limit") }
        // A user can redefine constructor names. Verify the actual current
        // engine rather than writing source whose meaning would silently differ.
        let actual = try context.evaluated(context.parse(source))
        guard actual.value == stored.value, actual.origin == stored.origin else {
            throw AutomationError.notSupported("This action value cannot be represented exactly by editable source in the current function context")
        }
        for key in Array(result.variables.keys) where MathEngine.canonicalIdentifier(key) == name { result.variables.removeValue(forKey: key) }
        // Retain a pre-existing scalar/control mirror only when binary64 stores
        // exactly the same number. The editable typed source remains authoritative.
        // An exact 1/3 or out-of-range integer must not be rounded for this mirror.
        if hadScalarMirror || hasSlider(name, document: document) {
            switch stored.value {
            case .real(let number): result.variables[name] = number
            case .exact:
                if let number = try? binary64Storage(stored.value, target: "scalar mirror " + name) { result.variables[name] = number }
            default: break
            }
        }
        var changed = false
        for index in result.blocks.indices where result.blocks[index].enabled {
            guard let definition = WorkspaceEvaluator.definition(result.blocks[index]), definition.parameters == nil, definition.name == name else { continue }
            result.blocks[index].source = name + "=" + source
            result.blocks[index].isValueDefinition = true
            changed = true
        }
        if !changed { result.blocks.append(MathBlock(source: name + "=" + source, isValueDefinition: true)) }
        return try result.validated()
    }

    private static func hasSlider(_ name: String, document: WorkspaceDocument) -> Bool {
        document.blocks.contains { $0.enabled && $0.kind == .slider && $0.slider.map { MathEngine.canonicalIdentifier($0.variable) == name } == true }
    }
    private static func validateTargetName(_ name: String, document: WorkspaceDocument) throws {
        let variableBound = document.variables.keys.contains { MathEngine.canonicalIdentifier($0) == name }
        let valueBound = document.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition).contains { $0.name == name && $0.parameters == nil }
        let columnBound = document.blocks.contains { block in
            guard block.enabled, block.kind == .table, let table = block.table else { return false }
            return table.columns.contains { MathEngine.canonicalIdentifier($0) == name }
        }
        let geometryBound = try WorkspaceGeometryBindings.target(name, in: document) != nil
        let explicitlyBound = variableBound || valueBound || columnBound || geometryBound || hasSlider(name, document: document)
        guard !MathEngine.builtinConstantNames.contains(name) || explicitlyBound else {
            throw AutomationError.invalidArgument("An action cannot replace the unshadowed mathematical constant " + name)
        }
        guard !document.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition).contains(where: { $0.name == name && $0.parameters != nil }) else {
            throw AutomationError.invalidArgument("An action target must be a value, not the function " + name)
        }
    }
    private static func binary64Storage(_ value: MathValue, target: String) throws -> Double {
        let number = try value.requireReal()
        if case .exact(let exact) = value, exact != (try Rational(exactBinary64: number)) {
            throw AutomationError.invalidArgument("This exact action result cannot be stored in the binary64 " + target + "; use a value definition for exact arithmetic")
        }
        return number
    }
    private static func tableColumn(_ name: String, document: WorkspaceDocument) throws -> TableColumn? {
        var matches: [TableColumn] = []
        for (block, value) in document.blocks.enumerated() where value.enabled && value.kind == .table {
            guard let table = value.table else { continue }
            for (column, spelling) in table.columns.enumerated() where MathEngine.canonicalIdentifier(spelling) == name {
                matches.append(.init(block: block, column: column))
            }
        }
        guard !matches.isEmpty else { return nil }
        guard matches.count == 1, !hasSlider(name, document: document),
              !document.variables.keys.contains(where: { MathEngine.canonicalIdentifier($0) == name }),
              !document.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition).contains(where: { $0.name == name }) else {
            throw AutomationError.invalidArgument("The table column action target is ambiguous: " + name)
        }
        return matches[0]
    }

    /// Target syntax uses the shared parser. Index expressions are evaluated
    /// by the same prior-state engine as right-hand sides, never after writes.
    private static func parseTarget(_ source: String, engine: MathEngine) throws -> Target {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let bracket = text.firstIndex(of: "[") else {
            return .init(name: try MathEngine.validatedIdentifier(text), selectors: [])
        }
        let name = try MathEngine.validatedIdentifier(String(text[..<bracket]))
        var selectors: [Selector] = []
        func visit(_ expression: MathExpression) throws {
            if case .symbol(let spelling) = expression, MathEngine.canonicalIdentifier(spelling) == name { return }
            guard case .call(let function, let args) = expression else { throw AutomationError.invalidArgument("An action target is a variable, list index or matrix cell") }
            switch function.lowercased() {
            case "at" where args.count == 2:
                try visit(args[0]); selectors.append(.list(args[1]))
            case "matrixat" where args.count == 3:
                try visit(args[0]); selectors.append(.matrix(args[1],args[2]))
            case "builtin" where args.count == 4 && args[0] == .symbol("matrixAt"):
                try visit(args[1]); selectors.append(.matrix(args[2],args[3]))
            default: throw AutomationError.notSupported("Action indexing supports list entries and matrix cells with both indices; replace a complete value for other selections")
            }
        }
        try visit(engine.parse(text))
        return .init(name: name, selectors: selectors)
    }
    private static func index(_ value: MathValue, count: Int) throws -> Int {
        if case .exact(let number) = value {
            guard number.isInteger, let integer = number.numerator.int64Value, integer >= 1, integer <= Int64(count) else {
                throw AutomationError.invalidArgument("Action indices are one-based integers within the existing collection")
            }
            return Int(integer) - 1
        }
        let number = try value.requireReal()
        guard number.rounded() == number, number >= 1, number <= Double(count) else {
            throw AutomationError.invalidArgument("Action indices are one-based integers within the existing collection")
        }
        return Int(number) - 1
    }
    private static func indices(_ value: MathValue, count: Int) throws -> (positions: [Int], multiple: Bool) {
        guard let list = value.listValue else { return ([try index(value, count: count)], false) }
        if list.allSatisfy({ if case .boolean = $0 { return true }; return false }) {
            guard list.count == count else { throw AutomationError.invalidArgument("An action's Boolean index filter must match the list length") }
            let positions = list.indices.filter { if case .boolean(let selected) = list[$0] { return selected }; return false }
            return (positions, true)
        }
        return (try list.map { try index($0, count: count) }, true)
    }
    private static func writes(_ target: Target, value: EvaluatedMathValue, original: EvaluatedMathValue?, evaluate: (MathExpression, Int) throws -> MathValue) throws -> [Write] {
        guard !target.selectors.isEmpty else { return [.init(path: [], value: value)] }
        guard var current = original?.value else { throw AutomationError.invalidArgument("An indexed action target must already exist") }
        var path: [Step] = []
        for (offset, selector) in target.selectors.enumerated() {
            let final = offset == target.selectors.count - 1
            switch selector {
            case .list(let expression):
                guard let list = current.listValue else { throw AutomationError.invalidArgument("A list index target requires a list") }
                let selected = try indices(evaluate(expression, offset * 2), count: list.count)
                if !final {
                    guard !selected.multiple, let position = selected.positions.first else { throw AutomationError.notSupported("Only scalar intermediate indices are supported in a nested action target") }
                    path.append(.list(position)); current = list[position]
                } else {
                    let replacements: [EvaluatedMathValue]
                    if selected.multiple, let values = value.value.listValue {
                        guard values.count == selected.positions.count else { throw AutomationError.invalidArgument("An indexed replacement list must match the number of selected entries") }
                        replacements = try value.members()
                    } else { replacements = Array(repeating: value, count: selected.positions.count) }
                    return zip(selected.positions,replacements).map { entry in
                        .init(path: path + [.list(entry.0)], value: entry.1)
                    }
                }
            case .matrix(let rowExpression, let columnExpression):
                guard let matrix = current.matrixValue else { throw AutomationError.invalidArgument("A matrix cell target requires a typed matrix") }
                let row = try index(evaluate(rowExpression, offset * 2), count: matrix.rowCount)
                let column = try index(evaluate(columnExpression, offset * 2 + 1), count: matrix.columnCount)
                path.append(.matrix(row,column))
                if final { return [.init(path: path, value: value)] }
                current = matrix[row,column]
            }
        }
        return []
    }
    private static func insert(_ write: Write, into root: WriteNode, name: String, nodeCount: inout Int) throws {
        var node = root
        for step in write.path {
            guard node.value == nil else { throw AutomationError.invalidArgument("An action writes overlapping targets in " + name) }
            if let existing = node.children[step] { node = existing }
            else {
                nodeCount += 1
                guard nodeCount <= 250_000 else { throw MathError.resourceLimit("Action target paths exceed 250000 nodes") }
                let child = WriteNode(); node.children[step] = child; node = child
            }
        }
        guard node.value == nil, node.children.isEmpty else { throw AutomationError.invalidArgument("An action writes overlapping targets in " + name) }
        node.value = write.value
    }
    private static func applying(_ node: WriteNode, to input: EvaluatedMathValue) throws -> EvaluatedMathValue {
        try Task.checkCancellation()
        if let replacement = node.value { return replacement }
        if input.value.listValue != nil {
            var values = try input.members()
            for (step,child) in node.children {
                guard case .list(let position) = step, values.indices.contains(position) else { throw AutomationError.invalidArgument("An action changed the shape of another indexed target") }
                values[position] = try applying(child, to: values[position])
            }
            return .list(values)
        }
        if let matrix = input.value.matrixValue {
            var values = matrix.values
            for (step,child) in node.children {
                guard case .matrix(let row,let column) = step, values.indices.contains(row), values[row].indices.contains(column) else {
                    throw AutomationError.invalidArgument("An action changed the shape of another matrix target")
                }
                let replacement = try applying(child, to: .init(values[row][column]))
                // Matrix cells have the same numeric boundary as the
                // matrix constructor. A list keeps individual angle sources.
                values[row][column] = replacement.value
            }
            return .init(.matrix(try MathMatrix(values)))
        }
        throw AutomationError.invalidArgument("An indexed target must be a list or typed matrix")
    }

    /// The portable document keeps actual math source, not display-rounded
    /// strings or base64 state. Exact rationals and nested value kinds survive
    /// reopen, agent calls and undo without a second calculation language.
    static func literal(_ value: MathValue, depth: Int = 0, evaluated: EvaluatedMathValue? = nil) throws -> String {
        var source = "", remaining = 1_000_000
        func append(_ text: String) throws {
            let count = text.utf8.count
            guard count <= remaining else { throw MathError.resourceLimit("An assigned value exceeds the one-megabyte editable-expression limit") }
            remaining -= count; source += text
        }
        func point(_ point: MathPoint, depth: Int) throws {
            try append("(")
            for (index, coordinate) in point.coordinates.enumerated() {
                if index > 0 { try append(",") }
                try emit(coordinate, depth: depth + 1)
            }
            try append(")")
        }
        func matrix(_ matrix: MathMatrix, depth: Int, builtin: Bool) throws {
            try append(builtin ? "builtin(matrix,[" : "matrix([")
            for (index, row) in matrix.values.enumerated() {
                if index > 0 { try append(",") }
                try emit(.list(row), depth: depth + 1)
            }
            try append("])")
        }
        func emit(_ value: MathValue, depth: Int, evaluated: EvaluatedMathValue? = nil) throws {
            try Task.checkCancellation()
            guard depth < 128 else { throw MathError.resourceLimit("Assigned value nesting exceeds 128") }
            if let source = try evaluated?.scalarSource(maximumBytes: remaining) {
                try append(source)
                return
            }
            switch value {
            case .exact(let number): try append("(" + number.description + ")")
            case .real(let number):
                guard number.isFinite else { throw MathError.domain("Actions require finite numerical values") }
                let positive = "real(complex(" + String(abs(number)) + ",0))"
                try append(number.sign == .minus ? "-(" + positive + ")" : positive)
            case .complex(let number):
                guard number.real.isFinite, number.imaginary.isFinite else { throw MathError.domain("Actions require finite complex components") }
                try append("complex("); try emit(.real(number.real), depth: depth + 1)
                try append(","); try emit(.real(number.imaginary), depth: depth + 1); try append(")")
            case .boolean(let value): try append(value ? "true" : "false")
            case .list(let values):
                let members = try evaluated?.members()
                try append("[")
                for (index, child) in values.enumerated() {
                    if index > 0 { try append(",") }
                    try emit(child, depth: depth + 1, evaluated: members?[index])
                }
                try append("]")
            case .point(let value): try point(value, depth: depth)
            case .matrix(let value): try matrix(value, depth: depth, builtin: false)
            case .color(let color): try append(color.description)
            case .tone(let tone):
                try append("builtin(tone,(" + tone.frequencySource.description + "),(" + tone.gainSource.description + "))")
            case .statisticalPlot(let plot):
                func scalar(_ value: MathValue) throws {
                    if case .real(let number) = value {
                        guard number.isFinite else { throw MathError.domain("Statistical plot actions require finite observations") }
                        let source = "builtin(real,builtin(complex," + String(abs(number)) + ",0))"
                        try append(number.sign == .minus ? "-(" + source + ")" : source)
                    } else { try emit(value, depth: depth + 1) }
                }
                try append("builtin(" + plot.kind.rawValue + ",[")
                for (index, value) in plot.data.enumerated() {
                    if index > 0 { try append(",") }
                    try scalar(value)
                }
                try append("]")
                if plot.kind != .boxplot { try append(","); try scalar(plot.binWidth) }
                try append(")")
            case .geometry(let geometry):
                let constructor = geometry.constructor
                let builtinArc = geometry.kind == .arc
                try append(builtinArc ? "builtin(" + constructor.name : constructor.name + "(")
                for (index, argument) in constructor.arguments.enumerated() {
                    if builtinArc || index > 0 { try append(",") }
                    if builtinArc, case .matrix(let value) = argument {
                        try matrix(value, depth: depth + 1, builtin: true)
                    } else { try emit(argument, depth: depth + 1) }
                }
                try append(")")
            case .distribution(let distribution): try append(distribution.description)
            case .spatial(let primitive):
                switch primitive {
                case .segment(let value):
                    try append("segment("); try point(value.start, depth: depth + 1); try append(",")
                    try point(value.end, depth: depth + 1); try append(")")
                case .vector(let value):
                    try append("vector("); try point(value.start, depth: depth + 1); try append(",")
                    try point(value.end, depth: depth + 1); try append(")")
                case .triangle(let value):
                    try append("triangle(")
                    for (index, vertex) in value.vertices.enumerated() {
                        if index > 0 { try append(",") }
                        try point(vertex, depth: depth + 1)
                    }
                    try append(")")
                case .sphere(let value):
                    try append("sphere("); try point(value.center, depth: depth + 1); try append(",")
                    try emit(value.radius, depth: depth + 1); try append(")")
                }
            case .regression, .regressionParameter, .inferenceTest, .confidenceInterval:
                throw AutomationError.notSupported("Fit and inference results retain their calculation provenance; an action may assign their source data or ordinary numerical/point/list values instead")
            }
        }
        try emit(value, depth: depth, evaluated: evaluated)
        return source
    }

}
