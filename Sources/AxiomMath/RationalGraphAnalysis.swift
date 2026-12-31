import Foundation

public struct RationalGraphHole: Codable, Sendable, Equatable {
    public let x: Double
    public let exactX: String?
    public let limit: Double?
    public let exactLimit: String?
    public let locationIsApproximate: Bool
    public let method: String
}

public struct PolynomialAsymptote: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case horizontal, oblique, polynomial }
    public let kind: Kind
    public let expression: String
    public let isProven: Bool
    public let method: String
}

/// The exact rational reduction is accompanied by the ORIGINAL domain. It is
/// analysis metadata, never permission to replace a document's source with an
/// unqualified cancelled expression. Roots are located by the shared solver.
public struct RationalGraphAnalysis: Codable, Sendable, Equatable {
    public let source: String
    public let variable: String
    public let domainConditions: [String]
    public let domainIsEmpty: Bool
    public let reducedExpression: String?
    public let excludedEquation: String?
    public let excludedPoints: EquationSolution?
    public let poleEquation: String?
    public let poles: EquationSolution?
    public let holeEquation: String?
    public let holeLocations: EquationSolution?
    public let holes: [RationalGraphHole]
    public let asymptote: PolynomialAsymptote?
    public let diagnostics: [String]
    /// Degrees of the reduced function. Its original domain is retained above.
    public internal(set) var numeratorDegree: Int?
    public internal(set) var denominatorDegree: Int?
    /// Distinct real locations over the entire axis, when proved.
    public internal(set) var realExclusionCount: Int?
    public internal(set) var realPoleCount: Int?
    /// In-interval subset with exact one-sided limits, not an enumeration claim.
    public internal(set) var verticalAsymptotes: [GraphVerticalAsymptote]?
}

extension MathEngine {
    /// Polynomial GCD separates poles from removable holes without comparing
    /// rounded root locations. A nil result means the original expression is
    /// outside the exact rational grammar; it is not a statement about its domain.
    public func analyzeRationalGraph(_ source: String, variable rawVariable: String = "x",
        interval: ClosedRange<Double> = -10...10, tolerance: Double = 1e-9) throws -> RationalGraphAnalysis? {
        let variable = try Self.validatedIdentifier(rawVariable)
        guard interval.lowerBound.isFinite, interval.upperBound.isFinite, interval.lowerBound < interval.upperBound,
              (interval.upperBound - interval.lowerBound).isFinite, tolerance.isFinite, tolerance > 0 else {
            throw MathError.domain("Graph analysis needs a finite increasing interval and positive tolerance")
        }
        let original = try parse(source)
        guard let form = try rationalPolynomial(original, variable: variable) else { return nil }
        var conditions: [String] = [], exclusions = Polynomial.one, empty = false, remaining = 20_000
        func inspect(_ expression: MathExpression, depth: Int = 0) throws {
            try Task.checkCancellation(); remaining -= 1
            guard remaining > 0, depth < 128 else { throw MathError.resourceLimit("Rational domain analysis exceeded its expression budget") }
            switch expression {
            case .unary(_, let child): try inspect(child, depth: depth + 1)
            case .binary(let operation, let left, let right):
                try inspect(left, depth: depth + 1); try inspect(right, depth: depth + 1)
                let required: MathExpression?
                if operation == "/" { required = right }
                else if operation == "^", let power = try exactConstantRational(right, variable: variable), power <= 0 { required = left }
                else { required = nil }
                if let required, let condition = try rationalPolynomial(required, variable: variable) {
                    conditions.append("(\(required)) != 0")
                    if condition.numerator.isZero || condition.denominator.isZero { empty = true; return }
                    let divisor = try Polynomial.gcd(exclusions, condition.numerator)
                    let factor = try condition.numerator.divided(by: divisor).quotient
                    guard exclusions.degree + factor.degree <= 64 else { throw MathError.resourceLimit("Original domain exclusion polynomial exceeds degree 64") }
                    exclusions = exclusions * factor
                }
            default: break
            }
        }
        try inspect(original)
        conditions = Array(Set(conditions)).sorted()
        let notes = [
            "Domain conditions retain the original eager arithmetic expression, including cancelled denominators and zero-base powers.",
            "Polynomial equations describe exact excluded sets. Numeric root coordinates are approximations unless exactX is supplied; the shared solver reports search completeness."
        ]
        if empty || form.denominator.isZero {
            return .init(source: source, variable: variable, domainConditions: conditions, domainIsEmpty: true,
                reducedExpression: nil, excludedEquation: nil, excludedPoints: nil, poleEquation: nil, poles: nil,
                holeEquation: nil, holeLocations: nil, holes: [], asymptote: nil, diagnostics: notes)
        }
        let common = try Polynomial.gcd(form.numerator, form.denominator)
        let numerator = try form.numerator.divided(by: common).quotient
        let denominator = try form.denominator.divided(by: common).quotient
        let reduced = MathExpression.binary("/", numerator.expression(variable: variable), denominator.expression(variable: variable))
        let reducedSource = try simplify(reduced).description
        func equation(_ polynomial: Polynomial) -> String { polynomial.expression(variable: variable).description + "=0" }
        let excludedEquation = exclusions.degree > 0 ? equation(exclusions) : nil
        let excluded = try excludedEquation.map { try solve($0, variable: variable, interval: interval, tolerance: tolerance) }
        let poleEquation = denominator.degree > 0 ? equation(denominator) : nil
        let poles = try poleEquation.map { try solve($0, variable: variable, interval: interval, tolerance: tolerance) }
        var removable = exclusions
        while removable.degree > 0 {
            try Task.checkCancellation()
            let shared = try Polynomial.gcd(removable, denominator)
            if shared.degree == 0 { break }
            removable = try removable.divided(by: shared).quotient
        }
        let holeEquation = removable.degree > 0 ? equation(removable) : nil
        let holeLocations = try holeEquation.map { try solve($0, variable: variable, interval: interval, tolerance: tolerance) }
        // Consume one exact rational per matching display coordinate. Other
        // algebraic holes may round to exactly that same Double, or to one
        // another. Filtering by coordinate equality would erase them.
        var rationalLocations: [Double: [Rational]] = [:]
        for source in holeLocations?.exactRoots ?? [] {
            if let root = try exactConstantRational(parse(source), variable: variable), removable.value(at: root).isZero {
                let projected = try representableRoot(root)
                rationalLocations[projected, default: []].append(root)
            }
        }
        var locations: [(x: Double, exact: Rational?)] = []
        for x in holeLocations?.roots ?? [] {
            locations.append((x, rationalLocations[x]?.popLast()))
        }
        var holes: [RationalGraphHole] = []
        for location in locations {
            try Task.checkCancellation()
            let x = location.x, exactX = location.exact
            let exactLimit: Rational?
            if let exactX {
                exactLimit = try numerator.value(at: exactX).divided(by: denominator.value(at: exactX))
            } else { exactLimit = nil }
            let finite: Double?
            if let exactLimit {
                let projected = try exactLimit.binary64()
                finite = projected.isFinite && (projected != 0 || exactLimit.isZero) ? projected : nil
            } else {
                do {
                    let value = try evaluateReal(reduced, variables: [variable: x])
                    finite = value.isFinite ? value : nil
                } catch is CancellationError { throw CancellationError() }
                catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
                catch { finite = nil }
            }
            let representedX = try Rational(exactBinary64: x)
            holes.append(.init(x: x, exactX: exactX?.description, limit: finite, exactLimit: exactLimit?.description,
                locationIsApproximate: exactX != representedX,
                method: "Exact original-domain exclusion and polynomial GCD separate this removable point from every pole; its limit is evaluated in the reduced rational expression."))
        }
        let asymptote: PolynomialAsymptote?
        if denominator.degree > 0 {
            let division = try numerator.divided(by: denominator)
            let kind: PolynomialAsymptote.Kind = division.quotient.degree == 0 ? .horizontal : division.quotient.degree == 1 ? .oblique : .polynomial
            asymptote = .init(kind: kind, expression: division.quotient.expression(variable: variable).description,
                isProven: true, method: "Exact polynomial division leaves a proper rational remainder, which tends to zero as the variable tends to either infinity.")
        } else { asymptote = nil }
        let poleSet = try GraphRootSet(denominator, interval: interval)
        let holeSet = try GraphRootSet(removable, interval: interval)
        var result = RationalGraphAnalysis(source: source, variable: variable, domainConditions: conditions, domainIsEmpty: false,
            reducedExpression: reducedSource, excludedEquation: excludedEquation, excludedPoints: excluded,
            poleEquation: poleEquation, poles: poles, holeEquation: holeEquation, holeLocations: holeLocations,
            holes: holes, asymptote: asymptote, diagnostics: notes)
        result.numeratorDegree = numerator.degree
        result.denominatorDegree = denominator.degree
        result.realPoleCount = poleSet.realCount
        if let p = poleSet.realCount, let h = holeSet.realCount { result.realExclusionCount = p + h }
        result.verticalAsymptotes = try poleSet.verticalAsymptotes(numerator: numerator, denominator: denominator)
        return result
    }
}
