import Foundation
import AxiomMath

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
        let n1 = Rational(Int64(firstTrials)), n2 = Rational(Int64(secondTrials))
        let x1 = Rational(Int64(firstSuccesses)), x2 = Rational(Int64(secondSuccesses))
        let first = try x1.divided(by: n1), second = try x2.divided(by: n2)
        let difference = first - second
        let estimate = try projectInference(difference, name: "proportion difference")
        let observedFirst = try first.binary64(), observedSecond = try second.binary64()
        let fit = try binomialScoreVariance(x1: x1, n1: n1, x2: x2, n2: n2,
                                           nullDifference: nullDifference, estimate: difference)
        guard fit.variance > 0 else {
            throw NumericsError.invalidArgument("The constrained null has zero variance; its asymptotic z statistic is undefined.")
        }
        let (standardError, statistic) = try standardize(estimate: difference, nullValue: nullDifference, variance: fit.variance)
        let firstInterval = try proportionInterval(successes: firstSuccesses, trials: firstTrials, confidence: confidence)
        let secondInterval = try proportionInterval(successes: secondSuccesses, trials: secondTrials, confidence: confidence)
        let lower = max(-1, estimate - hypot(observedFirst - firstInterval.lower, secondInterval.upper - observedSecond))
        let upper = min(1, estimate + hypot(firstInterval.upper - observedFirst, observedSecond - secondInterval.lower))
        guard lower < upper, lower <= estimate, upper >= estimate else {
            throw NumericsError.unsupported("The Newcombe interval is unresolved at binary64 precision.")
        }
        let interval = ConfidenceInterval(lower: lower, upper: upper, confidence: confidence, method: "Newcombe hybrid Wilson difference interval; two-sided")
        let boundary = fit.boundary
        let method = "Independent two-proportion score z test; constrained binomial null; no small-sample correction; asymptotic" + (boundary ? "; fitted null reaches a probability boundary" : "")
        return try HypothesisTestResult(statistic: statistic, distribution: .normal(mean: 0, standardDeviation: 1),
                                    degreesOfFreedom: nil, standardError: standardError, alternative: alternative,
                                    estimate: estimate, nullValue: nullDifference, confidenceInterval: interval, method: method)
    }
}

private extension Statistics {
    /// The likelihood is concave on the constrained segment. Express its
    /// derivative as a polynomial after multiplying by the positive interior
    /// denominators. A zero at a boundary needs the one-sided derivative.
    static func binomialScoreVariance(x1: Rational, n1: Rational, x2: Rational, n2: Rational,
                                      nullDifference: Double, estimate: Rational) throws -> (variance: Rational, boundary: Bool) {
        if nullDifference < 0 {
            return try binomialScoreVariance(x1: x2, n1: n2, x2: x1, n2: n1,
                                             nullDifference: -nullDifference, estimate: -estimate)
        }
        let weight = try Rational(1).divided(by: n1) + Rational(1).divided(by: n2)
        if nullDifference == 0 {
            let pooled = try (x1 + x2).divided(by: n1 + n2)
            return (pooled * (1 - pooled) * weight, pooled == 0 || pooled == 1)
        }
        let d = try Rational(exactBinary64: nullDifference), span = 1 - d
        // p2 ranges from 0 to 1-d, p1 = p2+d. Near either endpoint
        // subtraction in binary64 can erase a positive fitted variance.
        if x2.isZero && x1 - n1 * d <= n2 * d * span {
            return (try (d * span).divided(by: n1), true)
        }
        if x1 == n1 && x2 - n2 * span + n1 * span * d >= 0 {
            return (try (span * d).divided(by: n2), true)
        }
        var lo: Rational = 0, hi = span
        for index in 0..<256 {
            try Task.checkCancellation()
            let b = try (lo + hi).divided(by: 2), a = b + d
            let ac = a * (1 - a), bc = b * (1 - b)
            let slope = (x1 - n1 * a) * bc + (x2 - n2 * b) * ac
            if slope > 0 { lo = b }
            else if slope < 0 { hi = b }
            if !slope.isZero && index % 32 != 31 { continue }
            let variance = try ac.divided(by: n1) + bc.divided(by: n2)
            if slope.isZero { return (variance, false) }
            // |d[p(1-p)]/dp| <= 1. Enclose the variance over the entire
            // surviving bracket and require agreement of both reported fields.
            let error = (hi - lo) * weight
            guard variance > error else { continue }
            let lower = try standardize(estimate: estimate, nullValue: nullDifference, variance: variance - error)
            let upper = try standardize(estimate: estimate, nullValue: nullDifference, variance: variance + error)
            if lower == upper { return (variance, false) }
        }
        throw NumericsError.notConverged("Constrained binomial likelihood bounds did not resolve the score and standard error.")
    }
}
