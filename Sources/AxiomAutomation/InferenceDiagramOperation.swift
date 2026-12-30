import Foundation
import AxiomNumerics

extension AutomationService {
    /// Calculate the test from observations or sufficient statistics before
    /// constructing its null-distribution diagram. A diagram never supplies
    /// the statistical result that it is supposed to explain.
    func inferenceDiagramOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let operation = try arguments.string("op")
        guard ToolRegistry.inferenceOperationNames.contains(operation) else {
            throw AutomationError.invalidArgument("statistics.diagram requires an implemented hypothesis test operation")
        }
        guard arguments["test"] == nil, arguments["diagram"] == nil else {
            throw AutomationError.invalidArgument("Supply original observations or summary statistics, not a precomputed test or diagram")
        }
        let format = try arguments.string("format", default: "json")
        guard format == "json" || format == "svg" else {
            throw AutomationError.invalidArgument("Inference diagram format must be json or svg")
        }
        if format == "json", arguments["width"] != nil || arguments["height"] != nil {
            throw AutomationError.invalidArgument("Diagram width and height apply to SVG output")
        }
        let samples = try arguments.integer("samples", default: 401, range: 101...2001)
        let testValue = try statisticsOperation(arguments)
        let test = try testValue.decode(HypothesisTestResult.self)
        let diagram = try InferenceDiagrams.make(test: test, operation: operation, samples: samples)
        var result: [String: JSONValue] = ["test": testValue, "diagram": try .from(diagram)]
        if format == "svg" {
            result["svg"] = .string(try InferenceDiagrams.svg(diagram: diagram,
                width: arguments.integer("width", default: 1200, range: 320...4096),
                height: arguments.integer("height", default: 700, range: 240...4096)))
        }
        return .object(result)
    }
}
