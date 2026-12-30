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
    }
    /// A single assignment is separate from comparisons and implicit plot equations.
    static func definition(_ block: MathBlock) -> Definition? {
        guard block.kind == .expression, let equal = block.source.firstIndex(of: "=") else { return nil }
        let lhs = String(block.source[..<equal]).trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = String(block.source[block.source.index(after: equal)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rhs.hasPrefix("="), !lhs.contains("<"), !lhs.contains(">"), !lhs.contains("!") else { return nil }
        if let name = try? MathEngine.validatedIdentifier(lhs), !["x", "y", "z", "r", "rho"].contains(name) {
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
        let built = build(document, mathModules: mathModules, evaluateScalarDefinitions: !deferScalarDefinitions)
        if let diagnostic = built.diagnostics.first { throw AutomationError.invalidArgument(diagnostic) }
        return (built.engine, built.variables)
    }

    public static func sourceDefinitions(_ document: WorkspaceDocument) -> [String: String] {
        let grouped = Dictionary(grouping: document.blocks.filter(\.enabled).compactMap(definition), by: \.name)
        return grouped.compactMapValues { values in values.count == 1 && values[0].parameters == nil ? values[0].expression : nil }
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

    private static func build(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = [], evaluateScalarDefinitions: Bool = true) -> (engine: MathEngine, variables: [String: Double], definitions: [UUID: MathValue], diagnostics: [String], blockErrors: [UUID: BlockEvaluation]) {
        var engine = MathEngine(angleMode: document.settings.angleMode == "degrees" ? .degrees : .radians)
        NumericalFunctionBridge.install(into: &engine)
        var variables: [String: Double] = [:]
        var values: [UUID: MathValue] = [:]; var diagnostics: [String] = []
        var blockErrors: [UUID: BlockEvaluation] = [:]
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
        for block in document.blocks where block.enabled && block.kind == .table {
            if let table = block.table {
                for (i, name) in table.columns.enumerated() {
                    // Text columns remain editable data; they do not invalidate an
                    // unrelated graph or pretend to be a numeric list.
                    guard let numbers = try? table.numericColumn(i), let canonical = try? MathEngine.validatedIdentifier(name) else { continue }
                    engine.setVariable(name: canonical, value: .list(numbers.map(MathValue.real)))
                }
            }
        }
        let allDefinitions = document.blocks.filter(\.enabled).compactMap(definition)
        let groupedDefinitions = Dictionary(grouping: allDefinitions, by: \.name)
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
        var pending = evaluateScalarDefinitions ? definitions.filter { $0.parameters == nil } : []
        while !pending.isEmpty {
            var remaining: [Definition] = []; var progressed = false
            for d in pending {
                do {
                    let value = try engine.evaluate(d.expression)
                    engine.constants[d.name] = value; values[d.blockID] = value
                    if let real = try? value.requireReal() { variables[d.name] = real }
                    progressed = true
                } catch MathError.undefinedSymbol { remaining.append(d) }
                catch {
                    diagnostics.append("\(d.name): \(error.localizedDescription)")
                    blockErrors[d.blockID] = .init(text: "", error: error.localizedDescription)
                    progressed = true
                }
            }
            if !progressed {
                let message = "Unresolved or cyclic definitions: " + remaining.map(\.name).joined(separator: ", ")
                diagnostics.append(message)
                for d in remaining { blockErrors[d.blockID] = .init(text: "", error: message) }
                break
            }
            pending = remaining
        }
        return (engine, variables, values, diagnostics, blockErrors)
    }

    public static func evaluate(_ document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) -> WorkspaceEvaluation {
        let useDecimal = document.mode == .professional && document.settings.precision > 15
        var state = build(document, mathModules: mathModules, evaluateScalarDefinitions: !useDecimal)
        var results: [UUID: BlockEvaluation] = [:]
        let definitions = sourceDefinitions(document)
        var decimalBindings: [String: String] = [:]
        for block in document.blocks where block.enabled {
            if let error = state.blockErrors[block.id] { results[block.id] = error; continue }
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
                if let value = state.definitions[block.id] {
                    state.engine.constants["ans"] = value
                    results[block.id] = .init(text: display(value, precision: document.settings.precision), value: value); continue
                }
                let value = try state.engine.evaluate(block.source)
                state.engine.constants["ans"] = value
                results[block.id] = .init(text: display(value, precision: document.settings.precision), value: value)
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

    /// Formatting never changes the typed value or fabricates additional precision.
    /// Rational results retain their exact fraction representation.
    public static func display(_ value: MathValue, precision: Int = 15) -> String {
        let digits = min(15, max(1, precision))
        func real(_ number: Double) -> String { String(format: "%.*g", locale: Locale(identifier: "en_US_POSIX"), digits, number) }
        switch value {
        case .real(let number): return real(number)
        case .complex(let number):
            if number.imaginary == 0 { return real(number.real) }
            if number.real == 0 { return real(number.imaginary) + "i" }
            return real(number.real) + (number.imaginary < 0 ? " - " : " + ") + real(abs(number.imaginary)) + "i"
        case .list(let values): return "[" + values.map { display($0, precision: digits) }.joined(separator: ", ") + "]"
        default: return value.description
        }
    }

    /// Actions update all right-hand sides against the same prior state.
    public static func performAction(_ source: String, in document: WorkspaceDocument, mathModules: [any MathFunctionModule] = []) throws -> WorkspaceDocument {
        let (engine, _) = try makeEngine(document, mathModules: mathModules)
        var updates: [String: Double] = [:]
        for action in source.replacingOccurrences(of: "→", with: "->").components(separatedBy: ";") {
            let pair = action.components(separatedBy: "->")
            guard pair.count == 2 else { throw AutomationError.invalidArgument("Action syntax: a -> a+1; b -> 2*a") }
            let name = try MathEngine.validatedIdentifier(pair[0])
            guard updates[name] == nil else { throw AutomationError.invalidArgument("Action assigns the same variable more than once: \(name)") }
            updates[name] = try engine.evaluateReal(pair[1])
        }
        var result = document
        for (name, value) in updates {
            result = try replacingVariable(name, value: value, in: result)
        }
        return try result.validated()
    }

    /// A variable change updates its visible definition and slider as one document edit.
    public static func replacingVariable(_ originalName: String, value: Double, in document: WorkspaceDocument) throws -> WorkspaceDocument {
        let name = try MathEngine.validatedIdentifier(originalName)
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
                guard (slider.minimum...slider.maximum).contains(value) else { throw AutomationError.invalidArgument("Value is outside slider bounds for \(name)") }
                result.blocks[index].slider?.value = value
            }
        }
        return try result.validated()
    }
}

