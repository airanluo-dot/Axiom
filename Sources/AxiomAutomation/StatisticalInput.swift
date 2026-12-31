import Foundation
import AxiomNumerics

extension AutomationService {
    /// Keep each group's original data or sufficient statistics through the
    /// shared mean-test path. A rounded summary cannot recover cancellation.
    func statisticalMeanInput(_ arguments: [String: JSONValue], dataKey: String, summaryKey: String,
                              knownDeviationKey: String? = nil) throws -> MeanTestSample {
        if let supplied = arguments[summaryKey] {
            guard arguments[dataKey] == nil, knownDeviationKey.map({ arguments[$0] == nil }) ?? true,
                  let summary = supplied.objectValue, Set(summary.keys) == ["count", "mean", "sd"] else {
                throw AutomationError.invalidArgument("\(summaryKey) requires only count, mean and sd, and cannot be combined with its raw observations or separate population SD")
            }
            return try MeanTestSample(count: summary.integer("count", range: 1...9_007_199_254_740_991),
                                      mean: summary.number("mean"), standardDeviation: summary.number("sd"),
                                      knownPopulationDeviation: knownDeviationKey != nil)
        }
        return try MeanTestSample(observations: arguments.numbers(dataKey),
                                  populationStandardDeviation: knownDeviationKey.map { try arguments.number($0) })
    }

    /// Refuse contradictory statistical choices rather than ignoring them.
    /// Rendering options for statistics.diagram are consumed by its caller.
    func validateInferenceOptions(_ args: [String: JSONValue], operation: String) throws {
        guard ToolRegistry.inferenceOperationNames.contains(operation) || operation == "proportionInterval" else { return }
        if let pooled = args["equalVariances"], operation != "twoSampleT" || pooled.boolValue == nil {
            throw AutomationError.invalidArgument("equalVariances must be a Boolean for a two-sample t test.")
        }
        if (args["sigma"] != nil && operation != "ztest") ||
            ((args["sigmaX"] != nil || args["sigmaY"] != nil) && operation != "twoSampleZ") {
            throw AutomationError.invalidArgument("A separate population standard deviation requires the matching raw z-test sample.")
        }
        if operation == "chiSquareGoodnessOfFit" || operation == "chiSquareIndependence" {
            guard args["null"] == nil, args["confidence"] == nil,
                  args["alternative"] == nil || args["alternative"]?.stringValue == "greater" else {
                throw AutomationError.invalidArgument("Pearson chi-square tests are right-tailed and have no scalar null or confidence interval.")
            }
        }
        if operation == "proportionInterval", args["null"] != nil || args["alternative"] != nil {
            throw AutomationError.invalidArgument("A Wilson interval does not take a null hypothesis or alternative.")
        }
    }
}
