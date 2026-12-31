import Foundation

public struct NumericalResult: Codable, Sendable, Equatable {
    public var value: Double
    public var estimatedError: Double?
    public var evaluations: Int
    public var method: String
    public var converged: Bool
    public init(value: Double, estimatedError: Double?, evaluations: Int, method: String, converged: Bool = true) {
        self.value = value; self.estimatedError = estimatedError; self.evaluations = evaluations; self.method = method; self.converged = converged
    }
}

public struct EquationSolution: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable { case finite, none, identity, undetermined }
    public var status: Status
    public var roots: [Double]
    public var exactRoots: [String]
    public var excludedPoints: [Double]
    /// The exact subset of excludedPoints. Distinct values can share a
    /// display coordinate. Nil when decoding reports from older versions.
    public var exactExcludedPoints: [String]?
    /// Whether all original rational-domain exclusions in this interval were
    /// resolved. Separate from completeness of the accepted solution set.
    public var exclusionsAreComplete: Bool?
    public var method: String
    public var notes: [String]
    /// True only when the implemented algebraic method establishes all real solutions in the requested interval.
    public var isComplete: Bool
    public init(status: Status, roots: [Double], exactRoots: [String] = [], excludedPoints: [Double] = [], method: String, notes: [String] = [], isComplete: Bool = false) {
        self.status = status; self.roots = roots; self.exactRoots = exactRoots; self.excludedPoints = excludedPoints; self.method = method; self.notes = notes; self.isComplete = isComplete
    }
}

/// Internal observations of operations actually performed by the shared solver.
/// They do not provide a second root search or alter the public result schema.
struct PolynomialSolveFactor: Sendable {
    let polynomial: Polynomial
    let multiplicity: Int
}

enum PolynomialSolveEvent: Sendable {
    case emptyOriginalDomain
    case rationalForm(numerator: Polynomial, denominator: Polynomial)
    case excludedFactor(before: Polynomial, factor: Polynomial, after: Polynomial, condition: Polynomial)
    case rationalFactor(before: Polynomial, root: Rational, after: Polynomial)
    case squareFreeReduction(before: Polynomial, repeated: Polynomial, after: Polynomial)
    case nativeFactorization(before: Polynomial, content: Rational, factors: [PolynomialSolveFactor])
    case remainder(Polynomial)
    case noRealRoots(Polynomial)
}

public struct ODEPoint: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

extension MathEngine {
    /// Adaptive Simpson quadrature over a finite interval. The reported error is
    /// an estimator, not a proof; discontinuities and nonconvergence are surfaced.
    /// Numerical reference: https://dlmf.nist.gov/3.5
    public func integrateNumerically(_ source: String, variable: String = "x", lower: Double, upper: Double, tolerance: Double = 1e-9) throws -> NumericalResult {
        try integrateNumerically(parse(source), variable: variable, lower: lower, upper: upper, tolerance: tolerance)
    }
    public func integrateNumerically(_ expression: MathExpression, variable rawVariable: String = "x", lower: Double, upper: Double, tolerance: Double = 1e-9) throws -> NumericalResult {
        let variable = Self.canonicalIdentifier(rawVariable)
        let sample = integrationSampler(expression, variable: variable)
        return try NumericalQuadrature.integrate(lower: lower, upper: upper, tolerance: tolerance) { try sample($0).requireReal() }
    }

    public enum LimitSide: String, Codable, Sendable { case left, right, both }
    /// Finite numerical limit estimate using three independently offset
    /// sequences. Agreement is an estimate, not a proof that the limit exists.
    public func limit(_ source: String, variable rawVariable: String = "x", approaching point: Double, side: LimitSide = .both, tolerance: Double = 1e-8) throws -> NumericalResult {
        let variable = Self.canonicalIdentifier(rawVariable)
        let expression = try parse(source)
        guard !point.isNaN, tolerance > 0, tolerance.isFinite else { throw MathError.domain("A valid limit point and positive tolerance are required") }
        var evaluations = 0
        func oneSide(_ direction: Double) throws -> (Double, Double) {
            let offsets = [1.0, sqrt(2.0), (1 + sqrt(5.0)) / 2]
            var previous: [Double]?, previousExtrapolation: [Double]?, stable = 0
            var lastError = Double.infinity
            for exponent in 4...64 {
                let h = pow(2, -Double(exponent)) * max(1, abs(point.isFinite ? point : 1))
                let samples = offsets.map { offset in
                    point.isFinite ? point + direction * h * offset : (point > 0 ? 1 : -1) * pow(2, Double(exponent)) * offset
                }
                if point.isFinite && samples.contains(point) { break }
                let values = try samples.map { x in
                    evaluations += 1
                    return try evaluateReal(expression, variables: [variable: x])
                }
                if let previous {
                    let extrapolated = zip(values, previous).map { value, prior in value + (value - prior) }
                    guard extrapolated.allSatisfy(\.isFinite) else { throw MathError.nonConvergence("The requested limit is not finite") }
                    if let prior = previousExtrapolation {
                        let scale = max(1, extrapolated.map(abs).max() ?? 1)
                        let sequenceError = zip(extrapolated, prior).map { abs($0.0 - $0.1) }.max() ?? .infinity
                        let disagreement = extrapolated.map { abs($0 - extrapolated[0]) }.max() ?? .infinity
                        lastError = max(sequenceError, disagreement)
                        let change = zip(values, previous).map { abs($0.0 - $0.1) }.max() ?? .infinity
                        if lastError <= tolerance * scale, change <= sqrt(tolerance) * scale { stable += 1 } else { stable = 0 }
                        if stable >= 3 { return (extrapolated[0], lastError) }
                    }
                    previousExtrapolation = extrapolated
                }
                previous = values
            }
            throw MathError.nonConvergence("The requested limit is divergent, oscillatory, or unresolved at this tolerance")
        }
        if !point.isFinite || side != .both {
            let result = try oneSide(side == .left ? -1 : 1)
            return NumericalResult(value: result.0, estimatedError: result.1, evaluations: evaluations, method: "one-sided Richardson estimate with three independent approach sequences")
        }
        let left = try oneSide(-1), right = try oneSide(1)
        let discrepancy = abs(left.0 - right.0)
        guard discrepancy <= tolerance * max(1, abs(left.0), abs(right.0)) else { throw MathError.domain("The left and right limits disagree") }
        return NumericalResult(value: left.0 + (right.0 - left.0) / 2, estimatedError: max(left.1, right.1, discrepancy / 2), evaluations: evaluations, method: "two-sided Richardson estimate with three independent approach sequences")
    }

    public func series(_ source: String, variable rawVariable: String = "x", about point: Double = 0, order: Int = 6) throws -> MathExpression {
        let variable = Self.canonicalIdentifier(rawVariable)
        guard point.isFinite, (0...20).contains(order) else { throw MathError.domain("Taylor expansion requires a finite center and order in 0...20") }
        var current = try parse(source); let center = try Rational(decimal: String(point))
        var factorial = BigInteger.one, terms: [MathExpression] = []
        for degree in 0...order {
            if degree > 0 { current = try derivative(current, variable: variable); factorial = factorial * BigInteger(Int64(degree)) }
            let value = try evaluate(current, bindings: [variable: .exact(center)])
            let coefficientValue = try arithmetic("/", value, .exact(Rational(factorial)))
            let coefficient: MathExpression
            switch coefficientValue {
            case .exact(let rational): coefficient = .number(rational)
            case .real(let number): coefficient = .real(number)
            default: throw MathError.unsupported("Taylor coefficients must be real")
            }
            if degree == 0 { terms.append(coefficient) }
            else { terms.append(.binary("*", coefficient, .binary("^", .binary("-", .symbol(variable), .number(center)), .number(Rational(Int64(degree)))))) }
        }
        return try simplify(terms.dropFirst().reduce(terms[0]) { .binary("+", $0, $1) })
    }

    /// Fixed-step fourth-order Runge–Kutta for y' = f(x,y). No error bound is claimed.
    public func solveODE(_ source: String, initialX: Double, initialY: Double, endX: Double, steps: Int = 1000) throws -> [ODEPoint] {
        guard initialX.isFinite, initialY.isFinite, endX.isFinite, (1...100_000).contains(steps) else { throw MathError.domain("ODE needs finite initial data and steps in 1...100000") }
        let expression = try parse(source), h = (endX - initialX) / Double(steps)
        guard h.isFinite else { throw MathError.domain("ODE interval overflows binary64") }
        func f(_ x: Double, _ y: Double) throws -> Double { try evaluateReal(expression, variables: ["x": x, "t": x, "y": y]) }
        var x = initialX, y = initialY, result = [ODEPoint(x: initialX, y: initialY)]
        for index in 0..<steps {
            let k1 = try f(x, y), k2 = try f(x + h / 2, y + h * k1 / 2)
            let k3 = try f(x + h / 2, y + h * k2 / 2), k4 = try f(x + h, y + h * k3)
            y += h / 6 * (k1 + 2 * k2 + 2 * k3 + k4); x = initialX + Double(index + 1) * h
            guard y.isFinite else { throw MathError.nonConvergence("ODE solution became nonfinite") }
            result.append(ODEPoint(x: x, y: y))
        }
        return result
    }

    /// Real equation solving with validation against the original unsimplified equation.
    /// Numerical root finding reference: https://dlmf.nist.gov/3.8
    public func solve(_ equation: String, variable rawVariable: String = "x", interval: ClosedRange<Double> = -100...100, tolerance: Double = 1e-9) throws -> EquationSolution {
        try solveRecordingPolynomialSteps(equation, variable: rawVariable, interval: interval,
            tolerance: tolerance, polynomialOnly: false, record: nil)
    }

    func solveRecordingPolynomialSteps(_ equation: String, variable rawVariable: String,
                                      interval: ClosedRange<Double>, tolerance: Double,
                                      polynomialOnly: Bool, record: ((PolynomialSolveEvent) -> Void)?) throws -> EquationSolution {
        let variable = Self.canonicalIdentifier(rawVariable)
        guard interval.lowerBound.isFinite, interval.upperBound.isFinite, interval.lowerBound < interval.upperBound,
              (interval.upperBound - interval.lowerBound).isFinite, tolerance > 0, tolerance.isFinite else {
            throw MathError.domain("Solving requires a finite increasing interval and positive tolerance")
        }
        let parsed = try parse(equation)
        let lhs: MathExpression, rhs: MathExpression
        if case .binary("=", let a, let b) = parsed { lhs = a; rhs = b } else { lhs = parsed; rhs = .number(0) }
        let residual = MathExpression.binary("-", lhs, rhs)
        var domainBudget = 20_000
        let leftDomainEmpty = try rationalArithmeticHasEmptyDomain(lhs, variable: variable, remaining: &domainBudget)
        var rightDomainEmpty = false
        if !leftDomainEmpty { rightDomainEmpty = try rationalArithmeticHasEmptyDomain(rhs, variable: variable, remaining: &domainBudget) }
        if leftDomainEmpty || rightDomainEmpty {
            record?(.emptyOriginalDomain)
            return .init(status: .none, roots: [], method: "exact original arithmetic-domain analysis",
                notes: ["An original eager arithmetic subexpression is undefined throughout the requested interval. A later inversion or cancellation cannot turn it into an identity."], isComplete: true)
        }
        let exactLower = try Rational(exactBinary64: interval.lowerBound)
        let exactUpper = try Rational(exactBinary64: interval.upperBound)
        var polynomialScaleAllowed = false

        func scale(_ expression: MathExpression, root: Double) throws -> Double {
            switch expression {
            case .binary(let op, let a, let b) where op == "+" || op == "-":
                let sum = try scale(a, root: root) + scale(b, root: root)
                return sum.isFinite ? sum : .greatestFiniteMagnitude
            case .unary(_, let value): return try scale(value, root: root)
            default: return abs(try solverAttempt { try evaluateReal(expression, variables: [variable: root]) } ?? 0)
            }
        }
        func exactScale(_ expression: MathExpression, point: Rational) throws -> Rational? {
            // A product can hide cancellation in a polynomial factor. Its
            // coefficient norm is allowed only when both original equation
            // sides are globally defined polynomials. A large polynomial
            // subtree must not mask an unrelated near-pole residual.
            // The original equation has already been evaluated before this is
            // used; no domain/value check or requested tolerance is bypassed.
            if polynomialScaleAllowed, case .binary("*", _, _) = expression,
               let polynomial = try polynomial(expression, variable: variable) {
                let magnitude = point < 0 ? -point : point
                var norm = Rational(0)
                for coefficient in polynomial.coefficients.reversed() {
                    try Task.checkCancellation()
                    norm = norm * magnitude + (coefficient < 0 ? -coefficient : coefficient)
                }
                return norm
            }
            switch expression {
            case .binary(let op, let a, let b) where op == "+" || op == "-":
                guard let left = try exactScale(a, point: point), let right = try exactScale(b, point: point) else { return nil }
                return left + right
            case .unary(_, let child): return try exactScale(child, point: point)
            default:
                guard let value = try solverAttempt({ try evaluate(expression, bindings: [variable: .exact(point)]) }),
                      case .exact(let rational) = value else { return nil }
                return rational.numerator.isNegative ? -rational : rational
            }
        }
        func valid(_ root: Double, intervalProven: Bool = false) throws -> Bool {
            guard intervalProven || interval.contains(root) else { return false }
            let point = try Rational(decimal: String(root))
            let a = try solverAttempt { try evaluate(lhs, bindings: [variable: .exact(point)]) }
            let b = try solverAttempt { try evaluate(rhs, bindings: [variable: .exact(point)]) }
            if case .exact(let left)? = a, case .exact(let right)? = b,
               let threshold = try solverAttempt({ try Rational(decimal: String(tolerance * 10)) }) {
                let difference = left - right
                let magnitude = difference.numerator.isNegative ? -difference : difference
                let leftScale = try exactScale(lhs, point: point) ?? (left.numerator.isNegative ? -left : left)
                let rightScale = try exactScale(rhs, point: point) ?? (right.numerator.isNegative ? -right : right)
                return magnitude <= max(Rational(1), leftScale, rightScale) * threshold
            }
            guard let first = try solverAttempt({ try evaluateReal(lhs, variables: [variable: root]) }),
                  let second = try solverAttempt({ try evaluateReal(rhs, variables: [variable: root]) }) else { return false }
            let normalization = max(1, try scale(lhs, root: root), try scale(rhs, root: root))
            return abs(first - second) / normalization <= tolerance * 10
        }
        func validExact(_ point: Rational) throws -> Bool {
            guard point >= exactLower, point <= exactUpper else { return false }
            guard let first = try solverAttempt({ try evaluate(lhs, bindings: [variable: .exact(point)]) }),
                  let second = try solverAttempt({ try evaluate(rhs, bindings: [variable: .exact(point)]) }) else { return false }
            if case .exact(let a) = first, case .exact(let b) = second { return a == b }
            // A proven simplification can leave non-rational builtins in the
            // original source, for example sin(0)+x. Keep the exact coordinate
            // binding rather than evaluating a nearby Double input instead.
            guard let a = try solverAttempt({ try first.requireReal() }),
                  let b = try solverAttempt({ try second.requireReal() }) else { return false }
            return abs(a - b) / max(1, abs(a), abs(b)) <= tolerance * 10
        }

        let originalForm = try rationalPolynomial(residual, variable: variable)
        var algebraicForm = originalForm
        if algebraicForm == nil, let simplified = try solverAttempt({ try simplify(residual) }) {
            algebraicForm = try rationalPolynomial(simplified, variable: variable)
        }
        var domainPolynomials = try denominatorPolynomials(lhs, variable: variable)
            + denominatorPolynomials(rhs, variable: variable)
        if let form = algebraicForm { domainPolynomials.append(form.denominator) }
        let exclusions = try polynomialExclusions(domainPolynomials, variable: variable, interval: interval,
            tolerance: tolerance, originalFormKnown: originalForm != nil)
        if let form = algebraicForm {
            if form.denominator.isZero {
                record?(.emptyOriginalDomain)
                return EquationSolution(status: .none, roots: [], method: "exact rational polynomial",
                    notes: ["The equation is undefined for every value of the variable."], isComplete: true)
            }
            record?(.rationalForm(numerator: form.numerator, denominator: form.denominator))
            if form.numerator.isZero {
                record?(.remainder(form.numerator))
                return exclusions.attaching(to: EquationSolution(status: .identity, roots: [], method: "exact rational polynomial identity",
                    notes: ["Every value in the requested interval where the original equation is defined is a solution."],
                    isComplete: exclusions.complete))
            }
            var allowedNumerator = form.numerator
            if domainPolynomials.allSatisfy({ $0.degree == 0 && !$0.isZero }),
               try polynomial(lhs, variable: variable) != nil,
               try polynomial(rhs, variable: variable) != nil {
                polynomialScaleAllowed = true
            }
            for condition in domainPolynomials where condition.degree > 0 {
                while allowedNumerator.degree > 0 {
                    let common = try Polynomial.gcd(allowedNumerator, condition)
                    if common.degree == 0 { break }
                    let quotient = try allowedNumerator.divided(by: common).quotient
                    record?(.excludedFactor(before: allowedNumerator, factor: common, after: quotient, condition: condition))
                    allowedNumerator = quotient
                }
            }
            var accepted: [(coordinate: Double, exact: String?)] = []
            var exactCandidates = Set<Rational>()
            var unverifiedCandidate = false
            func acceptExact(_ root: Rational) throws {
                guard root >= exactLower, root <= exactUpper else { return }
                guard exactCandidates.insert(root).inserted else { return }
                let coordinate = try representableRoot(root)
                if try validExact(root) { accepted.append((coordinate, root.description)) }
                else { unverifiedCandidate = true }
            }
            // Keep the existing rational-root and repeated-factor operations
            // that supply the verified teaching trace. Original denominator
            // factors have already been removed; candidates still require
            // substitution in the original equation.
            var rationalFactorsRemoved = 0
            var removedRepeatedFactors = false
            while allowedNumerator.degree > 2 {
                try Task.checkCancellation()
                guard let root = try rationalRoot(allowedNumerator) else {
                    // Reuse the existing exact polynomial GCD only after the
                    // bounded rational search stops. For rational-coefficient P,
                    // P/gcd(P,P') preserves distinct zeros; it is not equal to P.
                    let repeated = try Polynomial.gcd(allowedNumerator, allowedNumerator.derivative)
                    guard repeated.degree > 0 else { break }
                    let division = try allowedNumerator.divided(by: repeated)
                    guard division.remainder.isZero, division.quotient.degree < allowedNumerator.degree else {
                        throw MathError.nonConvergence("Exact repeated-factor reduction could not be verified")
                    }
                    record?(.squareFreeReduction(before: allowedNumerator, repeated: repeated, after: division.quotient))
                    allowedNumerator = division.quotient
                    removedRepeatedFactors = true
                    continue
                }
                try acceptExact(root)
                repeat {
                    try Task.checkCancellation()
                    let quotient = allowedNumerator.dividedByLinearRoot(root)
                    record?(.rationalFactor(before: allowedNumerator, root: root, after: quotient))
                    allowedNumerator = quotient
                    rationalFactorsRemoved += 1
                } while allowedNumerator.degree > 0 && allowedNumerator.value(at: root).isZero
            }
            var remainingFactors = [allowedNumerator]
            var nativeFactorCount = 0
            if allowedNumerator.degree > 2 {
                let factorization = try NativePolynomial.factor(allowedNumerator.coefficients)
                let factors = factorization.factors.map {
                    PolynomialSolveFactor(polynomial: Polynomial($0.coefficients), multiplicity: $0.multiplicity)
                }
                // NativePolynomial validates the typed representation and the C
                // bridge verifies the complete exact product before returning.
                // Multiplicity changes no distinct real-root branch.
                remainingFactors = factors.map(\.polynomial)
                nativeFactorCount = factors.count
                record?(.nativeFactorization(before: allowedNumerator, content: factorization.content, factors: factors))
            }
            var provedEmptyFactorCount = 0
            var unresolvedHigherDegree = false
            func resolveRemaining(_ remaining: Polynomial) throws {
                record?(.remainder(remaining))
                if remaining.degree == 1 {
                    try acceptExact((-remaining.coefficients[0]).divided(by: remaining.coefficients[1]))
                } else if remaining.degree == 2 {
                    let a = remaining.coefficients[2], b = remaining.coefficients[1], c = remaining.coefficients[0]
                    let discriminant = b * b - Rational(4) * a * c
                    if discriminant.isZero {
                        try acceptExact((-b).divided(by: Rational(2) * a))
                    } else if discriminant > 0 {
                        let numeratorRoot = try discriminant.numerator.squareRoot()
                        let denominatorRoot = try discriminant.denominator.squareRoot()
                        if numeratorRoot.remainder.isZero, denominatorRoot.remainder.isZero {
                            let radical = try Rational(numeratorRoot.root, denominatorRoot.root)
                            try acceptExact((-b - radical).divided(by: Rational(2) * a))
                            try acceptExact((-b + radical).divided(by: Rational(2) * a))
                        } else {
                            let roots = try projectedIrrationalQuadraticRoots(a: a, b: b, discriminant: discriminant,
                                lower: exactLower, upper: exactUpper)
                            for pair in roots {
                                if try valid(pair.root, intervalProven: true) {
                                    accepted.append((pair.root, pair.exact))
                                } else { unverifiedCandidate = true }
                            }
                        }
                    }
                } else if remaining.degree > 2 {
                    // Native factorization already verifies an exact product of
                    // distinct squarefree integer factors. A zero Sturm count
                    // proves no real roots anywhere, hence none in this interval.
                    // A positive count is not root isolation or completeness.
                    if remaining.degree <= 4, remaining.coefficients.allSatisfy(\.isInteger) {
                        let factor = RationalPolynomialFactorization.Factor(
                            coefficients: remaining.coefficients, multiplicity: 1)
                        if try factor.realRootCount() == 0 {
                            provedEmptyFactorCount += 1
                            record?(.noRealRoots(remaining))
                            return
                        }
                    }
                    unresolvedHigherDegree = true
                    for root in try polynomialRoots(remaining, interval: interval, tolerance: tolerance) {
                        try Task.checkCancellation()
                        let exactCoordinate = try Rational(exactBinary64: root)
                        if remaining.value(at: exactCoordinate).isZero { try acceptExact(exactCoordinate) }
                        else if try valid(root) { accepted.append((root, nil)) }
                        else { unverifiedCandidate = true }
                    }
                }
            }
            for factor in remainingFactors {
                try Task.checkCancellation()
                try resolveRemaining(factor)
            }
            accepted.sort { $0.coordinate < $1.coordinate }
            let roots = accepted.map(\.coordinate), exact = accepted.compactMap(\.exact)
            let complete = !unresolvedHigherDegree && !unverifiedCandidate
            let status: EquationSolution.Status = roots.isEmpty ? (complete ? .none : .undetermined) : .finite
            var notes = ["Real solutions within [\(interval.lowerBound), \(interval.upperBound)].",
                "Common factors at original denominator zeros are excluded algebraically, including irrational zeros.",
                "Exact rational roots are verified by exact substitution in the original equation. roots contains binary64 display coordinates; distinct exact roots can share a coordinate, and evaluating a rounded coordinate near a pole may be unstable."]
            if rationalFactorsRemoved > 0 {
                notes.append("\(rationalFactorsRemoved) rational linear factors, including multiplicities, were removed by exact division. The remaining polynomial has degree \(allowedNumerator.degree).")
            }
            if removedRepeatedFactors {
                notes.append("Exact gcd(P,P′) reduction removed repeated polynomial factors while preserving distinct real zeros. Multiplicities do not create additional solutions; original-domain and interval checks still apply.")
            }
            if nativeFactorCount > 0 {
                notes.append("The native exact rational-polynomial backend produced \(nativeFactorCount) distinct factor branches after the existing rational-root and repeated-factor steps. Its complete product was verified exactly; each branch retains the original-domain and interval checks.")
            }
            if provedEmptyFactorCount > 0 {
                notes.append("Exact native Sturm counting proved that \(provedEmptyFactorCount) higher-degree factor branches have no roots over the real numbers. They add no real solutions; this does not assert absence of complex roots.")
            }
            if unresolvedHigherDegree {
                notes.append("A higher-degree factor branch remains unresolved by the implemented algebraic root methods. Its roots are numerical approximations unless separately verified exactly; completeness is not established for the whole equation.")
            }
            if unverifiedCandidate { notes.append("Some algebraic candidates could not be verified at the available numerical precision. This is not a proof that those roots do not exist, and completeness is not claimed.") }
            return exclusions.attaching(to: EquationSolution(status: status, roots: roots, exactRoots: exact,
                method: "rational polynomial isolation with original-domain validation", notes: notes, isComplete: complete))
        }
        if polynomialOnly {
            throw MathError.unsupported("Equation derivations require a recognized exact rational-polynomial equation; no verified algebraic trace is available for this form")
        }
        func f(_ x: Double) throws -> Double? { try solverAttempt { try evaluateReal(residual, variables: [variable: x]) } }
        let count = 2048, width = interval.upperBound - interval.lowerBound
        var roots: [Double] = [], previous: (Double, Double)?, beforePrevious: (Double, Double)?
        var unresolvedZeroRegion = false
        for index in 0...count {
            if index & 63 == 0 { try Task.checkCancellation() }
            let x = interval.lowerBound + width * Double(index) / Double(count)
            guard let y = try f(x), y.isFinite else { previous = nil; beforePrevious = nil; continue }
            if y == 0, try valid(x) { roots.append(x) }
            if let previous {
                if previous.1 == 0 && y == 0, try f(previous.0 + (x - previous.0) / 2) == 0 { unresolvedZeroRegion = true }
                if previous.1.sign != y.sign,
                   let root = try bisect(lower: previous.0, upper: x, tolerance: tolerance, function: f), try valid(root) { roots.append(root) }
                if let beforePrevious, abs(previous.1) < abs(beforePrevious.1), abs(previous.1) < abs(y),
                   let root = try newton(initial: previous.0, interval: interval, tolerance: tolerance, function: f), try valid(root) { roots.append(root) }
            }
            beforePrevious = previous; previous = (x, y)
        }
        if unresolvedZeroRegion {
            return exclusions.attaching(to: EquationSolution(status: .undetermined, roots: [], method: "numerical zero-region detection",
                notes: ["The residual vanishes at neighboring sample points. This may indicate a continuum of solutions, an identity, or numerical cancellation; a finite solution list is not established."], isComplete: false))
        }
        roots = uniqueRoots(try roots.filter { try valid($0) }, tolerance: tolerance)
        return exclusions.attaching(to: EquationSolution(status: roots.isEmpty ? .undetermined : .finite, roots: roots,
            method: "sampled brackets and safeguarded Newton with original-domain validation",
            notes: ["The search is limited to the requested interval; completeness is not established.", roots.isEmpty ? "No root was confirmed. This does not prove that no solution exists." : "Every returned root was checked in the original equation."], isComplete: false))
    }

    /// Higher irreducible factors have no rational roots. A change in exact
    /// sign at two dyadic sample coordinates witnesses a real exclusion
    /// strictly between them. Approximate critical points only partition the
    /// search. They cannot establish the completeness of the excluded set.
    func bracketedExclusionCoordinates(_ polynomial: Polynomial, interval: ClosedRange<Double>, tolerance: Double) throws -> [Double] {
        let critical = try polynomialRoots(polynomial.derivative, interval: interval, tolerance: tolerance)
        let bounds = Array(Set([interval.lowerBound, interval.upperBound] + critical.filter { interval.contains($0) })).sorted()
        func sign(_ x: Double) throws -> Double? {
            try Task.checkCancellation()
            let value = try polynomial.value(at: Rational(exactBinary64: x))
            return value.isZero ? 0 : value < 0 ? -1 : 1
        }
        var results: [Double] = []
        for (a, b) in zip(bounds, bounds.dropFirst()) {
            if let root = try bisect(lower: a, upper: b, tolerance: min(tolerance, Double.ulpOfOne), function: sign), root != 0 {
                results.append(root)
            }
        }
        return results
    }

    private func polynomialRoots(_ polynomial: Polynomial, interval: ClosedRange<Double>, tolerance: Double) throws -> [Double] {
        try Task.checkCancellation()
        if polynomial.degree == 0 { return [] }
        let exactLower = try Rational(exactBinary64: interval.lowerBound)
        let exactUpper = try Rational(exactBinary64: interval.upperBound)
        if polynomial.degree == 1 {
            let exact = try (-polynomial.coefficients[0]).divided(by: polynomial.coefficients[1])
            guard exact >= exactLower, exact <= exactUpper else { return [] }
            return [try representableRoot(exact)]
        }
        if polynomial.degree == 2 {
            let a = polynomial.coefficients[2], b = polynomial.coefficients[1], c = polynomial.coefficients[0]
            let discriminant = b * b - Rational(4) * a * c
            if discriminant < 0 { return [] }
            if discriminant.isZero {
                let exact = try (-b).divided(by: Rational(2) * a)
                guard exact >= exactLower, exact <= exactUpper else { return [] }
                return [try representableRoot(exact)]
            }
            let numeratorRoot = try discriminant.numerator.squareRoot()
            let denominatorRoot = try discriminant.denominator.squareRoot()
            if numeratorRoot.remainder.isZero, denominatorRoot.remainder.isZero {
                let radical = try Rational(numeratorRoot.root, denominatorRoot.root)
                let exactRoots = try [(-b - radical).divided(by: Rational(2) * a),
                    (-b + radical).divided(by: Rational(2) * a)]
                return try exactRoots.filter { $0 >= exactLower && $0 <= exactUpper }.map(representableRoot).sorted()
            }
            let pairs = try projectedIrrationalQuadraticRoots(a: a, b: b, discriminant: discriminant,
                lower: exactLower, upper: exactUpper)
            return pairs.map(\.root).sorted()
        }
        let coefficients = try polynomial.coefficients.map { try $0.binary64() }
        guard coefficients.allSatisfy(\.isFinite), zip(coefficients, polynomial.coefficients).allSatisfy({ $0.0 != 0 || $0.1.isZero }) else { throw MathError.resourceLimit("Polynomial coefficients cannot be represented reliably in binary64") }
        let repeated = try Polynomial.gcd(polynomial, polynomial.derivative)
        if repeated.degree > 0 {
            let quotient = try polynomial.divided(by: repeated).quotient
            return uniqueRoots(try polynomialRoots(quotient, interval: interval, tolerance: tolerance) + polynomialRoots(repeated, interval: interval, tolerance: tolerance), tolerance: tolerance)
        }
        let critical = try polynomialRoots(polynomial.derivative, interval: interval, tolerance: tolerance)
        // Exact low-degree membership above can admit a display coordinate a
        // little outside the interval. Only these numerical sampling locations
        // are clipped and deduplicated; this does not establish root membership.
        let samples = critical.map { min(interval.upperBound, max(interval.lowerBound, $0)) }
        let bounds = Array(Set([interval.lowerBound] + samples + [interval.upperBound])).sorted()
        func f(_ x: Double) -> Double? { let value = coefficients.reversed().reduce(0.0) { $0*x + $1 }; return value.isFinite ? value : nil }
        var roots: [Double] = []
        for x in bounds {
            let exactX = try Rational(exactBinary64: x)
            if polynomial.value(at: exactX).isZero { roots.append(x) }
        }
        for index in 0..<(bounds.count - 1) {
            if let a = f(bounds[index]), let b = f(bounds[index + 1]), a.sign != b.sign, let root = try bisect(lower: bounds[index], upper: bounds[index + 1], tolerance: tolerance, function: f) { roots.append(root) }
        }
        return uniqueRoots(roots, tolerance: tolerance)
    }
}

/// A domain hole is an absent sample; cancellation and exhausted resources are
/// operation failures. Do not turn either control signal into a rejected root.
private func solverAttempt<T>(_ operation: () throws -> T) throws -> T? {
    do { return try operation() }
    catch is CancellationError { throw CancellationError() }
    catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
    catch { return nil }
}

private func uniqueRoots(_ values: [Double], tolerance: Double) -> [Double] {
    var result: [Double] = []
    for value in values.sorted() {
        if let last = result.last, abs(value - last) <= tolerance * 20 * max(1, abs(value), abs(last)) { continue }
        result.append(value)
    }
    return result
}

func representableRoot(_ value: Rational) throws -> Double {
    let root = try value.binary64()
    guard root.isFinite, root != 0 || value.isZero else { throw MathError.resourceLimit("A real root is outside binary64 range; retain the exact equation or use decimal arithmetic") }
    return root
}

/// Compares (-b + radicalSign*sqrt(discriminant))/(2*a) with an exact
/// rational endpoint. Callers provide a nonzero a, positive discriminant and
/// radicalSign of ±1. Sign classification happens before squaring, so no
/// inequality is lost when the radical term or the denominator is negative.
private func compareQuadraticRoot(a: Rational, b: Rational, discriminant: Rational,
                                  radicalSign: Int, to endpoint: Rational) throws -> Int {
    try Task.checkCancellation()
    let shiftedEndpoint = Rational(2) * a * endpoint + b
    let numeratorComparison: Int
    if radicalSign > 0 {
        if shiftedEndpoint < 0 { numeratorComparison = 1 }
        else {
            let difference = discriminant - shiftedEndpoint * shiftedEndpoint
            numeratorComparison = difference.isZero ? 0 : (difference < 0 ? -1 : 1)
        }
    } else {
        if shiftedEndpoint >= 0 { numeratorComparison = -1 }
        else {
            let difference = shiftedEndpoint * shiftedEndpoint - discriminant
            numeratorComparison = difference.isZero ? 0 : (difference < 0 ? -1 : 1)
        }
    }
    return a < 0 ? -numeratorComparison : numeratorComparison
}

/// Project only members of the requested closed interval. An out-of-range
/// conjugate need not have a finite Double. The caller has already handled
/// zero and rational-square discriminants by exact rational substitution.
func projectedIrrationalQuadraticRoots(a: Rational, b: Rational, discriminant: Rational,
                                       lower: Rational, upper: Rational) throws -> [(root: Double, exact: String)] {
    var results: [(root: Double, exact: String)] = []
    for sign in [-1, 1] {
        let lo = try compareQuadraticRoot(a: a, b: b, discriminant: discriminant, radicalSign: sign, to: lower)
        let hi = try compareQuadraticRoot(a: a, b: b, discriminant: discriminant, radicalSign: sign, to: upper)
        guard lo >= 0, hi <= 0 else { continue }
        let center = try (-b).divided(by: 2 * a)
        let square = try discriminant.divided(by: 4 * a * a)
        let positiveOffset = (sign > 0) == (a > 0)
        let squaredCenter = center * center
        let root: Double
        var projection = MathEngine()
        if !center.isZero, positiveOffset != (center > 0), square <= 4 * squaredCenter {
            // For opposite signs rationalize h ± sqrt(q) before projection.
            // Here sqrt(q)/|h| <= 2, so the denominator stays in [1,3]
            // even if h and the discarded conjugate exceed binary64 range.
            let numerator = try (squaredCenter - square).divided(by: center)
            let ratio = try square.divided(by: squaredCenter)
            projection.constants = ["n": .exact(numerator), "q": .exact(ratio)]
            root = try projection.highPrecisionBinary64("n/(1+builtin(sqrt,q))")
        } else {
            // Same-sign terms, a zero shift, or a radical larger than twice
            // the shift. No subtraction of nearly equal terms is needed.
            projection.constants = ["h": .exact(center), "q": .exact(square)]
            root = try projection.highPrecisionBinary64(positiveOffset ? "h+builtin(sqrt,q)" : "h-builtin(sqrt,q)")
        }
        let op = sign < 0 ? "-" : "+"
        let exact = "(-(\(b)) \(op) builtin(sqrt,\(discriminant)))/(2*(\(a)))"
        results.append((root, exact))
    }
    return results
}

private func bisect(lower: Double, upper: Double, tolerance: Double, function: (Double) throws -> Double?) throws -> Double? {
    var a = lower, b = upper
    guard var fa = try function(a), let fb = try function(b), fa.sign != fb.sign else { return nil }
    for _ in 0..<160 {
        try Task.checkCancellation()
        let middle = a + (b - a) / 2
        guard let fm = try function(middle), fm.isFinite else { return nil }
        if fm == 0 { return middle }
        if abs(b - a) <= tolerance * max(1, abs(middle)) { return middle }
        if fa.sign == fm.sign { a = middle; fa = fm } else { b = middle }
    }
    return nil
}

private func newton(initial: Double, interval: ClosedRange<Double>, tolerance: Double, function: (Double) throws -> Double?) throws -> Double? {
    var x = initial
    for _ in 0..<100 {
        try Task.checkCancellation()
        guard let value = try function(x) else { return nil }
        if value == 0 { return x }
        let h = pow(Double.ulpOfOne, 1.0 / 3) * max(1, abs(x))
        guard let above = try function(x + h), let below = try function(x - h) else { return nil }
        let derivative = (above - below) / (2 * h)
        guard derivative.isFinite, derivative != 0 else { return nil }
        let next = x - value / derivative
        guard next.isFinite, interval.contains(next) else { return nil }
        if abs(next - x) <= tolerance * max(1, abs(next)), let residual = try function(next), abs(residual) <= tolerance { return next }
        x = next
    }
    return nil
}

/// Finite integrals share the same adaptive Simpson rule, panel order and
/// independent grids. A matrix step is accepted only when every entry meets
/// the local error budget.
enum NumericalQuadrature {
    struct BudgetExhausted: Error { let limit: Int }

    static func integrate(lower: Double, upper: Double, tolerance: Double, maximumEvaluations: Int = 500_000,
                          function: (Double) throws -> Double) throws -> NumericalResult {
        do {
            let result = try adaptive(lower: lower, upper: upper, tolerance: tolerance,
                                      maximumEvaluations: maximumEvaluations, zero: 0.0,
                                      acceptable: { $0 <= $1 }, function: function)
            return NumericalResult(value: result.value, estimatedError: result.error, evaluations: result.evaluations,
                method: lower == upper ? "adaptive Simpson" : "adaptive Simpson with agreement on independent initial grids")
        } catch let stop as BudgetExhausted {
            throw MathError.nonConvergence("Quadrature exceeded \(stop.limit) evaluations")
        }
    }

    static func validate(lower: Double, upper: Double, tolerance: Double, maximumEvaluations: Int) throws {
        try Task.checkCancellation()
        guard lower.isFinite, upper.isFinite, (upper - lower).isFinite, tolerance.isFinite, tolerance > 0 else {
            throw MathError.domain("Integration needs finite bounds and positive tolerance")
        }
        guard (1...500_000).contains(maximumEvaluations) else {
            throw MathError.domain("Quadrature requires an evaluation budget between 1 and 500000")
        }
    }

    static func adaptive<Value: QuadratureValue>(lower: Double, upper: Double, tolerance: Double, maximumEvaluations: Int,
                                                  zero: Value, coordinateMap: ((Double) -> Double)? = nil,
                                                  acceptable: (Value, Double) -> Bool,
                                                  function: (Double) throws -> Value) throws
        -> (value: Value, error: Value, evaluations: Int, reductionDepth: Int) {
        try validate(lower: lower, upper: upper, tolerance: tolerance, maximumEvaluations: maximumEvaluations)
        if lower == upper { return (zero, zero, 0, 0) }
        let a = min(lower, upper), b = max(lower, upper), sign = lower < upper ? 1.0 : -1.0
        let recursionLimit = 22
        var count = 0, subdivisions = 0
        func f(_ position: Double) throws -> Value {
            guard count < maximumEvaluations else { throw BudgetExhausted(limit: maximumEvaluations) }
            count += 1
            if count & 255 == 0 { try Task.checkCancellation() }
            let x = coordinateMap?(position) ?? position
            guard x.isFinite else { throw MathError.nonConvergence("Quadrature produced a nonfinite coordinate") }
            let value = try function(x)
            guard value.quadratureFinite else { throw MathError.domain("Integrand is undefined or nonfinite") }
            return value
        }
        func simpson(_ width: Double, _ left: Value, _ middle: Value, _ right: Value) throws -> Value {
            try Value.combine(left, middle, right) { width / 6 * ($0 + 4 * $1 + $2) }
        }
        func add(_ lhs: Value, _ rhs: Value) throws -> Value {
            try Value.combine(lhs, rhs, zero) { a, b, _ in a + b }
        }
        func recurse(_ a: Double, _ b: Double, _ fa: Value, _ fm: Value, _ fb: Value, _ estimate: Value,
                     _ budget: Double, _ depth: Int) throws -> (Value, Value) {
            subdivisions = max(subdivisions, recursionLimit - depth)
            let middle = a + (b - a) / 2
            let lm = a + (middle - a) / 2, rm = middle + (b - middle) / 2
            guard lm != a && rm != b else { throw MathError.nonConvergence("Quadrature reached binary64 resolution before tolerance") }
            if let map = coordinateMap {
                guard map(a) < map(lm), map(lm) < map(middle), map(middle) < map(rm), map(rm) < map(b) else {
                    throw MathError.nonConvergence("Mapped quadrature points reached the original coordinate resolution")
                }
            }
            let fl = try f(lm), fr = try f(rm)
            let left = try simpson(middle - a, fa, fl, fm)
            let right = try simpson(b - middle, fm, fr, fb)
            let error = try Value.combine(left, right, estimate) { abs($0 + $1 - $2) / 15 }
            if acceptable(error, budget) {
                return (try Value.combine(left, right, estimate) { $0 + $1 + ($0 + $1 - $2) / 15 }, error)
            }
            guard depth > 0 else { throw MathError.nonConvergence("Adaptive quadrature did not converge; split the interval at known discontinuities") }
            let l = try recurse(a, middle, fa, fl, fm, left, budget / 2, depth - 1)
            let r = try recurse(middle, b, fm, fr, fb, right, budget / 2, depth - 1)
            return try (add(l.0, r.0), add(l.1, r.1))
        }
        func integrateGrid(panels: Int) throws -> (value: Value, error: Value) {
            var result = zero, error = zero
            func coordinate(_ index: Int) -> Double {
                // a + (b - a) can lose the endpoint b under cancellation.
                if index == 0 { return a }
                if index == panels { return b }
                let product = (b - a) * Double(index)
                return a + (product.isFinite ? product / Double(panels) : (b - a) * (Double(index) / Double(panels)))
            }
            for panel in 0..<panels {
                let left = coordinate(panel), right = coordinate(panel + 1)
                let middle = left + (right - left) / 2
                let fa = try f(left), fm = try f(middle), fb = try f(right)
                let initial = try simpson(right - left, fa, fm, fb)
                let part = try recurse(left, right, fa, fm, fb, initial, tolerance / (4 * Double(panels)), recursionLimit)
                result = try add(result, part.0)
                error = try add(error, part.1)
            }
            guard result.quadratureFinite, error.quadratureFinite else { throw MathError.nonConvergence("Quadrature result is not finite") }
            return (result, error)
        }
        // Dyadic nodes alone can all coincide with zeros of a periodic
        // integrand. Require agreement on two nonnested initial grids.
        var previous: (value: Value, error: Value)?
        for panels in [16, 17, 31, 47] {
            let current = try integrateGrid(panels: panels)
            if let previous {
                let discrepancy = try Value.combine(current.value, previous.value, zero) { x, y, _ in abs(x - y) }
                let error = try Value.combine(current.error, previous.error, discrepancy) { max($0, $1, $2) }
                if acceptable(error, tolerance) {
                    try Task.checkCancellation()
                    let value = try Value.combine(current.value, zero, zero) { result, _, _ in sign * result }
                    // Each leaf contributes through a single recursive path
                    // and the panel accumulator. Grids are compared, never summed.
                    return (value, error, count, subdivisions + panels)
                }
            }
            previous = current
        }
        throw MathError.nonConvergence("Independent quadrature grids disagree; subdivide at known discontinuities or oscillations")
    }
}

protocol QuadratureValue {
    var quadratureFinite: Bool { get }
    static func combine(_ a: Self, _ b: Self, _ c: Self, _ body: (Double, Double, Double) -> Double) throws -> Self
}

extension Double: QuadratureValue {
    var quadratureFinite: Bool { isFinite }
    static func combine(_ a: Double, _ b: Double, _ c: Double, _ body: (Double, Double, Double) -> Double) -> Double {
        body(a, b, c)
    }
}
