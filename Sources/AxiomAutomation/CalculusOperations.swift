import Foundation
import AxiomMath

extension AutomationService {
    /// JSON has no non-finite number literal. Endpoints have an explicit kind;
    /// ordinary finite numbers remain convenient and unambiguous inputs.
    static func calculusEndpoint(_ value: JSONValue?, name: String) throws -> CalculusEndpoint {
        guard let value else { throw AutomationError.invalidArgument("Missing calculus endpoint: \(name)") }
        if let number = value.numberValue, number.isFinite { return .finite(number) }
        if let source = value.stringValue {
            switch source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "inf", "+inf", "infinity", "+infinity", "∞", "+∞": return .positiveInfinity
            case "-inf", "-infinity", "-∞", "−∞": return .negativeInfinity
            default: throw AutomationError.invalidArgument("\(name) must be a finite number or an explicit infinity endpoint")
            }
        }
        return try value.decode(CalculusEndpoint.self)
    }

    func limitAnalysisOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let engine = try engine(arguments)
        guard let side = MathEngine.LimitSide(rawValue: try arguments.string("side", default: "both")) else {
            throw AutomationError.invalidArgument("A limit side must be left, right, or both")
        }
        let options = LimitOptions(absoluteTolerance: try arguments.number("absoluteTolerance", default: 1e-10),
            relativeTolerance: try arguments.number("relativeTolerance", default: 1e-8),
            maximumIterations: try arguments.integer("maxIterations", default: 64, range: 8...512),
            maximumEvaluations: try arguments.integer("maximumEvaluations", default: 4096, range: 1...100_000),
            initialScale: try arguments.number("initialScale", default: 1))
        return try .from(engine.analyzeLimit(arguments.string("expression"), variable: arguments.string("variable", default: "x"),
            approaching: Self.calculusEndpoint(arguments["point"], name: "point"), side: side, options: options))
    }

    func improperIntegralOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let engine = try engine(arguments)
        if let supplied = arguments["useExtrapolation"], supplied.boolValue == nil {
            throw AutomationError.invalidArgument("useExtrapolation must be a boolean")
        }
        let options = ImproperIntegralOptions(absoluteTolerance: try arguments.number("absoluteTolerance", default: 1e-9),
            relativeTolerance: try arguments.number("relativeTolerance", default: 1e-9),
            maximumRefinements: try arguments.integer("maximumRefinements", default: 48, range: 8...256),
            maximumEvaluations: try arguments.integer("maximumEvaluations", default: 250_000, range: 1...2_000_000),
            initialScale: try arguments.number("initialScale", default: 1),
            useExtrapolation: arguments["useExtrapolation"]?.boolValue ?? true)
        let breakpoints = arguments["breakpoints"] == nil ? [] : try arguments.numbers("breakpoints")
        return try .from(engine.integrateImproperly(arguments.string("expression"), variable: arguments.string("variable", default: "x"),
            lower: Self.calculusEndpoint(arguments["lower"], name: "lower"), upper: Self.calculusEndpoint(arguments["upper"], name: "upper"),
            breakpoints: breakpoints, options: options))
    }
}
