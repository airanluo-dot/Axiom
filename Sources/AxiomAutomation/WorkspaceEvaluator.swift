import Foundation
import AxiomMath
import AxiomDocument

public struct BlockEvaluation: Codable, Sendable {
    public var text: String
    public var value: MathValue?
    public var error: String?
    public var notes: [String]
    public init(text: String, value: MathValue? = nil, error: String? = nil, notes: [String] = []) { self.text = text; self.value = value; self.error = error; self.notes = notes }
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
    }
    /// A single assignment is separate from comparisons and implicit plot equations.
    static func definition(_ block: MathBlock) -> Definition? {
        guard block.kind == .expression, let equal = block.source.firstIndex(of: "=") else { return nil }
        let lhs = String(block.source[..<equal]).trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = String(block.source[block.source.index(after: equal)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rhs.hasPrefix("="), !lhs.contains("<"), !lhs.contains(">"), !lhs.contains("!") else { return nil }
        let namePattern = #"^[\p{L}_][\p{L}\p{N}_]*$"#
        if lhs.range(of: namePattern, options: .regularExpression) != nil, !["x", "y", "z", "r", "rho"].contains(lhs) {
            return Definition(name: lhs, parameters: nil, expression: rhs, blockID: block.id)
        }
        if let open = lhs.firstIndex(of: "("), lhs.hasSuffix(")") {
            let name = String(lhs[..<open])
            guard name.range(of: namePattern, options: .regularExpression) != nil else { return nil }
            let inside = lhs[lhs.index(after: open)..<lhs.index(before: lhs.endIndex)]
            let parameters = inside.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard !parameters.isEmpty, Set(parameters).count == parameters.count, parameters.allSatisfy({ $0.range(of: namePattern, options: .regularExpression) != nil }) else { return nil }
            return Definition(name: name, parameters: parameters, expression: rhs, blockID: block.id)
        }
        return nil
    }

    public static func makeEngine(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> (MathEngine, [String: Double]) {
        let built = build(document, mathModules: mathModules)
        if let diagnostic = built.diagnostics.first { throw AutomationError.invalidArgument(diagnostic) }
        return (built.engine, built.variables)
    }

    public static func sourceDefinitions(_ document: WorkspaceDocument) -> [String: String] {
        Dictionary(document.blocks.filter(\.enabled).compactMap(definition).filter { $0.parameters == nil }.map { ($0.name, $0.expression) }, uniquingKeysWith: { _, last in last })
    }

    private static func build(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) -> (engine: MathEngine, variables: [String: Double], definitions: [UUID: MathValue], diagnostics: [String]) {
        var engine = MathEngine(angleMode: document.settings.angleMode == "degrees" ? .degrees : .radians)
        NumericalFunctionBridge.install(into: &engine)
        var variables = document.variables
        var values: [UUID: MathValue] = [:]; var diagnostics: [String] = []
        for module in mathModules {
            do { try module.install(into: &engine) }
            catch { diagnostics.append("\(module.identifier): \(error.localizedDescription)") }
        }
        for block in document.blocks where block.enabled && block.kind == .slider {
            if let s = block.slider { variables[s.variable] = s.value }
        }
        for (name, value) in variables { engine.constants[name] = .real(value) }
        for block in document.blocks where block.enabled && block.kind == .table {
            if let table = block.table {
                for (i, name) in table.columns.enumerated() {
                    do { engine.constants[name] = .list(try table.numericColumn(i).map(MathValue.real)) }
                    catch { diagnostics.append("\(block.title.isEmpty ? "Table" : block.title): \(error.localizedDescription)") }
                }
            }
        }
        let definitions = document.blocks.filter(\.enabled).compactMap(definition)
        var used = Set<String>()
        for d in definitions {
            if !used.insert(d.name).inserted { diagnostics.append("Duplicate definition: \(d.name)") }
        }
        do {
            try engine.defineAll(definitions.compactMap { d in
                guard let parameters = d.parameters else { return nil }
                return UserFunctionSource(name: d.name, parameters: parameters, expression: d.expression)
            })
        } catch { diagnostics.append(error.localizedDescription) }
        var pending = definitions.filter { $0.parameters == nil }
        while !pending.isEmpty {
            var remaining: [Definition] = []; var progressed = false
            for d in pending {
                do {
                    let value = try engine.evaluate(d.expression)
                    engine.constants[d.name] = value; values[d.blockID] = value
                    if let real = value.realValue, real.isFinite { variables[d.name] = real }
                    progressed = true
                } catch MathError.undefinedSymbol { remaining.append(d) }
                catch { diagnostics.append("\(d.name): \(error.localizedDescription)"); progressed = true }
            }
            if !progressed { diagnostics.append("Unresolved or cyclic definitions: " + remaining.map(\.name).joined(separator: ", ")); break }
            pending = remaining
        }
        return (engine, variables, values, diagnostics)
    }

    public static func evaluate(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) -> WorkspaceEvaluation {
        var state = build(document, mathModules: mathModules)
        var results: [UUID: BlockEvaluation] = [:]
        let definitions = sourceDefinitions(document)
        var decimalBindings: [String: String] = [:]
        for block in document.blocks where block.enabled {
            if let d = definition(block), d.parameters != nil { results[block.id] = .init(text: block.source); continue }
            guard block.kind == .expression, !block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            do {
                if document.mode == .professional && document.settings.precision > 15 {
                    let source = definition(block)?.expression ?? block.source
                    let precise = try state.engine.highPrecision(source, digits: document.settings.precision, bindings: decimalBindings, definitions: definitions)
                    var notes = precise.notes
                    if (try? state.engine.parse(source).symbols.contains("ans")) == true { notes.append("ans uses the previous displayed decimal result.") }
                    results[block.id] = .init(text: precise.decimal, notes: notes)
                    decimalBindings["ans"] = precise.decimal
                    continue
                }
                if let value = state.definitions[block.id] { results[block.id] = .init(text: value.description, value: value); continue }
                let value = try state.engine.evaluate(block.source)
                state.engine.constants["ans"] = value
                results[block.id] = .init(text: value.description, value: value)
            } catch { results[block.id] = .init(text: "", error: error.localizedDescription) }
        }
        return .init(results: results, variables: state.variables, diagnostics: state.diagnostics)
    }

    /// Actions update all right-hand sides against the same prior state.
    public static func performAction(_ source: String, in document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument {
        let (engine, _) = try makeEngine(document, mathModules: mathModules)
        var updates: [String: Double] = [:]
        for action in source.replacingOccurrences(of: "→", with: "->").components(separatedBy: ";") {
            let pair = action.components(separatedBy: "->")
            guard pair.count == 2 else { throw AutomationError.invalidArgument("Action syntax: a -> a+1; b -> 2*a") }
            let name = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.range(of: #"^[\p{L}_][\p{L}\p{N}_]*$"#, options: .regularExpression) != nil else { throw AutomationError.invalidArgument("Invalid action variable") }
            updates[name] = try engine.evaluateReal(pair[1])
        }
        var result = document
        for (name, value) in updates {
            result.variables[name] = value
            for index in result.blocks.indices where result.blocks[index].slider?.variable == name {
                guard let slider = result.blocks[index].slider, (slider.minimum...slider.maximum).contains(value) else { throw AutomationError.invalidArgument("Action result is outside slider bounds for \(name)") }
                result.blocks[index].slider?.value = value
            }
        }
        return try result.validated()
    }
}

