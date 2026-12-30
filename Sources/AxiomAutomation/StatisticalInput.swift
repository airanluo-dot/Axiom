import Foundation
import AxiomNumerics

struct StatisticalMeanInput {
    let count: Int
    let mean: Double
    let deviation: Double
}

extension AutomationService {
    /// Each group independently chooses raw observations or sufficient summary
    /// statistics. A summary never fabricates an underlying sample.
    func statisticalMeanInput(_ arguments: [String: JSONValue], dataKey: String, summaryKey: String, knownDeviationKey: String? = nil) throws -> StatisticalMeanInput {
        if let supplied = arguments[summaryKey] {
            guard arguments[dataKey] == nil, knownDeviationKey.map({ arguments[$0] == nil }) ?? true,
                  let summary = supplied.objectValue, Set(summary.keys).isSubset(of: ["count", "mean", "sd"]) else {
                throw AutomationError.invalidArgument("\(summaryKey) requires only count, mean and sd, and cannot be combined with its raw observations or separate population SD")
            }
            return try .init(count: summary.integer("count", range: 1...9_007_199_254_740_991), mean: summary.number("mean"), deviation: summary.number("sd"))
        }
        let observations = try arguments.numbers(dataKey)
        let summary = try Statistics.inferenceMoments(observations, standardDeviation: knownDeviationKey == nil)
        let deviation: Double
        if let knownDeviationKey { deviation = try arguments.number(knownDeviationKey) }
        else {
            guard let sampleSD = summary.standardDeviation else { throw AutomationError.invalidArgument("A t-test sample needs at least two observations") }
            deviation = sampleSD
        }
        return .init(count: summary.count, mean: summary.mean, deviation: deviation)
    }
}
