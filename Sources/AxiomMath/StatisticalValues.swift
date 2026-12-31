import Foundation

/// Serializable distribution parameters. Numerical algorithms are installed
/// through DistributionBackend so this module does not depend on AxiomNumerics.
public struct MathDistribution: Codable, Sendable, Equatable, CustomStringConvertible {
    public enum Family: String, Codable, Sendable {
        case normal, studentT, chiSquared, uniform, binomial, poisson, geometric, discrete, exponential, gamma, beta, f
    }
    public let family: Family
    public let parameters: [Double]
    public let values: [Double]
    public let weights: [Double]
    /// Original typed atoms and weights of an expression-defined discrete law.
    /// Legacy numerical definitions continue to encode only values/weights.
    public private(set) var discreteSource: DiscreteSource?
    package let discreteMeasure: FiniteMeasure?

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.family == rhs.family && lhs.parameters == rhs.parameters &&
        lhs.values == rhs.values && lhs.weights == rhs.weights && lhs.discreteSource == rhs.discreteSource
    }

    public init(family: Family, parameters: [Double] = [], values: [Double] = [], weights: [Double] = []) throws {
        guard parameters.allSatisfy(\.isFinite), values.allSatisfy(\.isFinite), weights.allSatisfy(\.isFinite) else { throw MathError.domain("Distribution parameters must be finite") }
        let valid: Bool
        switch family {
        case .normal: valid = parameters.count == 2 && parameters[1] > 0
        case .studentT: valid = parameters.count == 3 && parameters[0] > 0 && parameters[2] > 0
        case .chiSquared, .exponential: valid = parameters.count == 1 && parameters[0] > 0
        case .uniform: valid = parameters.count == 2 && parameters[0] < parameters[1] && (parameters[1] - parameters[0]).isFinite
        case .binomial: valid = parameters.count == 2 && parameters[0] >= 0 && parameters[0] <= 10_000_000 && parameters[0].rounded() == parameters[0] && (0...1).contains(parameters[1])
        case .poisson: valid = parameters.count == 1 && parameters[0] >= 0
        case .geometric: valid = parameters.count == 1 && (0...1).contains(parameters[0])
        case .gamma, .beta, .f: valid = parameters.count == 2 && parameters[0] > 0 && parameters[1] > 0
        case .discrete:
            valid = parameters.isEmpty && !values.isEmpty && values.count <= 100_000 && values.count == weights.count
                && weights.allSatisfy({ $0 >= 0 }) && weights.contains(where: { $0 > 0 })
        }
        guard valid, family == .discrete || values.isEmpty && weights.isEmpty else { throw MathError.domain("Invalid \(family.rawValue) distribution parameters") }
        self.family = family; self.parameters = parameters; self.values = values; self.weights = weights
        discreteSource = nil
        discreteMeasure = family == .discrete ? try FiniteMeasure(values: values, weights: weights) : nil
    }

    package init(discreteValues: [MathValue], weights: [MathValue]? = nil) throws {
        try self.init(source: DiscreteSource(values: discreteValues, weights: weights))
    }

    private init(source: DiscreteSource) throws {
        guard source.values.count <= 100_000 else { throw MathError.resourceLimit("Discrete support exceeds 100000 values") }
        family = .discrete
        parameters = []
        discreteMeasure = try FiniteMeasure(source: source)
        discreteSource = source
        let support = try source.projected(source.values, support: true)
        let masses = try source.projected(source.weights, support: false)
        // The legacy view is a pair. Never expose partial or mismatched
        // arrays if representing either side would collapse distinct data.
        values = masses.isEmpty ? [] : support
        weights = support.isEmpty ? [] : masses
    }

    private enum CodingKeys: String, CodingKey { case family, parameters, values, weights, discreteSource }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let family = try c.decode(Family.self, forKey: .family)
        let parameters = try c.decodeIfPresent([Double].self, forKey: .parameters) ?? []
        let values = try c.decodeIfPresent([Double].self, forKey: .values) ?? []
        let weights = try c.decodeIfPresent([Double].self, forKey: .weights) ?? []
        if let source = try c.decodeIfPresent(DiscreteSource.self, forKey: .discreteSource) {
            let validated = try MathDistribution(source: source)
            guard family == .discrete, parameters.isEmpty,
                  values.elementsEqual(validated.values, by: { $0.bitPattern == $1.bitPattern }),
                  weights.elementsEqual(validated.weights, by: { $0.bitPattern == $1.bitPattern }) else {
                throw MathError.domain("Discrete parameter projections do not match the supplied source")
            }
            self = validated
        } else {
            try self.init(family: family, parameters: parameters, values: values, weights: weights)
        }
    }

    /// Adding optional provenance must not change an existing random stream
    /// when the legacy binary64 arrays already encoded every value exactly.
    func simulationIdentity() throws -> Self {
        guard let source = discreteSource, values.count == source.values.count, weights.count == source.weights.count else { return self }
        for (inputs, projected) in [(source.values, values), (source.weights, weights)] {
            for (input, number) in zip(inputs, projected) {
                try Task.checkCancellation()
                if case .exact(let rational) = input, try Rational(exactBinary64: number) != rational { return self }
            }
        }
        var result = self
        result.discreteSource = nil
        return result
    }
    public var description: String {
        let name: String
        switch family {
        case .normal: name = "normaldist"
        case .studentT: name = "tdist"
        case .chiSquared: name = "chisqdist"
        case .uniform: name = "uniformdist"
        case .binomial: name = "binomialdist"
        case .poisson: name = "poissondist"
        case .geometric: name = "geodist"
        case .discrete: return discreteSource?.description ?? "discretedist(\(values), \(weights))"
        case .exponential: name = "exponentialdist"
        case .gamma: name = "gammadist"
        case .beta: name = "betadist"
        case .f: name = "fdist"
        }
        return name + "(" + parameters.map { String($0) }.joined(separator: ", ") + ")"
    }
}

public enum DistributionOperation: String, Codable, Sendable {
    case pdf, pmf, cdf, inverseCDF, mean, median, variance, standardDeviation, random
}
/// Random receives [count, resolved UInt64 seed] and returns a list of samples.
/// CDF accepts one upper bound or inclusive lower/upper bounds. Discrete PDF
/// follows nearest-integer evaluation; PMF evaluates the actual support point.
public typealias DistributionBackend = @Sendable (DistributionOperation, MathDistribution, [MathValue]) throws -> MathValue

public enum InferenceKind: String, Codable, Sendable {
    case zTest, tTest, pairedTTest, regressionSlopeTTest, regressionCoefficientTTest, proportionZTest, chiSquareIndependence, chiSquareGoodnessOfFit
}
public enum InferenceAlternative: String, Codable, Sendable { case twoSided, less, greater }

/// Original evaluated data are retained so changing the null hypothesis or
/// confidence level recomputes the actual test, rather than editing its labels.
public struct MathInferenceSpecification: Codable, Sendable, Equatable {
    public let kind: InferenceKind
    public let arguments: [MathValue]
    public let nullValue: Double?
    public let alternative: InferenceAlternative
    public let confidence: Double
    public init(kind: InferenceKind, arguments: [MathValue], nullValue: Double? = nil, alternative: InferenceAlternative = .twoSided, confidence: Double = 0.95) throws {
        guard !arguments.isEmpty, arguments.count <= 1024, nullValue?.isFinite != false, confidence.isFinite, confidence > 0, confidence < 1 else { throw MathError.domain("Invalid inference specification") }
        for argument in arguments { _ = try checked(argument) }
        if kind == .regressionCoefficientTTest {
            guard arguments.count == 1, let parameter = arguments[0].regressionParameterValue, parameter.hasOLSProvenance else {
                throw MathError.unsupported("A coefficient t test requires the original source of an identified linear least-squares coefficient")
            }
        }
        self.kind = kind; self.arguments = arguments; self.nullValue = nullValue; self.alternative = alternative; self.confidence = confidence
    }
    private enum CodingKeys: String, CodingKey { case kind, arguments, nullValue, alternative, confidence }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(kind: c.decode(InferenceKind.self, forKey: .kind), arguments: c.decode([MathValue].self, forKey: .arguments), nullValue: c.decodeIfPresent(Double.self, forKey: .nullValue), alternative: c.decodeIfPresent(InferenceAlternative.self, forKey: .alternative) ?? .twoSided, confidence: c.decodeIfPresent(Double.self, forKey: .confidence) ?? 0.95)
    }
}

public struct MathConfidenceInterval: Codable, Sendable, Equatable, CustomStringConvertible {
    public let lower: Double
    public let upper: Double
    public let confidence: Double
    public let method: String
    public init(lower: Double, upper: Double, confidence: Double, method: String) throws {
        guard lower.isFinite, upper.isFinite, lower <= upper, confidence.isFinite, confidence > 0, confidence < 1 else { throw MathError.domain("A confidence interval requires finite ordered bounds and a level between zero and one") }
        self.lower = lower; self.upper = upper; self.confidence = confidence; self.method = method
    }
    private enum CodingKeys: String, CodingKey { case lower, upper, confidence, method }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(lower: c.decode(Double.self, forKey: .lower), upper: c.decode(Double.self, forKey: .upper), confidence: c.decode(Double.self, forKey: .confidence), method: c.decode(String.self, forKey: .method))
    }
    public var description: String { "\(confidence * 100)% CI [\(lower), \(upper)]" }
}

public struct MathInferenceTest: Codable, Sendable, Equatable, CustomStringConvertible {
    public let specification: MathInferenceSpecification
    public let statistic: Double
    public let pValue: Double
    public let leftPValue: Double?
    public let rightPValue: Double?
    public let degreesOfFreedom: Double?
    public let standardError: Double?
    public let estimate: Double?
    public let nullValue: Double?
    public let confidenceInterval: MathConfidenceInterval?
    public let method: String
    public init(specification: MathInferenceSpecification, statistic: Double, pValue: Double, leftPValue: Double? = nil, rightPValue: Double? = nil, degreesOfFreedom: Double? = nil, standardError: Double? = nil, estimate: Double? = nil, nullValue: Double? = nil, confidenceInterval: MathConfidenceInterval? = nil, method: String) throws {
        let numeric = [statistic, pValue] + [leftPValue, rightPValue, degreesOfFreedom, standardError, estimate, nullValue].compactMap { $0 }
        guard numeric.allSatisfy(\.isFinite), (0...1).contains(pValue), leftPValue.map({ (0...1).contains($0) }) != false,
              rightPValue.map({ (0...1).contains($0) }) != false, degreesOfFreedom.map({ $0 > 0 }) != false,
              standardError.map({ $0 >= 0 }) != false else { throw MathError.domain("An inference result contains invalid numerical fields") }
        if let confidenceInterval, abs(confidenceInterval.confidence - specification.confidence) > 1e-12 { throw MathError.domain("The interval level disagrees with its inference specification") }
        self.specification = specification; self.statistic = statistic; self.pValue = pValue
        self.leftPValue = leftPValue; self.rightPValue = rightPValue; self.degreesOfFreedom = degreesOfFreedom
        self.standardError = standardError; self.estimate = estimate; self.nullValue = nullValue
        self.confidenceInterval = confidenceInterval; self.method = method
    }
    private enum CodingKeys: String, CodingKey { case specification, statistic, pValue, leftPValue, rightPValue, degreesOfFreedom, standardError, estimate, nullValue, confidenceInterval, method }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(specification: c.decode(MathInferenceSpecification.self, forKey: .specification), statistic: c.decode(Double.self, forKey: .statistic), pValue: c.decode(Double.self, forKey: .pValue), leftPValue: c.decodeIfPresent(Double.self, forKey: .leftPValue), rightPValue: c.decodeIfPresent(Double.self, forKey: .rightPValue), degreesOfFreedom: c.decodeIfPresent(Double.self, forKey: .degreesOfFreedom), standardError: c.decodeIfPresent(Double.self, forKey: .standardError), estimate: c.decodeIfPresent(Double.self, forKey: .estimate), nullValue: c.decodeIfPresent(Double.self, forKey: .nullValue), confidenceInterval: c.decodeIfPresent(MathConfidenceInterval.self, forKey: .confidenceInterval), method: c.decode(String.self, forKey: .method))
    }
    public var description: String { "\(method): statistic = \(statistic), p = \(pValue)" }
}

public typealias InferenceBackend = @Sendable (MathInferenceSpecification) throws -> MathInferenceTest

extension MathEngine {
    public mutating func registerDistributionBackend(_ backend: @escaping DistributionBackend) { distributionBackend = backend }
    public mutating func registerInferenceBackend(_ backend: @escaping InferenceBackend) { inferenceBackend = backend }
    public func distributionOperation(_ operation: DistributionOperation, distribution: MathDistribution, arguments: [MathValue] = []) throws -> MathValue {
        try Task.checkCancellation()
        var expectedCount: Int?
        if operation == .random {
            try BuiltinFunctions.arity("distribution.random", arguments, 2...2)
            let count = try BuiltinFunctions.integer(arguments[0])
            guard (0...100_000).contains(count) else { throw MathError.resourceLimit("Random sample count must be in 0...100000") }
            guard case .exact(let seed) = arguments[1], seed.isInteger, UInt64(seed.numerator.description) != nil else { throw MathError.domain("A resolved distribution seed must be an exact UInt64") }
            expectedCount = count
        }
        guard let distributionBackend else { throw MathError.unsupported("Distribution operations require an installed numerical distribution backend") }
        let result = try checked(distributionBackend(operation, distribution, arguments))
        if let expectedCount {
            let values = try result.requireList()
            guard values.count == expectedCount else { throw MathError.dimensionMismatch("The distribution backend returned the wrong number of samples") }
            for value in values {
                try Task.checkCancellation()
                if distribution.family == .discrete, case .exact = value { continue }
                _ = try value.requireReal()
            }
        }
        return result
    }
    public func inference(_ specification: MathInferenceSpecification) throws -> MathInferenceTest {
        try Task.checkCancellation()
        guard let inferenceBackend else { throw MathError.unsupported("Inference tests require an installed numerical inference backend") }
        let result = try inferenceBackend(specification)
        guard result.specification == specification else { throw MathError.domain("The inference backend returned a result for a different specification") }
        return result
    }
}
