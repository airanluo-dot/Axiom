import Foundation
import AxiomMath
import AxiomDocument

/// A single action evaluates every right-hand side against the same immutable
/// prior workspace. Applying results only happens after parsing and evaluation
/// succeed, so an error never publishes half an action.
enum WorkspaceActions {
    struct Assignment { let target: String; let expression: String }
    private enum Step: Hashable { case list(Int), matrix(Int, Int) }
    private enum Selector { case list(MathExpression), matrix(MathExpression, MathExpression) }
    private struct Target { let name: String; let selectors: [Selector] }
    private struct Write { let path: [Step]; let value: MathValue }
    private final class WriteNode {
        var value: MathValue?
        var children: [Step:WriteNode] = [:]
    }
    private struct Update { let name: String; let original: MathValue; let tree: WriteNode }
    private struct TableColumn { let block: Int; let column: Int }

    static func perform(_ source: String, in document: WorkspaceDocument, mathModules: [any MathFunctionModule]) throws -> WorkspaceDocument {
        let engine = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
        let actions = try assignments(source, document: document)
        var updates: [Update] = []
        var positions: [String:Int] = [:]
        var writeCount = 0, nodeCount = 0
        for action in actions {
            try Task.checkCancellation()
            let target = try parseTarget(action.target, engine: engine)
            let value = try engine.evaluate(action.expression)
            let original = target.selectors.isEmpty ? nil : try engine.evaluate(.symbol(target.name))
            let resolvedWrites = try writes(target, value: value, original: original, engine: engine)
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
        if updates.isEmpty { return try document.validated() }
        var result = document
        var expected: [String:MathValue] = [:]
        var tableUpdates: [Int:[Int:[Double]]] = [:]
        for update in updates {
            let value = try applying(update.tree, to: update.original)
            try validateTargetName(update.name, document: document)
            if let column = try tableColumn(update.name, document: document) {
                guard let list = value.listValue else { throw AutomationError.invalidArgument("A table column action requires a list: " + update.name) }
                let numbers = try list.map { try binary64Storage($0, target: "table column " + update.name) }
                tableUpdates[column.block, default: [:]][column.column] = numbers
                expected[update.name] = .list(numbers.map(MathValue.real))
            } else {
                result = try replacing(update.name, value: value, in: result, context: engine)
                expected[update.name] = hasSlider(update.name, document: document) ? .real(try value.requireReal()) : value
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
        for (name, value) in expected {
            try Task.checkCancellation()
            guard try finalEngine.evaluate(.symbol(name)) == value else {
                throw AutomationError.notSupported("The action's editable representation changes the value or type of " + name + " in the resulting workspace")
            }
        }
        return candidate
    }

    static func replacing(_ name: String, value: MathValue, in document: WorkspaceDocument, context: MathEngine) throws -> WorkspaceDocument {
        try validateTargetName(name, document: document)
        let definitions = document.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition).filter { $0.name == name && $0.parameters == nil }
        let hadScalarMirror = document.variables.keys.contains { MathEngine.canonicalIdentifier($0) == name }
        let stored: MathValue
        var result = document
        if hasSlider(name, document: document) {
            // Sliders are explicitly binary64 controls with visible bounds.
            let number = try binary64Storage(value, target: "slider " + name)
            result = try WorkspaceEvaluator.replacingVariable(name, value: number, in: document)
            if definitions.isEmpty { return result }
            stored = .real(number)
        } else {
            stored = value
            // Explicit document variables already preserve the binary64 type.
            // Source definitions must go through the typed literal path below.
            if case .real(let number) = value, definitions.isEmpty {
                return try WorkspaceEvaluator.replacingVariable(name, value: number, in: document)
            }
        }
        let source = try literal(stored)
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("An assigned value exceeds the one-megabyte editable-expression limit") }
        // A user can redefine constructor names. Verify the actual current
        // engine rather than writing source whose meaning would silently differ.
        guard try context.evaluate(source) == stored else {
            throw AutomationError.notSupported("This action value cannot be represented exactly by editable source in the current function context")
        }
        for key in Array(result.variables.keys) where MathEngine.canonicalIdentifier(key) == name { result.variables.removeValue(forKey: key) }
        // Retain a pre-existing scalar/control mirror only when binary64 stores
        // exactly the same number. The editable typed source remains authoritative.
        // An exact 1/3 or out-of-range integer must not be rounded for this mirror.
        if hadScalarMirror || hasSlider(name, document: document) {
            switch stored {
            case .real(let number): result.variables[name] = number
            case .exact:
                if let number = try? binary64Storage(stored, target: "scalar mirror " + name) { result.variables[name] = number }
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
        let explicitlyBound = variableBound || valueBound || columnBound || hasSlider(name, document: document)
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
    private static func writes(_ target: Target, value: MathValue, original: MathValue?, engine: MathEngine) throws -> [Write] {
        guard !target.selectors.isEmpty else { return [.init(path: [], value: value)] }
        guard var current = original else { throw AutomationError.invalidArgument("An indexed action target must already exist") }
        var path: [Step] = []
        for (offset, selector) in target.selectors.enumerated() {
            let final = offset == target.selectors.count - 1
            switch selector {
            case .list(let expression):
                guard let list = current.listValue else { throw AutomationError.invalidArgument("A list index target requires a list") }
                let selected = try indices(engine.evaluate(expression), count: list.count)
                if !final {
                    guard !selected.multiple, let position = selected.positions.first else { throw AutomationError.notSupported("Only scalar intermediate indices are supported in a nested action target") }
                    path.append(.list(position)); current = list[position]
                } else {
                    let replacements: [MathValue]
                    if selected.multiple, let values = value.listValue {
                        guard values.count == selected.positions.count else { throw AutomationError.invalidArgument("An indexed replacement list must match the number of selected entries") }
                        replacements = values
                    } else { replacements = Array(repeating: value, count: selected.positions.count) }
                    return zip(selected.positions,replacements).map { entry in
                        .init(path: path + [.list(entry.0)], value: entry.1)
                    }
                }
            case .matrix(let rowExpression, let columnExpression):
                guard let matrix = current.matrixValue else { throw AutomationError.invalidArgument("A matrix cell target requires a typed matrix") }
                let row = try index(engine.evaluate(rowExpression), count: matrix.rowCount)
                let column = try index(engine.evaluate(columnExpression), count: matrix.columnCount)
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
    private static func applying(_ node: WriteNode, to value: MathValue) throws -> MathValue {
        try Task.checkCancellation()
        if let replacement = node.value { return replacement }
        if var values = value.listValue {
            for (step,child) in node.children {
                guard case .list(let position) = step, values.indices.contains(position) else { throw AutomationError.invalidArgument("An action changed the shape of another indexed target") }
                values[position] = try applying(child, to: values[position])
            }
            return .list(values)
        }
        if let matrix = value.matrixValue {
            var values = matrix.values
            for (step,child) in node.children {
                guard case .matrix(let row,let column) = step, values.indices.contains(row), values[row].indices.contains(column) else {
                    throw AutomationError.invalidArgument("An action changed the shape of another matrix target")
                }
                values[row][column] = try applying(child, to: values[row][column])
            }
            return .matrix(try MathMatrix(values))
        }
        throw AutomationError.invalidArgument("An indexed target must be a list or typed matrix")
    }

    /// The portable document keeps actual math source, not display-rounded
    /// strings or base64 state. Exact rationals and nested value kinds survive
    /// reopen, agent calls and undo without a second calculation language.
    static func literal(_ value: MathValue, depth: Int = 0) throws -> String {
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
        func emit(_ value: MathValue, depth: Int) throws {
            try Task.checkCancellation()
            guard depth < 128 else { throw MathError.resourceLimit("Assigned value nesting exceeds 128") }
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
                try append("[")
                for (index, child) in values.enumerated() {
                    if index > 0 { try append(",") }
                    try emit(child, depth: depth + 1)
                }
                try append("]")
            case .point(let value): try point(value, depth: depth)
            case .matrix(let matrix):
                try append("matrix([");
                for (index, row) in matrix.values.enumerated() {
                    if index > 0 { try append(",") }
                    try emit(.list(row), depth: depth + 1)
                }
                try append("])")
            case .color(let color): try append(color.description)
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
        try emit(value, depth: depth)
        return source
    }

    static func assignments(_ source: String, document: WorkspaceDocument) throws -> [Assignment] {
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("An action is limited to one megabyte of source") }
        var named: [String: [String]] = [:]
        for block in document.blocks where block.enabled && block.kind == .action {
            if let name = try? MathEngine.validatedIdentifier(block.title), !name.isEmpty { named[name, default: []].append(block.source) }
        }
        var active = Set<String>(), result: [Assignment] = [], expandedBytes = 0
        func expand(_ text: String, depth: Int) throws {
            try Task.checkCancellation()
            guard depth < 64, result.count < 1024 else { throw MathError.resourceLimit("An action supports at most 1024 assignments and 64 nested named actions") }
            let byteCount = text.utf8.count
            guard byteCount <= 1_000_000, byteCount <= 4_000_000 - expandedBytes else { throw MathError.resourceLimit("Expanded named-action processing exceeds its source budget") }
            expandedBytes += byteCount
            let normalized = text.replacingOccurrences(of: "→", with: "->").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = try stripGroup(normalized)
            let pieces = try split(body, separators: [",", ";"])
            if pieces.count > 1 { for piece in pieces { try expand(piece, depth: depth + 1) }; return }
            let arrow = try topLevelArrow(body)
            if let arrow {
                let target = String(body[..<arrow.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let expression = String(body[arrow.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !expression.isEmpty else { throw AutomationError.invalidArgument("An action assignment requires a right-hand expression") }
                guard !target.isEmpty else { throw AutomationError.invalidArgument("An action requires an assignment target") }
                result.append(.init(target: target, expression: expression)); return
            }
            let name = try MathEngine.validatedIdentifier(body)
            guard let definitions = named[name], definitions.count == 1 else { throw AutomationError.invalidArgument("Unknown or ambiguous named action: " + name) }
            guard active.insert(name).inserted else { throw AutomationError.invalidArgument("Named actions form a cycle at " + name) }
            try expand(definitions[0], depth: depth + 1)
            active.remove(name)
        }
        try expand(source, depth: 0)
        guard !result.isEmpty else { throw AutomationError.invalidArgument("An action requires at least one assignment") }
        return result
    }

    private static func stripGroup(_ source: String) throws -> String {
        var remaining = source
        for _ in 0..<128 {
            try Task.checkCancellation()
            guard remaining.first == "(", remaining.last == ")" else { return remaining }
            var depth = 0, complete = true
            for index in remaining.indices {
                let character = remaining[index]
                if character == "(" { depth += 1 }
                if character == ")" { depth -= 1 }
                if depth == 0, index != remaining.index(before: remaining.endIndex) { complete = false; break }
            }
            if !complete || depth != 0 { return remaining }
            remaining = String(remaining.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw MathError.resourceLimit("Action grouping exceeds 128 levels")
    }

    private static func split(_ source: String, separators: Set<Character>) throws -> [String] {
        var stack: [Character] = [], start = source.startIndex, parts: [String] = []
        var scanned = 0
        let pairs: [Character: Character] = [")": "(", "]": "[", "}": "{"]
        for index in source.indices {
            if scanned & 1023 == 0 { try Task.checkCancellation() }; scanned += 1
            let character = source[index]
            if "([{".contains(character) { stack.append(character) }
            else if let opening = pairs[character] {
                guard stack.popLast() == opening else { throw AutomationError.invalidArgument("Unbalanced delimiters in an action") }
            } else if stack.isEmpty, separators.contains(character) {
                parts.append(String(source[start..<index])); start = source.index(after: index)
            }
            guard stack.count <= 128 else { throw MathError.resourceLimit("Action expression nesting exceeds 128") }
        }
        guard stack.isEmpty else { throw AutomationError.invalidArgument("Unbalanced delimiters in an action") }
        parts.append(String(source[start...]))
        guard parts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw AutomationError.invalidArgument("An action contains an empty assignment") }
        return parts
    }

    private static func topLevelArrow(_ source: String) throws -> Range<String.Index>? {
        var depth = 0, found: Range<String.Index>?
        var index = source.startIndex, scanned = 0
        while index < source.endIndex {
            if scanned & 1023 == 0 { try Task.checkCancellation() }; scanned += 1
            let character = source[index], next = source.index(after: index)
            if "([{".contains(character) { depth += 1 }
            if ")]}".contains(character) { depth -= 1 }
            if depth == 0, character == "-", next < source.endIndex, source[next] == ">" {
                guard found == nil else { throw AutomationError.invalidArgument("An assignment must contain one top-level arrow") }
                found = index..<source.index(after: next)
            }
            index = next
        }
        return found
    }
}
