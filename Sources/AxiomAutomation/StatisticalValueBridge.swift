import Foundation
import AxiomMath
import AxiomNumerics

/// Connects typed formula values to the same numerical implementations used by
/// the structured statistics API. No samples or inference fields are invented.
public enum StatisticalValueBridge {
    public static func install(into engine: inout MathEngine) {
        engine.registerDistributionBackend { operation, definition, arguments in
            try perform(operation, distribution: definition, arguments: arguments)
        }
        engine.registerInferenceBackend { specification in try inference(specification) }
    }

    static func distribution(_ definition: MathDistribution) throws -> Distribution {
        let p = definition.parameters
        let result: Distribution
        switch definition.family {
        case .normal: result = .normal(mean: p[0], standardDeviation: p[1])
        case .studentT: result = .studentTLocationScale(degreesOfFreedom: p[0], location: p[1], scale: p[2])
        case .chiSquared: result = .chiSquared(degreesOfFreedom: p[0])
        case .uniform: result = .uniform(minimum: p[0], maximum: p[1])
        case .binomial: result = .binomial(trials: Int(p[0]), probability: p[1])
        case .poisson: result = .poisson(rate: p[0])
        case .geometric: result = .geometric(probability: p[0])
        case .discrete: result = .discrete(values: definition.values, weights: definition.weights)
        case .exponential: result = .exponential(rate: p[0])
        case .gamma: result = .gamma(shape: p[0], scale: p[1])
        case .beta: result = .beta(alpha: p[0], beta: p[1])
        case .f: result = .f(numeratorDF: p[0], denominatorDF: p[1])
        }
        try result.validate()
        return result
    }

    static func perform(_ operation: DistributionOperation, distribution definition: MathDistribution, arguments: [MathValue]) throws -> MathValue {
        try Task.checkCancellation()
        let d = try distribution(definition)
        func arity(_ count: Int) throws {
            guard arguments.count == count else { throw MathError.functionArity(operation.rawValue, expected: String(count), actual: arguments.count) }
        }
        switch operation {
        case .pdf:
            try arity(1)
            return .real(try d.pdfRounded(arguments[0].requireReal()))
        case .pmf:
            try arity(1)
            return .real(try d.pdf(arguments[0].requireReal()))
        case .cdf:
            if arguments.count == 1 { return .real(try d.cdf(arguments[0].requireReal())) }
            try arity(2)
            if case .normal = d, arguments.contains(where: \.isExact) {
                // Independent numerator and denominator approximations can
                // collapse even the last representable interval before one.
                let original = try arguments.map { argument -> Rational in
                    if case .exact(let value) = argument { return value }
                    return try Rational(exactBinary64: argument.requireReal())
                }
                guard original[0] <= original[1] else { throw MathError.domain("CDF interval bounds must be ordered from lower to upper") }
                let bounds = try original.map { value -> Double in
                    let bound = try value.roundedBinary64()
                    guard bound.isFinite else { throw MathError.notReal("A finite normal interval bound is required") }
                    guard bound != 0 || value.isZero else { throw MathError.resourceLimit("A nonzero normal interval bound is below binary64 range") }
                    return bound
                }
                guard bounds[0] != bounds[1] || original[0] == original[1] else {
                    throw MathError.unsupported("Distinct normal interval bounds coincide in binary64. Use a higher input precision or change units.")
                }
                return .real(try d.probability(from: bounds[0], through: bounds[1]))
            }
            return .real(try d.probability(from: arguments[0].requireReal(), through: arguments[1].requireReal()))
        case .inverseCDF:
            try arity(1)
            // Exact decimal probabilities close to one must not pass through
            // Rational.doubleValue's independent numerator/denominator
            // approximations: that can turn the last interior value into 1.
            // Keep this conversion local to the inverse-CDF input contract.
            let probability: Double
            if case .exact(let value) = arguments[0] {
                guard value >= 0, value <= 1 else {
                    throw NumericsError.invalidArgument("Probability must be between zero and one.")
                }
                probability = try value.roundedBinary64()
                if value > 0, value < 1, probability == 0 || probability == 1 {
                    throw NumericsError.unsupported("This interior exact probability becomes an endpoint in binary64; inverse CDF requires greater input probability precision.")
                }
            } else { probability = try arguments[0].requireReal() }
            return .real(try d.quantile(probability))
        case .random:
            try arity(2)
            let count = try integer(arguments[0], name: "sample count", maximum: 1_000_000)
            let seed = try unsignedInteger(arguments[1], name: "resolved random seed")
            return .list(try d.sample(count: count, seed: seed).map(MathValue.real))
        case .mean, .median, .variance, .standardDeviation:
            try arity(0)
            let summary = try d.summary(), value: Double?
            switch operation {
            case .mean: value = summary.mean
            case .median: value = summary.median
            case .variance: value = summary.variance
            default: value = summary.standardDeviation
            }
            guard let value, value.isFinite else {
                throw MathError.domain("\(operation.rawValue) is undefined or outside binary64 for this distribution. " + summary.notes.joined(separator: " "))
            }
            return .real(value)
        }
    }

    private struct Sample {
        let count: Int
        let mean: Double
        let deviation: Double
    }

    /// Each sample is either a list (plus known sigma for z tests), or the
    /// explicit summary triplet n, mean, SD. One or two samples may be supplied.
    private static func samples(_ arguments: [MathValue], knownDeviation: Bool) throws -> [Sample] {
        var index = 0, result: [Sample] = []
        while index < arguments.count {
            try Task.checkCancellation()
            guard result.count < 2 else { throw MathError.domain("An inference test accepts one or two samples") }
            if case .list = arguments[index] {
                let data = try realList(arguments[index]), summary = try Statistics.inferenceMoments(data, standardDeviation: !knownDeviation)
                index += 1
                let deviation: Double
                if knownDeviation {
                    guard index < arguments.count else { throw MathError.domain("Each z-test sample list must be followed by its known population standard deviation") }
                    deviation = try arguments[index].requireReal(); index += 1
                } else {
                    guard let value = summary.standardDeviation else { throw MathError.domain("A t-test sample needs at least two observations") }
                    deviation = value
                }
                result.append(.init(count: summary.count, mean: summary.mean, deviation: deviation))
            } else {
                guard arguments.count - index >= 3 else { throw MathError.domain("Summary input is n, mean, standard deviation for each sample") }
                result.append(.init(count: try integer(arguments[index], name: "sample size", maximum: 9_007_199_254_740_991),
                                    mean: try arguments[index + 1].requireReal(), deviation: try arguments[index + 2].requireReal()))
                index += 3
            }
        }
        guard !result.isEmpty else { throw MathError.domain("At least one sample is required") }
        return result
    }

    static func inference(_ specification: MathInferenceSpecification) throws -> MathInferenceTest {
        try Task.checkCancellation()
        let arguments = specification.arguments
        let alternative: TestAlternative
        switch specification.alternative {
        case .twoSided: alternative = .twoSided
        case .less: alternative = .less
        case .greater: alternative = .greater
        }
        let result: HypothesisTestResult
        switch specification.kind {
        case .zTest:
            let values = try samples(arguments, knownDeviation: true), a = values[0]
            if values.count == 1 {
                result = try Statistics.zTest(count: a.count, mean: a.mean, populationMean: specification.nullValue ?? 0, populationStandardDeviation: a.deviation, alternative: alternative, confidence: specification.confidence)
            } else {
                let b = values[1]
                result = try Statistics.twoSampleZTest(firstCount: a.count, firstMean: a.mean, firstPopulationSD: a.deviation, secondCount: b.count, secondMean: b.mean, secondPopulationSD: b.deviation, nullDifference: specification.nullValue ?? 0, alternative: alternative, confidence: specification.confidence)
            }
        case .tTest:
            let values = try samples(arguments, knownDeviation: false), a = values[0]
            if values.count == 1 {
                result = try Statistics.tTest(count: a.count, mean: a.mean, sampleStandardDeviation: a.deviation, populationMean: specification.nullValue ?? 0, alternative: alternative, confidence: specification.confidence)
            } else {
                let b = values[1]
                result = try Statistics.twoSampleTTest(firstCount: a.count, firstMean: a.mean, firstSampleSD: a.deviation, secondCount: b.count, secondMean: b.mean, secondSampleSD: b.deviation, nullDifference: specification.nullValue ?? 0, alternative: alternative, confidence: specification.confidence)
            }
        case .pairedTTest:
            guard arguments.count == 2 else { throw MathError.functionArity("pairedttest", expected: "2 paired lists", actual: arguments.count) }
            result = try Statistics.pairedTTest(realList(arguments[0]), realList(arguments[1]), nullDifference: specification.nullValue ?? 0, alternative: alternative, confidence: specification.confidence)
        case .regressionSlopeTTest:
            guard arguments.count == 2 else { throw MathError.functionArity("slopetest", expected: "2 paired x/y lists", actual: arguments.count) }
            result = try Statistics.regressionSlopeTest(x: realList(arguments[0]), y: realList(arguments[1]), nullSlope: specification.nullValue ?? 0, alternative: alternative, confidence: specification.confidence)
        case .regressionCoefficientTTest:
            guard arguments.count == 1, case .regressionParameter(let parameter) = arguments[0],
                  parameter.fit.isPublishable, let design = parameter.fit.specification.design else {
                throw MathError.domain("Coefficient inference requires a parameter with complete linear-regression data provenance")
            }
            let source = parameter.fit.specification
            result = try Statistics.regressionCoefficientTest(design: design, observed: source.observed,
                offset: source.offset, coefficientIndex: parameter.index, nullValue: specification.nullValue ?? 0,
                alternative: alternative, confidence: specification.confidence)
            guard let estimate = result.estimate,
                  abs(estimate - parameter.estimate) <= 64 * Double.ulpOfOne * max(1, abs(estimate), abs(parameter.estimate)) else {
                throw MathError.domain("The stored regression parameter is inconsistent with its original data; recalculate the fit")
            }
        case .proportionZTest:
            guard arguments.count == 2 || arguments.count == 4 else { throw MathError.functionArity("zproptest", expected: "successes, trials for one or two samples", actual: arguments.count) }
            let counts = try arguments.map { try integer($0, name: "proportion count", maximum: 9_007_199_254_740_991) }
            if counts.count == 2 {
                result = try Statistics.proportionZTest(successes: counts[0], trials: counts[1], nullProportion: specification.nullValue ?? 0.5, alternative: alternative, confidence: specification.confidence)
            } else {
                result = try Statistics.twoProportionScoreTest(firstSuccesses: counts[0], firstTrials: counts[1], secondSuccesses: counts[2], secondTrials: counts[3], nullDifference: specification.nullValue ?? 0, alternative: alternative, confidence: specification.confidence)
            }
        case .chiSquareIndependence:
            guard specification.nullValue == nil else { throw MathError.domain("A chi-square independence test has no scalar null parameter") }
            let rows: [[Double]]
            if arguments.count == 1 {
                if let matrix = arguments[0].matrixValue { rows = try matrix.values.map { try $0.map { try $0.requireReal() } } }
                else { rows = try arguments[0].requireList().map(realList) }
            } else {
                let columns = try arguments.map(realList)
                guard let first = columns.first, !first.isEmpty, columns.allSatisfy({ $0.count == first.count }) else { throw MathError.domain("Contingency-table columns must have equal positive lengths") }
                rows = first.indices.map { row in columns.map { $0[row] } }
            }
            result = try Statistics.chiSquareIndependence(rows)
        case .chiSquareGoodnessOfFit:
            guard specification.nullValue == nil, arguments.count == 1 || arguments.count == 2 else { throw MathError.domain("chisqgof requires observed and optional expected counts; it has no scalar null parameter") }
            let observed = try realList(arguments[0])
            guard !observed.isEmpty else { throw MathError.domain("Observed counts cannot be empty") }
            let expected = arguments.count == 2 ? try realList(arguments[1]) : Array(repeating: observed.reduce(0, +) / Double(observed.count), count: observed.count)
            result = try Statistics.chiSquareGoodnessOfFit(observed: observed, expected: expected)
        }
        let left: Double, right: Double
        if specification.kind == .chiSquareIndependence || specification.kind == .chiSquareGoodnessOfFit {
            guard let degrees = result.degreesOfFreedom else { throw MathError.domain("A chi-square test did not return its degrees of freedom") }
            left = try Distribution.chiSquared(degreesOfFreedom: degrees).cdf(result.statistic)
            right = result.pValue
        } else {
            let d: Distribution = result.degreesOfFreedom.map { .studentT(degreesOfFreedom: $0) } ?? .normal(mean: 0, standardDeviation: 1)
            left = try d.cdf(result.statistic)
            right = try d.cdf(-result.statistic)
        }
        let interval = try result.confidenceInterval.map {
            try MathConfidenceInterval(lower: $0.lower, upper: $0.upper, confidence: $0.confidence, method: $0.method)
        }
        return try MathInferenceTest(specification: specification, statistic: result.statistic, pValue: result.pValue, leftPValue: left, rightPValue: right,
                                     degreesOfFreedom: result.degreesOfFreedom, standardError: result.standardError, estimate: result.estimate,
                                     nullValue: result.nullValue, confidenceInterval: interval, method: result.method)
    }

    private static func realList(_ value: MathValue) throws -> [Double] {
        try value.requireList().map { try Task.checkCancellation(); return try $0.requireReal() }
    }
    private static func integer(_ value: MathValue, name: String, maximum: Int) throws -> Int {
        let n = try unsignedInteger(value, name: name)
        guard n <= UInt64(maximum) else { throw MathError.domain("\(name) exceeds \(maximum)") }
        return Int(n)
    }
    private static func unsignedInteger(_ value: MathValue, name: String) throws -> UInt64 {
        if case .exact(let number) = value, number.isInteger, let n = UInt64(number.numerator.description) { return n }
        if case .real(let number) = value, number <= 9_007_199_254_740_991, let n = UInt64(exactly: number) { return n }
        throw MathError.domain("\(name) must be a nonnegative integer; use exact decimal integer notation for a full UInt64 seed")
    }
}
