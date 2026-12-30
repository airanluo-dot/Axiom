import Foundation

/// Extended endpoints have a portable JSON representation. Nonfinite IEEE
/// values are never written into a JSON number or disguised as a finite value.
public enum CalculusEndpoint: Equatable, Sendable, Codable {
    case finite(Double), negativeInfinity, positiveInfinity

    private enum CodingKeys: String, CodingKey { case kind, value }
    private enum Kind: String, Codable { case finite, negativeInfinity, positiveInfinity }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .finite:
            let value = try container.decode(Double.self, forKey: .value)
            guard value.isFinite else { throw DecodingError.dataCorruptedError(forKey: .value, in: container, debugDescription: "A finite endpoint requires a finite number") }
            self = .finite(value)
        case .negativeInfinity, .positiveInfinity:
            guard !container.contains(.value) else { throw DecodingError.dataCorruptedError(forKey: .value, in: container, debugDescription: "An infinite endpoint has no numeric value") }
            self = try container.decode(Kind.self, forKey: .kind) == .negativeInfinity ? .negativeInfinity : .positiveInfinity
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .finite(let value):
            guard value.isFinite else { throw EncodingError.invalidValue(value, .init(codingPath: encoder.codingPath, debugDescription: "Use an explicit infinite endpoint, never a nonfinite JSON number")) }
            try container.encode(Kind.finite, forKey: .kind); try container.encode(value, forKey: .value)
        case .negativeInfinity: try container.encode(Kind.negativeInfinity, forKey: .kind)
        case .positiveInfinity: try container.encode(Kind.positiveInfinity, forKey: .kind)
        }
    }

    public func validate() throws {
        if case .finite(let value) = self, !value.isFinite { throw MathError.domain("A finite endpoint requires a finite number; use an explicit infinity endpoint") }
    }

    public var finiteValue: Double? { if case .finite(let value) = self { return value }; return nil }
}

public enum LimitClassification: String, Codable, Sendable { case finite, positiveInfinity, negativeInfinity, doesNotExist, undetermined }

public struct LimitOptions: Codable, Sendable, Equatable {
    public var absoluteTolerance: Double
    public var relativeTolerance: Double
    public var maximumIterations: Int
    public var maximumEvaluations: Int
    public var initialScale: Double

    public init(absoluteTolerance: Double = 1e-10, relativeTolerance: Double = 1e-8, maximumIterations: Int = 64, maximumEvaluations: Int = 4096, initialScale: Double = 1) {
        self.absoluteTolerance = absoluteTolerance; self.relativeTolerance = relativeTolerance
        self.maximumIterations = maximumIterations; self.maximumEvaluations = maximumEvaluations; self.initialScale = initialScale
    }

    func validate() throws {
        guard absoluteTolerance.isFinite, absoluteTolerance >= 0, relativeTolerance.isFinite, relativeTolerance >= 0,
              absoluteTolerance > 0 || relativeTolerance > 0, (8...512).contains(maximumIterations),
              (1...100_000).contains(maximumEvaluations), initialScale.isFinite, initialScale > 0 else {
            throw MathError.domain("Limit tolerances must be finite and nonnegative (at least one positive), iterations 8...512, evaluations 1...100000, and initialScale finite and positive")
        }
    }
}

public struct LimitSample: Codable, Sendable, Equatable {
    public let iteration: Int
    public let sequence: Int
    public let x: Double
    public let value: Double?
    public let diagnostic: String?
}

public struct LimitEvidence: Codable, Sendable, Equatable {
    public let side: MathEngine.LimitSide
    public let classification: LimitClassification
    public let value: Double?
    public let exactValue: String?
    public let estimatedError: Double?
    public let isProven: Bool
    public let evaluations: Int
    public let iterations: Int
    public let samples: [LimitSample]
    public let method: String
    public let stopReason: String
    public let diagnostics: [String]
}

public struct LimitAnalysis: Codable, Sendable, Equatable {
    public let point: CalculusEndpoint
    public let side: MathEngine.LimitSide
    public let classification: LimitClassification
    public let value: Double?
    public let exactValue: String?
    public let isProven: Bool
    public let converged: Bool
    public let left: LimitEvidence?
    public let right: LimitEvidence?
    public let evaluations: Int
    public let method: String
    public let diagnostics: [String]

    fileprivate init(point: CalculusEndpoint, side: MathEngine.LimitSide, classification: LimitClassification,
                     value: Double?, exactValue: String?, isProven: Bool, left: LimitEvidence?, right: LimitEvidence?, method: String, diagnostics: [String]) {
        self.point = point; self.side = side; self.classification = classification; self.value = value; self.exactValue = exactValue
        self.isProven = isProven; self.left = left; self.right = right; self.method = method; self.diagnostics = diagnostics
        evaluations = (left?.evaluations ?? 0) + (right?.evaluations ?? 0)
        converged = [.finite, .positiveInfinity, .negativeInfinity].contains(classification)
    }
}

/// Numerical evidence from three distinct approach sequences. A finite black
/// box sample cannot prove a limit, exclude distant behavior, or distinguish
/// every slowly divergent function from a convergent one. All such results
/// remain explicitly unproved. Exact rational limits are handled separately.
public enum NumericalLimits {
    public static func analyze(approaching point: CalculusEndpoint, side: MathEngine.LimitSide = .both,
                               options: LimitOptions = .init(), function: (Double) throws -> Double) throws -> LimitAnalysis {
        try point.validate(); try options.validate(); try Task.checkCancellation()
        var count = 0
        func oneSide(_ direction: MathEngine.LimitSide) throws -> LimitEvidence {
            let initialCount = count
            let offsets = [1.0, sqrt(2.0), (1 + sqrt(5.0)) / 2]
            var samples: [LimitSample] = [], previous: [Double]?, previousEstimate: Double?
            var stable = 0, growth = 0, iterations = 0
            var lastError: Double?, reason = "maximumIterations", lastDiagnostic: String?
            func finish(_ classification: LimitClassification, _ value: Double? = nil, error: Double? = nil, stop: String) -> LimitEvidence {
                var diagnostics = ["Finite binary64 sampling is evidence, not a proof of a mathematical limit."]
                if let lastDiagnostic { diagnostics.append(lastDiagnostic) }
                if classification == .undetermined { diagnostics.append("Failure to establish a limit is not a proof of divergence or nonexistence.") }
                return LimitEvidence(side: direction, classification: classification, value: value, exactValue: nil,
                    estimatedError: error, isProven: false, evaluations: count - initialCount, iterations: iterations, samples: samples,
                    method: "three independently offset geometric sequences with Richardson agreement", stopReason: stop, diagnostics: diagnostics)
            }
            for iteration in 0..<options.maximumIterations {
                try Task.checkCancellation(); iterations = iteration + 1
                var values: [Double] = []
                for (sequence, offset) in offsets.enumerated() {
                    try Task.checkCancellation()
                    guard count < options.maximumEvaluations else { return finish(.undetermined, stop: "evaluationBudgetExhausted") }
                    let distance: Double, x: Double
                    switch point {
                    case .finite(let center):
                        distance = (max(1, abs(center)) * pow(0.5, Double(iteration + 4))) * options.initialScale * offset
                        x = center + (direction == .left ? -distance : distance)
                        if x == center { return finish(.undetermined, stop: "roundoffLimited") }
                    case .positiveInfinity, .negativeInfinity:
                        distance = options.initialScale * pow(2, Double(iteration + 4)) * offset
                        x = point == .negativeInfinity ? -distance : distance
                    }
                    guard x.isFinite, distance.isFinite, distance > 0 else { return finish(.undetermined, stop: "coordinateRangeExceeded") }
                    count += 1
                    do {
                        let value = try function(x)
                        guard value.isFinite else { throw MathError.domain("The sampled function value is nonfinite") }
                        samples.append(.init(iteration: iteration, sequence: sequence, x: x, value: value, diagnostic: nil))
                        values.append(value)
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        let diagnostic = error.localizedDescription
                        samples.append(.init(iteration: iteration, sequence: sequence, x: x, value: nil, diagnostic: diagnostic))
                        lastDiagnostic = "At x=\(x): \(diagnostic)"
                    }
                }
                guard values.count == offsets.count else { previous = nil; previousEstimate = nil; stable = 0; growth = 0; reason = "undefinedApproachSamples"; continue }
                if let prior = previous {
                    let estimates = zip(values, prior).map { $0.0 + ($0.0 - $0.1) }
                    if estimates.allSatisfy(\.isFinite) {
                        // Use one actual extrapolated sequence as the estimate;
                        // agreement is checked against all others. An averaged
                        // sum could overflow or erase a subnormal common value.
                        let estimate = estimates[0]
                        let spread = estimates.map { abs($0 - estimate) }.max() ?? .infinity
                        let temporal = previousEstimate.map { abs(estimate - $0) } ?? .infinity
                        let error = max(spread, temporal)
                        let relativeTarget = options.relativeTolerance * abs(estimate)
                        let target = max(options.absoluteTolerance, relativeTarget.isFinite ? relativeTarget : Double.greatestFiniteMagnitude)
                        let movement = zip(values, prior).map { abs($0.0 - $0.1) }.max() ?? .infinity
                        let movementTarget = max(8 * target, sqrt(max(options.absoluteTolerance, options.relativeTolerance)) * max(1, abs(estimate)))
                        lastError = error.isFinite ? error : nil
                        if error.isFinite, error <= target, movement <= movementTarget { stable += 1 } else { stable = 0 }
                        if iteration >= 7, stable >= 4 { return finish(.finite, estimate, error: error, stop: "estimatedToleranceReached") }
                        previousEstimate = estimate
                    } else { stable = 0; previousEstimate = nil }

                    let sign = values[0].sign
                    let consistentlyGrowing: Bool = zip(values, prior).allSatisfy { pair in
                        let current: Double = pair.0
                        let earlier: Double = pair.1
                        guard current != 0.0, earlier != 0.0 else { return false }
                        guard current.sign == sign, earlier.sign == sign else { return false }
                        let ratio: Double = abs(current) / abs(earlier)
                        return ratio >= 1.1
                    }
                    growth = consistentlyGrowing ? growth + 1 : 0
                    let threshold = max(1e6, 1 / sqrt(max(Double.leastNormalMagnitude, max(options.absoluteTolerance, options.relativeTolerance))))
                    if iteration >= 11, growth >= 8, (values.map(abs).min() ?? 0) > threshold {
                        return finish(sign == .minus ? .negativeInfinity : .positiveInfinity, stop: "consistentUnboundedGrowthEvidence")
                    }
                }
                previous = values
            }
            return finish(.undetermined, error: lastError, stop: reason)
        }

        let left: LimitEvidence?, right: LimitEvidence?
        switch point {
        case .negativeInfinity: left = try oneSide(.left); right = nil
        case .positiveInfinity: left = nil; right = try oneSide(.right)
        case .finite:
            left = side == .right ? nil : try oneSide(.left)
            right = side == .left ? nil : try oneSide(.right)
        }
        return combine(point: point, side: side, left: left, right: right, options: options, method: "numerical limit evidence")
    }

    fileprivate static func combine(point: CalculusEndpoint, side: MathEngine.LimitSide, left: LimitEvidence?, right: LimitEvidence?, options: LimitOptions, method: String) -> LimitAnalysis {
        var diagnostics: [String] = []
        if point.finiteValue == nil { diagnostics.append("An infinite endpoint has one asymptotic direction; the finite-point side selector does not change it.") }
        let evidence = [left, right].compactMap { $0 }
        for item in evidence { for diagnostic in item.diagnostics where !diagnostics.contains(diagnostic) { diagnostics.append(diagnostic) } }
        let proven = !evidence.isEmpty && evidence.allSatisfy(\.isProven)
        let classification: LimitClassification, value: Double?, exactValue: String?
        if let a = left, let b = right {
            if a.classification == .undetermined || b.classification == .undetermined {
                classification = .undetermined; value = nil; exactValue = nil
            } else if a.classification == .finite, b.classification == .finite {
                let agrees: Bool
                if let exactA = a.exactValue, let exactB = b.exactValue { agrees = exactA == exactB }
                else if let numberA = a.value, let numberB = b.value {
                    let scale = max(abs(numberA), abs(numberB))
                    agrees = abs(numberA - numberB) <= max(options.absoluteTolerance, options.relativeTolerance * scale)
                } else { agrees = false }
                classification = agrees ? .finite : .doesNotExist
                if agrees, let numberA = a.value, let numberB = b.value {
                    let difference = numberB - numberA
                    value = difference.isFinite ? numberA + difference / 2 : numberA / 2 + numberB / 2
                } else { value = nil }
                exactValue = agrees && a.exactValue == b.exactValue ? a.exactValue : nil
                if !agrees { diagnostics.append("The left and right finite limits disagree; a common two-sided limit is not established.") }
            } else if a.classification == b.classification {
                classification = a.classification; value = nil; exactValue = nil
            } else {
                classification = .doesNotExist; value = nil; exactValue = nil
                diagnostics.append("The one-sided classifications differ, so they do not define a common two-sided limit.")
            }
        } else if let item = evidence.first {
            classification = item.classification; value = item.value; exactValue = item.exactValue
        } else { classification = .undetermined; value = nil; exactValue = nil }
        return LimitAnalysis(point: point, side: side, classification: classification, value: value, exactValue: exactValue,
                             isProven: proven, left: left, right: right, method: method, diagnostics: diagnostics)
    }
}

extension MathEngine {
    /// Exact rational orders are proven algebraically. Every other supported
    /// expression uses the actual evaluator and remains numerical evidence.
    /// The legacy Double-based `limit` API retains its prior finite-estimate
    /// behavior; clients opt into this typed analysis explicitly.
    public func analyzeLimit(_ source: String, variable rawVariable: String = "x", approaching point: CalculusEndpoint,
                             side: LimitSide = .both, options: LimitOptions = .init()) throws -> LimitAnalysis {
        try point.validate(); try options.validate(); try Task.checkCancellation()
        let variable = Self.canonicalIdentifier(rawVariable), expression = try parse(source)
        var form: (numerator: Polynomial, denominator: Polynomial)?
        var emptyOriginalDomain = false
        do {
            var domainBudget = 20_000
            emptyOriginalDomain = try rationalLimitHasEmptyDomain(expression, variable: variable, remaining: &domainBudget)
            form = try rationalPolynomial(expression, variable: variable)
            if emptyOriginalDomain, form == nil { form = (Polynomial.zero, Polynomial.zero) }
        }
        catch is CancellationError { throw CancellationError() }
        catch { form = nil; emptyOriginalDomain = false }
        if let form {
            func evidence(_ side: LimitSide, classification: LimitClassification, exact: Rational? = nil, explanation: String) -> LimitEvidence {
                let numeric: Double?
                if let exact {
                    let candidate = exact.doubleValue
                    numeric = candidate.isFinite && (candidate != 0 || exact.isZero) ? candidate : nil
                } else { numeric = nil }
                var diagnostics = [explanation]
                if exact != nil, numeric == nil { diagnostics.append("The exact finite limit is outside the nonzero finite binary64 range; use exactValue.") }
                return LimitEvidence(side: side, classification: classification, value: numeric, exactValue: exact?.description,
                    estimatedError: exact?.isZero == true ? 0 : nil, isProven: true, evaluations: 0, iterations: 0, samples: [],
                    method: "exact rational polynomial order and leading-coefficient analysis", stopReason: "algebraicConclusion", diagnostics: diagnostics)
            }
            func order(_ polynomial: Polynomial, at point: Rational) throws -> (Int, Rational)? {
                if polynomial.isZero { return nil }
                var derivative = polynomial
                for exponent in 0...polynomial.degree {
                    try Task.checkCancellation()
                    let value = derivative.value(at: point)
                    if !value.isZero { return (exponent, value) }
                    derivative = derivative.derivative
                }
                return nil
            }
            func exactSide(_ direction: LimitSide) throws -> LimitEvidence {
                if emptyOriginalDomain || form.denominator.isZero {
                    return evidence(direction, classification: .doesNotExist, explanation: "An original denominator or forbidden zero-base power is undefined throughout the punctured real domain. A later inversion or cancellation cannot restore that domain.")
                }
                if form.numerator.isZero { return evidence(direction, classification: .finite, exact: 0, explanation: "The rational numerator is identically zero; isolated original exclusions do not change the punctured-neighborhood limit.") }
                let power: Int, numerator: Rational, denominator: Rational, negativeDirection: Bool
                switch point {
                case .finite(let center):
                    let exactCenter = try Rational(decimal: String(center))
                    guard let a = try order(form.numerator, at: exactCenter), let b = try order(form.denominator, at: exactCenter) else {
                        return evidence(direction, classification: .doesNotExist, explanation: "No nonzero local denominator term exists.")
                    }
                    power = a.0 - b.0; numerator = a.1; denominator = b.1; negativeDirection = direction == .left
                    if power > 0 { return evidence(direction, classification: .finite, exact: 0, explanation: "The numerator vanishes to higher order than the denominator at the exact decimal center.") }
                    if power == 0 { return evidence(direction, classification: .finite, exact: try numerator.divided(by: denominator), explanation: "The common zero orders cancel; the ratio of the first nonzero derivatives gives the removable finite limit.") }
                case .negativeInfinity, .positiveInfinity:
                    power = form.numerator.degree - form.denominator.degree
                    numerator = form.numerator.coefficients.last!; denominator = form.denominator.coefficients.last!
                    negativeDirection = point == .negativeInfinity
                    if power < 0 { return evidence(direction, classification: .finite, exact: 0, explanation: "The denominator degree exceeds the numerator degree.") }
                    if power == 0 { return evidence(direction, classification: .finite, exact: try numerator.divided(by: denominator), explanation: "Equal polynomial degrees give the exact ratio of leading coefficients.") }
                }
                let coefficientNegative = numerator.numerator.isNegative != denominator.numerator.isNegative
                let negative = coefficientNegative != (negativeDirection && abs(power) % 2 == 1)
                return evidence(direction, classification: negative ? .negativeInfinity : .positiveInfinity,
                    explanation: "The exact order and sign of the leading rational term determine this one-sided infinite limit.")
            }
            let left: LimitEvidence?, right: LimitEvidence?
            switch point {
            case .negativeInfinity: left = try exactSide(.left); right = nil
            case .positiveInfinity: left = nil; right = try exactSide(.right)
            case .finite: left = side == .right ? nil : try exactSide(.left); right = side == .left ? nil : try exactSide(.right)
            }
            return NumericalLimits.combine(point: point, side: side, left: left, right: right, options: options, method: "exact rational limit")
        }
        return try NumericalLimits.analyze(approaching: point, side: side, options: options) { x in
            try evaluateReal(expression, variables: [variable: x])
        }
    }

    /// Inspect the ORIGINAL eager arithmetic tree before rational inversion or
    /// cancellation. For example, 1/(1/0) must not become a proven zero limit.
    /// Lazy calls/piecewise branches are deliberately not traversed by this
    /// unconditional-domain proof; their actual domains remain numerical.
    private func rationalLimitHasEmptyDomain(_ expression: MathExpression, variable: String, remaining: inout Int, depth: Int = 0) throws -> Bool {
        try Task.checkCancellation(); remaining -= 1
        guard remaining >= 0, depth <= 128 else { throw MathError.resourceLimit("Original limit domain analysis exceeded its expression budget") }
        switch expression {
        case .unary(let op, let child) where op == "+" || op == "-":
            return try rationalLimitHasEmptyDomain(child, variable: variable, remaining: &remaining, depth: depth + 1)
        case .binary(let op, let a, let b) where ["+", "-", "*", "/", "^"].contains(op):
            if try rationalLimitHasEmptyDomain(a, variable: variable, remaining: &remaining, depth: depth + 1) { return true }
            if try rationalLimitHasEmptyDomain(b, variable: variable, remaining: &remaining, depth: depth + 1) { return true }
            if op == "/", let denominator = try rationalPolynomial(b, variable: variable), denominator.numerator.isZero { return true }
            if op == "^", let power = try rationalPolynomial(b, variable: variable),
               power.numerator.degree == 0, power.denominator.degree == 0, !power.denominator.isZero {
                let exponent = try power.numerator.coefficients[0].divided(by: power.denominator.coefficients[0])
                if exponent <= 0, let base = try rationalPolynomial(a, variable: variable), base.numerator.isZero { return true }
            }
            return false
        default: return false
        }
    }
}
