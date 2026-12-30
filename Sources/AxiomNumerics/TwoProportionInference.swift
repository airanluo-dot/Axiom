import Foundation

public extension Statistics {
    /// Score test for H0: p1 - p2 = nullDifference, using the constrained
    /// independent-binomial maximum-likelihood estimates under that null.
    /// No Miettinen–Nurminen small-sample variance correction is applied.
    /// Reference contract: statsmodels score_test_proportions_2indep,
    /// compare="diff", correction=false. The interval uses Newcombe's hybrid
    /// Wilson construction and is independent of the selected null hypothesis.
    static func twoProportionScoreTest(firstSuccesses: Int, firstTrials: Int,
                                       secondSuccesses: Int, secondTrials: Int,
                                       nullDifference: Double = 0, alternative: TestAlternative = .twoSided,
                                       confidence: Double = 0.95) throws -> HypothesisTestResult {
        try Task.checkCancellation()
        guard firstTrials > 0, secondTrials > 0, firstSuccesses >= 0, firstSuccesses <= firstTrials,
              secondSuccesses >= 0, secondSuccesses <= secondTrials,
              nullDifference.isFinite, nullDifference > -1, nullDifference < 1 else {
            throw NumericsError.invalidArgument("Two proportions require 0 <= successes <= trials, positive trials, and a null difference strictly between -1 and 1.")
        }
        try validateConfidence(confidence)
        let n1 = Double(firstTrials), n2 = Double(secondTrials)
        let x1 = Double(firstSuccesses), x2 = Double(secondSuccesses)
        let observedFirst = x1 / n1, observedSecond = x2 / n2
        let fittedFirst: Double, fittedSecond: Double
        if nullDifference == 0 {
            fittedFirst = (x1 + x2) / (n1 + n2); fittedSecond = fittedFirst
        } else {
            let lower = max(0, -nullDifference), upper = min(1, 1 - nullDifference)
            func score(_ probability: Double, successes: Double, trials: Double) -> Double {
                if probability == 0 { return successes == 0 ? -trials : .infinity }
                if probability == 1 { return successes == trials ? trials : -.infinity }
                return successes / probability - (trials - successes) / (1 - probability)
            }
            func derivative(_ second: Double) throws -> Double {
                let first = min(1, max(0, second + nullDifference))
                let value = score(first, successes: x1, trials: n1) + score(second, successes: x2, trials: n2)
                guard !value.isNaN else { throw NumericsError.notConverged("The constrained binomial likelihood derivative is indeterminate.") }
                return value
            }
            let second: Double
            if try derivative(lower) <= 0 { second = lower }
            else if try derivative(upper) >= 0 { second = upper }
            else {
                // The binomial log likelihood is concave. Its decreasing
                // derivative brackets the unique interior constrained maximum.
                var lo = lower, hi = upper, candidate = (lower + upper) / 2
                var converged = false
                for _ in 0..<192 {
                    try Task.checkCancellation()
                    let mid = lo / 2 + hi / 2
                    candidate = mid
                    if mid == lo || mid == hi { converged = true; break }
                    let slope = try derivative(mid)
                    if slope == 0 { converged = true; break }
                    if slope > 0 { lo = mid } else { hi = mid }
                }
                guard converged else { throw NumericsError.notConverged("Constrained binomial likelihood maximization exhausted its iteration budget.") }
                second = candidate
            }
            fittedSecond = second; fittedFirst = min(1, max(0, second + nullDifference))
        }
        let standardError = hypot(sqrt(fittedFirst * (1 - fittedFirst) / n1), sqrt(fittedSecond * (1 - fittedSecond) / n2))
        guard standardError.isFinite, standardError > 0 else { throw NumericsError.invalidArgument("The constrained null has zero or unrepresentable variance; its asymptotic z statistic is undefined.") }
        let estimate = observedFirst - observedSecond, statistic = (estimate - nullDifference) / standardError
        guard statistic.isFinite else { throw NumericsError.nonFiniteResult }
        let firstInterval = try proportionInterval(successes: firstSuccesses, trials: firstTrials, confidence: confidence)
        let secondInterval = try proportionInterval(successes: secondSuccesses, trials: secondTrials, confidence: confidence)
        let lower = max(-1, estimate - hypot(observedFirst - firstInterval.lower, secondInterval.upper - observedSecond))
        let upper = min(1, estimate + hypot(firstInterval.upper - observedFirst, observedSecond - secondInterval.lower))
        let interval = ConfidenceInterval(lower: lower, upper: upper, confidence: confidence, method: "Newcombe hybrid Wilson difference interval; two-sided")
        let boundary = [fittedFirst, fittedSecond].contains { $0 == 0 || $0 == 1 }
        let method = "Independent two-proportion score z test; constrained binomial null; no small-sample correction; asymptotic" + (boundary ? "; fitted null reaches a probability boundary" : "")
        return HypothesisTestResult(statistic: statistic,
                                    pValue: try pValue(statistic, distribution: .normal(mean: 0, standardDeviation: 1), alternative: alternative),
                                    degreesOfFreedom: nil, standardError: standardError, alternative: alternative,
                                    estimate: estimate, nullValue: nullDifference, confidenceInterval: interval, method: method)
    }
}
