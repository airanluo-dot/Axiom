import Foundation
import AxiomMath
import AxiomDocument

public struct BlockEvaluation: Codable, Sendable {
    public var text: String
    public var value: MathValue?
    public var error: String?
    public var notes: [String]
    public var sourceRange: SourceSpan?
    public init(text: String, value: MathValue? = nil, error: String? = nil, notes: [String] = [], sourceRange: SourceSpan? = nil) { self.text = text; self.value = value; self.error = error; self.notes = notes; self.sourceRange = sourceRange }
}
public struct WorkspaceEvaluation: Sendable {
    public var results: [UUID: BlockEvaluation]
    public var variables: [String: Double]
    public var diagnostics: [String]
    public init(results: [UUID: BlockEvaluation], variables: [String: Double], diagnostics: [String]) { self.results = results; self.variables = variables; self.diagnostics = diagnostics }
}

public enum WorkspaceEvaluator {
    struct Definition {
        var name: String; var parameters: [String]?; var expression: String; var blockID: UUID
        var isGeometry: Bool = false
        var diagnosticLabel: String? = nil
    }
    private struct NumericTableColumn {
        let name: String
        let blockID: UUID
        let location: String
        let values: [Double]
    }
    /// A single assignment is separate from comparisons and implicit plot equations.
    static func definition(_ block: MathBlock) -> Definition? {
        guard block.kind == .expression, let equal = block.source.firstIndex(of: "=") else { return nil }
        let lhs = String(block.source[..<equal]).trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = String(block.source[block.source.index(after: equal)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rhs.hasPrefix("="), !lhs.contains("<"), !lhs.contains(">"), !lhs.contains("!") else { return nil }
        if let name = try? MathEngine.validatedIdentifier(lhs), block.isValueDefinition == true || !["x", "y", "z", "r", "rho"].contains(name) {
            return Definition(name: name, parameters: nil, expression: rhs, blockID: block.id)
        }
        if let open = lhs.firstIndex(of: "("), lhs.hasSuffix(")") {
            guard let name = try? MathEngine.validatedIdentifier(String(lhs[..<open])) else { return nil }
            let inside = lhs[lhs.index(after: open)..<lhs.index(before: lhs.endIndex)]
            guard let parameters = try? inside.split(separator: ",", omittingEmptySubsequences: false).map({ try MathEngine.validatedIdentifier(String($0)) }), !parameters.isEmpty else { return nil }
            return Definition(name: name, parameters: parameters, expression: rhs, blockID: block.id)
        }
        return nil
    }

    public static func makeEngine(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = [], deferScalarDefinitions: Bool = false) throws -> (MathEngine, [String: Double]) {
        try Task.checkCancellation()
        let built = build(document, mathModules: mathModules, evaluateScalarDefinitions: !deferScalarDefinitions)
        try Task.checkCancellation()
        if let resource = built.primaryResourceError { throw resource }
        if let diagnostic = built.diagnostics.first { throw AutomationError.invalidArgument(diagnostic) }
        return (built.engine, built.variables)
    }

    /// Syntax-aware editors need registered function names without evaluating
    /// values, fitting regressions, or triggering any document computation.
    public static func functionNames(in document: WorkspaceDocument) -> Set<String> {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let declared = document.blocks.filter(\.enabled).compactMap(definition)
            .filter { $0.parameters != nil }.map(\.name)
        return engine.functionNames.union(declared)
    }

    /// Dispatch identity is separate from the set of parseable names: defining
    /// sqrt does not change builtinNames ∪ declaredNames. A disabled declaration
    /// reserves its own name only while that declaration itself is displayed.
    public static func customFunctionNames(in document: WorkspaceDocument, including source: String? = nil) -> Set<String> {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let declared = document.blocks.filter(\.enabled).compactMap(definition)
            .filter { $0.parameters != nil }.map(\.name)
        var names = engine.customFunctionNames.union(declared)
        if let source, let name = declaredFunctionName(in: source) { names.insert(name) }
        return names
    }

    public static func declaredFunctionName(in source: String) -> String? {
        guard let declaration = definition(MathBlock(source: source)), declaration.parameters != nil else { return nil }
        return declaration.name
    }

    public static func sourceDefinitions(_ document: WorkspaceDocument) -> [String: String] {
        let grouped = Dictionary(grouping: document.blocks.filter(\.enabled).compactMap(definition), by: \.name)
        return grouped.compactMapValues { values in values.count == 1 && values[0].parameters == nil ? values[0].expression : nil }
    }

    /// Names available to syntax-only input tools. This shares declaration and
    /// table namespace rules with build, without resolving scalar expressions,
    /// geometry coordinates, dependencies, or regressions. A valid declaration
    /// may still have an evaluation error; solving reports that context error.
    static func declaredValueNames(in document: WorkspaceDocument) throws -> Set<String> {
        try Task.checkCancellation()
        var variables = (try? canonicalVariables(document.variables)) ?? [:]
        var sliderNames = Set<String>()
        for block in document.blocks where block.enabled && block.kind == .slider {
            guard let slider = block.slider, let name = try? MathEngine.validatedIdentifier(slider.variable),
                  sliderNames.insert(name).inserted else { continue }
            variables[name] = slider.value
        }
        var parser = MathEngine(angleMode: document.settings.angleMode == "degrees" ? .degrees : .radians)
        NumericalFunctionBridge.install(into: &parser)
        var declarations = document.blocks.filter(\.enabled).compactMap(definition)
        for block in document.blocks where block.enabled && block.kind == .geometry {
            do { declarations += try WorkspaceGeometryBindings.definitions(block, engine: parser) }
            catch is CancellationError { throw CancellationError() }
            catch { continue } // Invalid geometry publishes no definitions, as in build.
        }
        let grouped = Dictionary(grouping: declarations, by: \.name)
        // A geometry block is rejected as a unit when one of its symbols
        // conflicts. Its other names must not appear to be usable parameters.
        let rejectedGeometryBlocks = Set(declarations.filter {
            $0.isGeometry && (variables[$0.name] != nil || (grouped[$0.name]?.count ?? 0) > 1)
        }.map(\.blockID))
        var names = Set(variables.keys)
        names.formUnion(declarations.filter {
            $0.parameters == nil && grouped[$0.name]?.count == 1 && !rejectedGeometryBlocks.contains($0.blockID)
        }.map(\.name))
        let definitionNames = Set(grouped.keys), variableNames = Set(variables.keys)
        let columns = Dictionary(grouping: numericTableColumns(document), by: \.name)
        for (name, values) in columns where numericColumnConflict(values, definitionNames: definitionNames,
                                                                 variableNames: variableNames) == nil {
            names.insert(name)
        }
        return names
    }

    static func canonicalVariables(_ input: [String: Double]) throws -> [String: Double] {
        var result: [String: Double] = [:]
        for name in input.keys.sorted() {
            let canonical = try MathEngine.validatedIdentifier(name)
            guard result[canonical] == nil else { throw AutomationError.invalidArgument("Duplicate variable aliases: \(canonical)") }
            result[canonical] = input[name]
        }
        return result
    }

    private static func numericTableColumns(_ document: WorkspaceDocument) -> [NumericTableColumn] {
        var columns: [NumericTableColumn] = []
        for (blockIndex, block) in document.blocks.enumerated() where block.enabled && block.kind == .table {
            guard let table = block.table else { continue }
            for (index, name) in table.columns.enumerated() {
                // Text columns remain data. Empty numeric columns follow the
                // same numericColumn rule as nonempty columns in the evaluator.
                guard let values = try? table.numericColumn(index),
                      let canonical = try? MathEngine.validatedIdentifier(name) else { continue }
                let title = block.title.isEmpty ? "table at block \(blockIndex + 1)" : "table '\(block.title)' at block \(blockIndex + 1)"
                columns.append(.init(name: canonical, blockID: block.id,
                                     location: "\(title), column \(index + 1)", values: values))
            }
        }
        return columns
    }

    private static func numericColumnConflict(_ columns: [NumericTableColumn], definitionNames: Set<String>,
                                              variableNames: Set<String>) -> String? {
        guard let column = columns.first else { return nil }
        if columns.count > 1 {
            let locations = columns.map(\.location).joined(separator: "; ")
            return "Duplicate numeric table column or Unicode alias '\(column.name)': \(locations). Rename the conflicting columns; none of these columns is bound."
        }
        if definitionNames.contains(column.name) || variableNames.contains(column.name) {
            return "Numeric table column '\(column.name)' in \(column.location) conflicts with an explicit variable, slider or function definition. Rename the table column; it is not bound."
        }
        return nil
    }

    private static func build(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = [], evaluateScalarDefinitions: Bool = true) -> (engine: MathEngine, variables: [String: Double], definitions: [UUID: EvaluatedMathValue], diagnostics: [String], blockErrors: [UUID: BlockEvaluation], primaryResourceError: MathError?) {
        var engine = MathEngine(angleMode: document.settings.angleMode == "degrees" ? .degrees : .radians, randomSeed: UInt64(document.settings.randomSeed ?? "0") ?? 0)
        NumericalFunctionBridge.install(into: &engine)
        var variables: [String: Double] = [:]
        var values: [UUID: EvaluatedMathValue] = [:]; var diagnostics: [String] = []
        var blockErrors: [UUID: BlockEvaluation] = [:]
        var primaryResourceError: MathError?
        do { variables = try canonicalVariables(document.variables) }
        catch { diagnostics.append(error.localizedDescription) }
        for module in mathModules {
            do { try module.install(into: &engine) }
            catch { diagnostics.append("\(module.identifier): \(error.localizedDescription)") }
        }
        var sliderNames = Set<String>()
        for block in document.blocks where block.enabled && block.kind == .slider {
            if let s = block.slider {
                do {
                    let name = try MathEngine.validatedIdentifier(s.variable)
                    guard sliderNames.insert(name).inserted else { throw AutomationError.invalidArgument("Duplicate slider variable: \(name)") }
                    variables[name] = s.value
                } catch { diagnostics.append(error.localizedDescription); blockErrors[block.id] = .init(text: "", error: error.localizedDescription) }
            }
        }
        for (name, value) in variables { engine.setVariable(name: name, value: .real(value)) }
        var allDefinitions = document.blocks.filter(\.enabled).compactMap(definition)
        for block in document.blocks where block.enabled && block.kind == .geometry {
            do { allDefinitions += try WorkspaceGeometryBindings.definitions(block, engine: engine) }
            catch is CancellationError { return (engine, variables, values, diagnostics, blockErrors, primaryResourceError) }
            catch {
                let message = "Geometry \(block.title.isEmpty ? String(block.id.uuidString.prefix(8)) : block.title): " + error.localizedDescription
                diagnostics.append(message); blockErrors[block.id] = .init(text: "", error: message)
            }
        }
        let groupedDefinitions = Dictionary(grouping: allDefinitions, by: \.name)
        for definition in allDefinitions where definition.isGeometry && variables[definition.name] != nil {
            let message = "Geometry symbol '" + definition.name + "' conflicts with a variable or slider. Rename one binding."
            diagnostics.append(message); blockErrors[definition.blockID] = .init(text: "", error: message)
        }
        // Resolve the whole table namespace before binding any column. Otherwise
        // importing another x/y table silently changes every dependent expression.
        let groupedColumns = Dictionary(grouping: numericTableColumns(document), by: \.name)
        let definitionNames = Set(groupedDefinitions.keys), variableNames = Set(variables.keys)
        for name in groupedColumns.keys.sorted() {
            guard let columns = groupedColumns[name], let column = columns.first else { continue }
            if let message = numericColumnConflict(columns, definitionNames: definitionNames, variableNames: variableNames) {
                diagnostics.append(message)
                for blockID in Set(columns.map(\.blockID)) {
                    let previous = blockErrors[blockID]?.error
                    let combined = previous.map { $0 + "\n" + message } ?? message
                    blockErrors[blockID] = .init(text: "", error: combined)
                }
            } else {
                engine.setVariable(name: name, value: .list(column.values.map(MathValue.real)))
            }
        }
        for (name, values) in groupedDefinitions where values.count > 1 {
            let message = "Duplicate definition or Unicode alias: \(name)"
            diagnostics.append(message)
            for value in values { blockErrors[value.blockID] = .init(text: "", error: message) }
        }
        let definitions = allDefinitions.filter { groupedDefinitions[$0.name]?.count == 1 }
        do {
            try engine.defineAll(definitions.compactMap { d in
                guard let parameters = d.parameters else { return nil }
                return UserFunctionSource(name: d.name, parameters: parameters, expression: d.expression)
            })
        } catch {
            diagnostics.append(error.localizedDescription)
            for definition in definitions where definition.parameters != nil {
                blockErrors[definition.blockID] = .init(text: "", error: "Function definitions could not be registered: " + error.localizedDescription)
            }
        }
        let reservedNames = Set(allDefinitions.map(\.name)).union(groupedColumns.keys).union(variables.keys)
        WorkspaceRegressions.resolve(document, definitions: definitions, reservedNames: reservedNames,
            evaluateScalarDefinitions: evaluateScalarDefinitions, engine: &engine, variables: &variables,
            values: &values, diagnostics: &diagnostics, blockErrors: &blockErrors, primaryResourceError: &primaryResourceError)
        return (engine, variables, values, diagnostics, blockErrors, primaryResourceError)
    }

    public static func evaluate(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) -> WorkspaceEvaluation {
        let useDecimal = document.mode == .professional && document.settings.precision > 15
        var state = build(document, mathModules: mathModules, evaluateScalarDefinitions: !useDecimal)
        var results: [UUID: BlockEvaluation] = [:]
        if Task.isCancelled { return .init(results: results, variables: state.variables, diagnostics: state.diagnostics + ["Evaluation cancelled."]) }
        let definitions = sourceDefinitions(document)
        var decimalBindings: [String: String] = [:]
        for block in document.blocks where block.enabled {
            if Task.isCancelled { return .init(results: results, variables: state.variables, diagnostics: state.diagnostics + ["Evaluation cancelled."]) }
            if let error = state.blockErrors[block.id] { results[block.id] = error; continue }
            if block.kind == .geometry {
                do {
                    let geometry = try WorkspaceGeometryBindings.decode(block)
                    let snapshot = try WorkspaceGeometryBindings.snapshot(geometry, blockID: block.id, engine: state.engine)
                    let values = geometry.nodes.compactMap { snapshot.values[$0.id] }
                    results[block.id] = .init(text: "\(values.count) geometric objects; \(snapshot.bindings.count) shared symbols", value: .list(values),
                        notes: snapshot.renderErrors.keys.sorted().map { $0 + ": " + snapshot.renderErrors[$0]! })
                } catch { results[block.id] = .init(text: "", error: error.localizedDescription) }
                continue
            }
            if let d = definition(block), d.parameters != nil { results[block.id] = .init(text: block.source); continue }
            guard block.kind == .expression, !block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            do {
                if let value = state.definitions[block.id]?.value, let fit = value.regressionValue {
                    results[block.id] = .init(text: display(value, precision: document.effectivePrecision), value: value,
                        notes: fit.notes + ["Fitting and parameter uncertainty use binary64 numerical algorithms; extra decimal places do not increase their precision."])
                    state.engine.setVariable(name: "ans", value: value)
                    decimalBindings.removeValue(forKey: "ans")
                    continue
                }
                if document.mode == .professional && document.settings.precision > 15 {
                    let source = definition(block)?.expression ?? block.source
                    if let evaluated = try structuredResult(source, engine: state.engine, definitions: definitions) {
                        let value = evaluated.value
                        let note = value.isExact
                            ? "Exact rational structured arithmetic; the decimal-place setting applies to scalar decimal calculations."
                            : "Structured numerical and statistical values use binary64; the decimal-place setting does not increase their precision."
                        results[block.id] = .init(text: display(value), value: value, notes: [note])
                        state.engine.setEvaluatedVariable(name: "ans", result: evaluated)
                        decimalBindings.removeValue(forKey: "ans")
                        continue
                    }
                    let precise = try state.engine.highPrecision(source, digits: document.settings.precision, bindings: decimalBindings, definitions: definitions)
                    var notes = precise.notes
                    if (try? state.engine.parse(source).symbols.contains("ans")) == true { notes.append("ans uses the previous displayed decimal result.") }
                    results[block.id] = .init(text: precise.decimal, notes: notes)
                    decimalBindings["ans"] = precise.decimal
                    state.engine.setVariable(name: "ans", value: .exact(try Rational(decimal: precise.decimal)))
                    continue
                }
                let evaluated = try state.definitions[block.id] ?? state.engine.evaluated(state.engine.parse(block.source))
                state.engine.setEvaluatedVariable(name: "ans", result: evaluated)
                let value = evaluated.value
                results[block.id] = .init(text: display(value, precision: document.effectivePrecision), value: value)
            } catch {
                var range = (error as? MathError)?.sourceSpan
                if document.mode == .professional, document.settings.precision > 15,
                   (try? state.engine.parse(definition(block)?.expression ?? block.source)) != nil {
                    // A high-precision dependency may fail while parsing its own source.
                    // Its offsets must not be attached to the current block.
                    range = nil
                }
                if document.mode == .professional, document.settings.precision > 15, definition(block) != nil,
                   let equal = block.source.firstIndex(of: "="), let original = range {
                    let start = block.source.index(after: equal)
                    let rhs = block.source[start...]
                    let whitespace = rhs.prefix { $0.isWhitespace }.utf8.count
                    let offset = block.source[..<start].utf8.count + whitespace
                    range = SourceSpan(start: original.start + offset, end: original.end + offset)
                }
                results[block.id] = .init(text: "", error: error.localizedDescription, sourceRange: range)
            }
        }
        return .init(results: results, variables: state.variables, diagnostics: state.diagnostics)
    }

    /// Structured values keep their typed arithmetic when decimal scalar mode is
    /// selected. Dependencies are loaded only when the evaluator requests them;
    /// an unrelated exp(1000) definition therefore never overflows binary64 here.
    static func structuredValue(_ source: String, engine: MathEngine, definitions: [String: String]) throws -> MathValue? {
        try structuredResult(source, engine: engine, definitions: definitions)?.value
    }

    private static func structuredResult(_ source: String, engine: MathEngine, definitions: [String: String]) throws -> EvaluatedMathValue? {
        let expression = try engine.parse(source)
        var visited = Set<String>()
        func usesCollections(_ expression: MathExpression) throws -> Bool {
            switch expression {
            case .list: return true
            case .number, .real: return false
            case .symbol(let spelling):
                let name = MathEngine.canonicalIdentifier(spelling)
                if let value = engine.constants[name], value.listValue != nil || value.matrixValue != nil || value.pointValue != nil || value.spatialValue != nil || value.geometryValue != nil || value.colorValue != nil || value.toneValue != nil || value.statisticalPlotValue != nil || value.regressionValue != nil || value.distributionValue != nil || value.inferenceTestValue != nil || value.confidenceIntervalValue != nil { return true }
                guard visited.insert("variable:" + name).inserted, let source = definitions[name] else { return false }
                return try usesCollections(engine.parse(source))
            case .unary(_, let child): return try usesCollections(child)
            case .binary(let operation, let left, let right):
                if operation == "~" { return true }
                return try usesCollections(left) || usesCollections(right)
            case .call(let name, let arguments):
                if name == "builtin", case .symbol("tone")? = arguments.first { return true }
                if name == "tone" || ["histogram", "dotplot", "boxplot"].contains(name) { return true }
                if name == "builtin", case .symbol(let builtin)? = arguments.first,
                   ["histogram", "dotplot", "boxplot"].contains(builtin) { return true }
                if MathEngine.geometryFunctionNames.contains(name.lowercased()) { return true }
                if ["matrix", "identity", "zeros", "point", "segment", "triangle", "sphere", "vector", "midpoint", "rgb", "hsv", "okhsv", "oklab", "oklch", "range", "sequence", "repeat", "random", "shuffle", "normaldist", "tdist", "chisqdist", "uniformdist", "binomialdist", "poissondist", "geodist", "discretedist", "exponentialdist", "gammadist", "betadist", "fdist", "ztest", "ttest", "pairedttest", "slopetest", "zproptest", "chisqtest", "chisqgof"].contains(name) { return true }
                for argument in arguments { if try usesCollections(argument) { return true } }
                if visited.insert("function:" + name).inserted, let function = engine.userFunctions[name] { return try usesCollections(function.expression) }
                return false
            case .piecewise(let branches, let otherwise):
                for branch in branches { if try usesCollections(branch.condition) || usesCollections(branch.value) { return true } }
                return try otherwise.map(usesCollections) ?? false
            }
        }
        guard try usesCollections(expression) else { return nil }
        var evaluator = engine, resolving = Set<String>()
        var loaded = Set<String>()
        func evaluate(_ expression: MathExpression) throws -> EvaluatedMathValue {
            do { return try evaluator.evaluated(expression) }
            catch MathError.undefinedSymbol(let spelling) {
                let name = MathEngine.canonicalIdentifier(spelling)
                guard let source = definitions[name], !loaded.contains(name), resolving.insert(name).inserted else { throw MathError.undefinedSymbol(spelling) }
                guard resolving.count <= 256 else { throw MathError.resourceLimit("Structured dependency depth exceeds 256") }
                let value = try evaluate(evaluator.parse(source))
                resolving.remove(name); loaded.insert(name)
                evaluator.setEvaluatedVariable(name: name, result: value)
                return try evaluate(expression)
            }
        }
        return try evaluate(expression)
    }

    /// Formatting never changes the typed value or fabricates additional precision.
    /// Rational results retain their exact fraction representation.
    public static func display(_ value: MathValue, precision: Int = 15) -> String {
        let digits = min(15, max(1, precision))
        func real(_ number: Double) -> String { String(format: "%.*g", locale: Locale(identifier: "en_US_POSIX"), digits, number) }
        switch value {
        case .real(let number): return real(number)
        case .regressionParameter(let coefficient): return real(coefficient.estimate)
        case .regression(let fit):
            let coefficients = zip(fit.specification.parameterNames, fit.estimates).map { pair in pair.0 + " = " + real(pair.1) }.joined(separator: ", ")
            let status = fit.isPublishable ? (fit.specification.design == nil ? "local fit" : "linear fit") : "unpublished candidate"
            return coefficients + "; SSE = " + real(fit.sumSquaredErrors) + "; " + status
        case .complex(let number):
            if number.imaginary == 0 { return real(number.real) }
            if number.real == 0 { return real(number.imaginary) + "i" }
            return real(number.real) + (number.imaginary < 0 ? " - " : " + ") + real(abs(number.imaginary)) + "i"
        case .list(let values): return "[" + values.map { display($0, precision: digits) }.joined(separator: ", ") + "]"
        case .point(let point): return "(" + point.coordinates.map { display($0, precision: digits) }.joined(separator: ", ") + ")"
        case .spatial(let primitive): return primitive.description
        case .matrix(let matrix):
            let rows = matrix.values.map { "[" + $0.map { display($0, precision: digits) }.joined(separator: ", ") + "]" }
            return "matrix([" + rows.joined(separator: ", ") + "])"
        default: return value.description
        }
    }

    /// Actions update all right-hand sides against the same prior state.
    public static func performAction(_ source: String, in document: WorkspaceDocument, context: WorkspaceActionContext = .manual, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument {
        try WorkspaceActions.perform(source, in: document, context: context, mathModules: mathModules)
    }

    /// Syntax/arity validation without a fake tick or an unpublished evaluation.
    public static func validateAction(_ source: String, in document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws {
        _ = try document.validated()
        let engine = try makeEngine(document, mathModules: mathModules).0
        try ActionProgram(source, document: document).validate(using: engine)
    }

    /// A variable change updates its visible definition and slider as one document edit.
    public static func replacingVariable(_ originalName: String, value: Double, in document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument {
        let result = try replacingVariableUnchecked(originalName, value: value, in: document)
        try WorkspaceSliders.validate(result, mathModules: mathModules)
        return result
    }

    /// Atomic actions stage all their writes before resolving dependent slider
    /// bounds. Kept internal so an API caller cannot bypass the final check.
    static func replacingVariableUnchecked(_ originalName: String, value: Double, in document: WorkspaceDocument) throws -> WorkspaceDocument {
        let name = try MathEngine.validatedIdentifier(originalName)
        guard value.isFinite else { throw AutomationError.invalidArgument("A document variable must be finite") }
        var result = document
        for key in Array(result.variables.keys) where MathEngine.canonicalIdentifier(key) == name { result.variables.removeValue(forKey: key) }
        result.variables[name] = value
        for index in result.blocks.indices where result.blocks[index].enabled {
            if let d = definition(result.blocks[index]), d.parameters == nil, d.name == name,
               let equal = result.blocks[index].source.firstIndex(of: "=") {
                let spelling = result.blocks[index].source[..<equal]
                result.blocks[index].source = "\(spelling)=\(value)"
            }
            if let slider = result.blocks[index].slider, MathEngine.canonicalIdentifier(slider.variable) == name {
                result.blocks[index].slider?.value = value
            }
        }
        return try result.validated()
    }
}

