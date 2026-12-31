import Foundation

enum StatisticalConstructors {
    static let distributionNames: Set<String> = ["normaldist", "tdist", "chisqdist", "uniformdist", "binomialdist", "poissondist", "geodist", "discretedist", "exponentialdist", "gammadist", "betadist", "fdist"]
    static let inferenceNames: [String: InferenceKind] = ["ztest": .zTest, "ttest": .tTest, "pairedttest": .pairedTTest, "slopetest": .regressionSlopeTTest, "zproptest": .proportionZTest, "chisqtest": .chiSquareIndependence, "chisqgof": .chiSquareGoodnessOfFit]

    static func apply(_ rawName: String, _ values: [MathValue], engine: MathEngine) throws -> MathValue? {
        let name = rawName.lowercased()
        let selectedKind: InferenceKind? = name == "ttest" && values.count == 1 && values[0].regressionParameterValue != nil
            ? .regressionCoefficientTTest : inferenceNames[name]
        if let kind = selectedKind {
            let counts: ClosedRange<Int>
            switch kind {
            case .zTest: counts = 2...6
            case .tTest: counts = 1...6
            case .pairedTTest, .regressionSlopeTTest: counts = 2...2
            case .regressionCoefficientTTest: counts = 1...1
            case .proportionZTest: counts = 2...4
            case .chiSquareIndependence: counts = 1...1024
            case .chiSquareGoodnessOfFit: counts = 1...2
            }
            try BuiltinFunctions.arity(name, values, counts)
            let specification = try MathInferenceSpecification(kind: kind, arguments: values)
            return .inferenceTest(try engine.inference(specification))
        }
        guard distributionNames.contains(name) else { return nil }
        let counts: ClosedRange<Int>
        switch name {
        case "normaldist", "uniformdist": counts = 0...2
        case "tdist": counts = 1...3
        case "binomialdist", "gammadist", "discretedist": counts = 1...2
        case "betadist", "fdist": counts = 2...2
        default: counts = 1...1
        }
        try BuiltinFunctions.arity(name, values, counts)
        if name == "discretedist" {
            let support = try values[0].requireList().map { try $0.requireReal() }
            let weights = values.count == 2 ? try values[1].requireList().map { try $0.requireReal() } : Array(repeating: 1.0, count: support.count)
            return .distribution(try MathDistribution(family: .discrete, values: support, weights: weights))
        }
        return try broadcastArguments(values) { arguments in
            if name == "binomialdist", case .exact(let count) = arguments[0], !count.isInteger {
                throw MathError.domain("Binomial trial count must be an integer")
            }
            let probabilityIndex: Int? = name == "binomialdist" && arguments.count == 2 ? 1 : (name == "geodist" ? 0 : nil)
            if let index = probabilityIndex, case .exact(let probability) = arguments[index] {
                guard probability >= 0, probability <= 1 else {
                    throw MathError.domain("Invalid exact distribution probability")
                }
            }
            if name == "uniformdist" {
                let lower = arguments.first ?? .integer(0), upper = arguments.count > 1 ? arguments[1] : .integer(1)
                if case .exact(let a) = lower, case .exact(let b) = upper, a >= b {
                    throw MathError.domain("Invalid uniform distribution parameters")
                }
            }
            let p = try arguments.map { try $0.requireReal() }
            if let index = probabilityIndex, case .exact(let probability) = arguments[index],
               probability > 0, probability < 1, p[index] == 0 || p[index] == 1 {
                throw MathError.resourceLimit("An interior exact probability becomes an endpoint in binary64; this distribution requires greater parameter precision")
            }
            if name == "uniformdist" {
                let lower = arguments.first ?? .integer(0), upper = arguments.count > 1 ? arguments[1] : .integer(1)
                if case .exact(let a) = lower, case .exact(let b) = upper, a < b,
                   (p.first ?? 0) == (p.count > 1 ? p[1] : 1) {
                    throw MathError.resourceLimit("Distinct exact uniform endpoints cannot be separated in binary64")
                }
            }
            let family: MathDistribution.Family, parameters: [Double]
            switch name {
            case "normaldist": family = .normal; parameters = [p.first ?? 0, p.count > 1 ? p[1] : 1]
            case "tdist": family = .studentT; parameters = [p[0], p.count > 1 ? p[1] : 0, p.count > 2 ? p[2] : 1]
            case "chisqdist": family = .chiSquared; parameters = p
            case "uniformdist": family = .uniform; parameters = [p.first ?? 0, p.count > 1 ? p[1] : 1]
            case "binomialdist": family = .binomial; parameters = [p[0], p.count > 1 ? p[1] : 0.5]
            case "poissondist": family = .poisson; parameters = p
            case "geodist": family = .geometric; parameters = p
            case "exponentialdist": family = .exponential; parameters = p
            case "gammadist": family = .gamma; parameters = [p[0], p.count > 1 ? p[1] : 1]
            case "betadist": family = .beta; parameters = p
            case "fdist": family = .f; parameters = p
            default: throw MathError.unknownFunction(name)
            }
            return .distribution(try MathDistribution(family: family, parameters: parameters))
        }
    }
}

extension MathEngine {
    /// Resolves a statistical property after its receiver and arguments have
    /// been evaluated. Member names are descriptors, never free variables.
    func statisticalMember(_ rawName: String, receiver: MathValue, arguments: [MathValue]) throws -> MathValue {
        let name = rawName.lowercased()
        let counts: ClosedRange<Int>
        switch name {
        case "pdf", "pmf", "inversecdf", "quantile", "null": counts = 1...1
        case "cdf": counts = 1...2
        case "conf": counts = 0...1
        case "mean", "median", "var", "variance", "stdev", "stddev", "p", "pleft", "pright", "score", "statistic", "dof", "df", "stderr", "estimate", "lower", "upper", "confidence", "level": counts = 0...0
        default: throw MathError.unsupported("Unknown statistical property or method: \(rawName)")
        }
        try BuiltinFunctions.arity(".\(rawName)", arguments, counts)
        return try broadcastArguments([receiver] + arguments) { values in
            let args = Array(values.dropFirst())
            switch values[0] {
            case .distribution(let distribution):
                let operation: DistributionOperation
                switch name {
                case "pdf": operation = .pdf
                case "pmf":
                    guard [.binomial, .poisson, .geometric, .discrete].contains(distribution.family) else { throw MathError.domain("A probability mass function requires a discrete distribution; use .pdf for a density") }
                    operation = .pmf
                case "cdf":
                    if args.count == 2 {
                        // Check the original order before projecting adjacent exact
                        // normal bounds. Preserve the typed arguments for the backend.
                        let ordered: Bool
                        if distribution.family == .normal {
                            let bounds = try ListStatistics.exactValues(args)
                            ordered = bounds[0] <= bounds[1]
                        } else {
                            ordered = try args[0].requireReal() <= args[1].requireReal()
                        }
                        guard ordered else { throw MathError.domain("CDF interval bounds must be ordered from lower to upper") }
                    }
                    operation = .cdf
                case "inversecdf", "quantile": operation = .inverseCDF
                case "mean": operation = .mean
                case "median": operation = .median
                case "var", "variance": operation = .variance
                case "stdev", "stddev": operation = .standardDeviation
                default: throw MathError.unsupported("A distribution has no .\(rawName) member")
                }
                return try distributionOperation(operation, distribution: distribution, arguments: args)
            case .inferenceTest(let test):
                func field(_ value: Double?) throws -> MathValue {
                    guard let value else { throw MathError.domain(".\(rawName) is not defined for this test") }
                    return .real(value)
                }
                switch name {
                case "p": return .real(test.pValue)
                case "pleft": return try field(test.leftPValue)
                case "pright": return try field(test.rightPValue)
                case "score", "statistic": return .real(test.statistic)
                case "dof", "df": return try field(test.degreesOfFreedom)
                case "stderr": return try field(test.standardError)
                case "estimate": return try field(test.estimate)
                case "confidence", "level": return .real(test.specification.confidence)
                case "null", "conf":
                    guard test.specification.kind != .chiSquareIndependence, test.specification.kind != .chiSquareGoodnessOfFit else { throw MathError.unsupported("Chi-square tests do not define this null-value or confidence-interval operation") }
                    if name == "conf", args.isEmpty {
                        guard let interval = test.confidenceInterval else { throw MathError.domain("This test has no confidence interval") }
                        return .confidenceInterval(interval)
                    }
                    let value = try args[0].requireReal(), old = test.specification
                    let specification = try MathInferenceSpecification(kind: old.kind, arguments: old.arguments, nullValue: name == "null" ? value : old.nullValue, alternative: old.alternative, confidence: name == "conf" ? value : old.confidence)
                    let updated = try inference(specification)
                    if name == "null" { return .inferenceTest(updated) }
                    guard let interval = updated.confidenceInterval else { throw MathError.domain("This test has no confidence interval") }
                    return .confidenceInterval(interval)
                default: throw MathError.unsupported("An inference test has no .\(rawName) member")
                }
            case .confidenceInterval(let interval):
                switch name {
                case "lower": return .real(interval.lower)
                case "upper": return .real(interval.upper)
                case "confidence", "level": return .real(interval.confidence)
                default: throw MathError.unsupported("A confidence interval has no .\(rawName) member")
                }
            default: throw MathError.domain(".\(rawName) requires a distribution, inference test, or confidence interval")
            }
        }
    }
}
