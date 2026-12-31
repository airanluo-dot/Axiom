import Foundation

/// A finite end limit along one of the two real directions.
public struct GraphHorizontalAsymptote: Codable, Equatable, Sendable {
    public let direction: LimitClassification
    public let y: Double
    public let exactY: String
}

/// Proven features of one standard elementary function of a rational
/// affine argument. No attempt is made to infer a rule from sampled values.
public struct ElementaryGraphAnalysis: Codable, Equatable, Sendable {
    public struct Point: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case zero, minimum, maximum }
        public let kind: Kind
        public let x: Double
        public let exactX: String
        public let y: Double
        public let exactY: String
        public let approximateLocation: Bool
        public let stationary: Bool
        public let method: String
    }
    public let function: String
    public let argumentSlope: String
    public let argumentIntercept: String
    public let verticalAsymptotes: [GraphVerticalAsymptote]
    public let horizontalAsymptotes: [GraphHorizontalAsymptote]
    public let points: [Point]
    /// Enumeration is restricted to the requested finite interval.
    public let zerosEnumerated: Bool
    public let stationaryPointsEnumerated: Bool
}

private struct GraphAxisValue {
    let value: Double
    let exact: String
    let approximate: Bool

    init(_ rational: Rational) throws {
        value = try representableRoot(rational)
        exact = rational.description
        approximate = try Rational(exactBinary64: value) != rational
    }

    /// Establish a unique binary64 coordinate from outward-rounded pi bounds.
    init(multiple: Rational, offset: Rational, pi: (Rational, Rational)) throws {
        if multiple.isZero { try self.init(offset); return }
        let x = try (multiple * pi.0 + offset).binary64()
        let y = try (multiple * pi.1 + offset).binary64()
        guard x.bitPattern == y.bitPattern, x.isFinite, x != 0 else {
            throw DecimalPrecisionAmbiguity(message: "Graph coordinate needs tighter bounds for pi")
        }
        let term = multiple == 1 ? "builtin(pi)" : multiple == -1 ? "-builtin(pi)" : "(\(multiple))*builtin(pi)"
        let source = offset.isZero ? term : "(\(term) + (\(offset)))"
        self.init(value: x, exact: source)
    }

    private init(value: Double, exact: String) {
        self.value = value; self.exact = exact; approximate = true
    }
}

private struct ElementaryGraphBuilder {
    typealias Point = ElementaryGraphAnalysis.Point
    typealias Limit = LimitClassification
    let name: String
    let slope: Rational
    let intercept: Rational
    let degrees: Bool
    let bounds: ClosedRange<Rational>
    let budget: Int
    var vertical: [GraphVerticalAsymptote] = []
    var horizontal: [GraphHorizontalAsymptote] = []
    var points: [Point] = []
    var zerosEnumerated = true
    var stationaryEnumerated = true

    func finish() -> ElementaryGraphAnalysis {
        .init(function: name, argumentSlope: slope.description, argumentIntercept: intercept.description,
              verticalAsymptotes: vertical.sorted { $0.x < $1.x },
              horizontalAsymptotes: horizontal, points: points.sorted { $0.x < $1.x },
              zerosEnumerated: zerosEnumerated, stationaryPointsEnumerated: stationaryEnumerated)
    }

    func location(_ level: Rational) throws -> GraphAxisValue? {
        let x = try (level - intercept).divided(by: slope)
        return bounds.contains(x) ? try GraphAxisValue(x) : nil
    }

    mutating func append(_ kind: Point.Kind, at x: GraphAxisValue, y: GraphAxisValue,
                         stationary: Bool = false, method: String) throws {
        guard points.count < budget else { throw MathError.resourceLimit("Too many elementary features in the selected interval") }
        points.append(.init(kind: kind, x: x.value, exactX: x.exact, y: y.value, exactY: y.exact,
                            approximateLocation: x.approximate || y.approximate, stationary: stationary, method: method))
    }

    mutating func zero(_ level: Rational) throws {
        if let x = try location(level) {
            try append(.zero, at: x, y: GraphAxisValue(0), method: "Solve the standard real zero condition for the original affine argument.")
        }
    }

    mutating func endpoint(_ level: Rational, y: GraphAxisValue, kind: Point.Kind, stationary: Bool = false) throws {
        if let x = try location(level) {
            try append(kind, at: x, y: y, stationary: stationary, method: stationary
                ? "The standard function changes monotonicity at this point of its affine argument."
                : "A finite endpoint of the real domain is included. Monotonicity on the adjacent branch proves the one-sided extremum.")
        }
    }

    /// The sides are in argument order. Reverse them once for a negative slope.
    mutating func infinite(at x: GraphAxisValue, left: Limit?, right: Limit?, order: Int? = nil) throws {
        guard vertical.count < budget else { throw MathError.resourceLimit("Too many vertical asymptotes in the selected interval") }
        vertical.append(.init(x: x.value, exactX: x.exact, locationIsApproximate: x.approximate,
            leftLimit: slope > 0 ? left : right, rightLimit: slope > 0 ? right : left, poleOrder: order,
            method: "One-sided real limits of \(name) at the exact argument boundary, accounting for the orientation of its affine argument."))
    }

    mutating func singular(_ level: Rational, left: Limit?, right: Limit?, order: Int? = nil) throws {
        if let x = try location(level) { try infinite(at: x, left: left, right: right, order: order) }
    }

    mutating func ends(_ left: GraphAxisValue?, _ right: GraphAxisValue?) {
        for (direction, target) in [(Limit.negativeInfinity, slope > 0 ? left : right),
                                    (Limit.positiveInfinity, slope > 0 ? right : left)] {
            if let target { horizontal.append(.init(direction: direction, y: target.value, exactY: target.exact)) }
        }
    }

    /// For sine, cosine and their quotients every zero, stationary point or
    /// pole occurs at one of the quarter turns. Compute the *integer* bounds
    /// before projecting any coordinate, even for nearly equal endpoints.
    mutating func circular(pi: (Rational, Rational), arithmetic: DecimalArithmetic) throws {
        let p = slope * bounds.lowerBound + intercept
        let q = slope * bounds.upperBound + intercept
        func index(_ y: Rational, roundUp: Bool) throws -> BigInteger {
            func bound(_ divisor: Rational) throws -> BigInteger {
                let r = try y.divided(by: divisor)
                return try roundUp ? arithmetic.ceilQuotient(r.numerator, r.denominator)
                                   : arithmetic.floorQuotient(r.numerator, r.denominator)
            }
            if degrees { return try bound(90) }
            let lower = try bound(pi.0.divided(by: 2))
            let upper = try bound(pi.1.divided(by: 2))
            guard lower == upper else { throw DecimalPrecisionAmbiguity(message: "A viewport edge intersects a quarter-turn enclosure") }
            return lower
        }
        var k = try index(min(p,q), roundUp: true)
        let last = try index(max(p,q), roundUp: false)
        guard k <= last else { return }
        guard last - k < BigInteger(Int64(2 * budget)) else {
            throw MathError.resourceLimit("Too many trigonometric features. Narrow the interval or raise maximumPoints.")
        }
        let shift = try (-intercept).divided(by: slope)
        while k <= last {
            try Task.checkCancellation()
            let remainder = try k.quotientAndRemainder(dividingBy: 4).remainder
            guard let residue = remainder.int64Value else { throw MathError.nonConvergence("Invalid quarter-turn remainder") }
            let n = (residue + 4) % 4
            let sinZero = n.isMultiple(of: 2), positive = n < 2
            let x: GraphAxisValue
            if degrees {
                x = try GraphAxisValue((Rational(k) * 90 - intercept).divided(by: slope))
            } else {
                x = try GraphAxisValue(multiple: Rational(k).divided(by: 2 * slope), offset: shift, pi: pi)
            }
            let sineDenominator = name == "cot" || name == "csc"
            let cosineDenominator = name == "tan" || name == "sec"
            let sineNumerator = name == "sin" || name == "tan"
            let cosineNumerator = name == "cos" || name == "cot"
            if (sinZero && sineDenominator) || (!sinZero && cosineDenominator) {
                let rightPositive = name == "cot" || (name == "csc" && positive) || (name == "sec" && !positive)
                try infinite(at: x, left: rightPositive ? .negativeInfinity : .positiveInfinity,
                             right: rightPositive ? .positiveInfinity : .negativeInfinity, order: 1)
            } else if (sinZero && sineNumerator) || (!sinZero && cosineNumerator) {
                try append(.zero, at: x, y: GraphAxisValue(0), method: "The numerator vanishes at this exact quarter turn and the denominator is nonzero.")
            } else {
                let reciprocal = name == "csc" || name == "sec"
                try append(positive != reciprocal ? .maximum : .minimum, at: x,
                    y: GraphAxisValue(positive ? 1 : -1), stationary: true,
                    method: "The exact quarter turn and the sign of the second derivative determine the local extremum.")
            }
            k = k + .one
        }
    }
}

extension MathEngine {
    /// Only a direct, unshadowed standard operation with a true affine real
    /// argument is eligible. In particular, cancellation of x/x must not
    /// remove an original hole or turn a guarded input into a total one.
    package func elementaryGraph(_ expression: MathExpression, variable: String,
        interval: ClosedRange<Double>, maximumPoints: Int) throws -> ElementaryGraphAnalysis? {
        guard case .call(let raw, var args) = expression else { return nil }
        var key = Self.canonicalIdentifier(raw)
        if key == "builtin" {
            guard case .symbol(let spelling) = args.first else { return nil }
            key = Self.canonicalIdentifier(spelling)
            args.removeFirst()
        } else if nativeFunctions[key] != nil || userFunctions[key] != nil { return nil }
        let name = key.lowercased()
        let circular = ["sin","cos","tan","cot","csc","sec"].contains(name)
        let inverse = ["asin","arcsin","acos","arccos","atan","arctan","acot","arccot","asec","arcsec","acsc","arccsc"].contains(name)
        let root = name == "root" || name == "nthroot"
        guard circular || inverse || root || [
            "exp","ln","log","log2","log10","sqrt","cbrt","sinh","cosh","tanh","sech","coth","csch",
            "asinh","arcsinh","acosh","arccosh","atanh","arctanh","asech","acsch","acoth"
        ].contains(name) else { return nil }
        let validArity = root ? args.count == 2 : name == "log" ? (1...2).contains(args.count) : args.count == 1
        guard validArity, let affine = try polynomial(args[0], variable: variable), affine.degree == 1,
              try denominatorPolynomials(args[0], variable: variable).allSatisfy({ $0.degree == 0 && !$0.isZero }) else { return nil }
        var parameter: Rational?
        if args.count == 2 {
            guard let value = try MathEngine().exactConstantRational(args[1], variable: variable),
                  try denominatorPolynomials(args[1], variable: variable).allSatisfy({ $0.degree == 0 && !$0.isZero })
            else { return nil }
            if root {
                guard value.isInteger, !value.isZero, value >= -100_000, value <= 100_000 else { return nil }
            } else if value <= 0 || value == 1 { return nil }
            parameter = value
        }
        try Task.checkCancellation()
        let bounds = try Rational(exactBinary64: interval.lowerBound)...Rational(exactBinary64: interval.upperBound)
        let degrees = options.angleUnit == .degrees
        let builder = ElementaryGraphBuilder(name: name, slope: affine.coefficients[1],
            intercept: affine.coefficients[0], degrees: degrees, bounds: bounds, budget: maximumPoints)
        if circular {
            for digits in [64, 128, 256, 512, 1024, 2048, 4096, 8192, 12000] {
                try Task.checkCancellation()
                var draft = builder
                let arithmetic = try DecimalArithmetic(digits: digits, requestedDigits: 17)
                let pi = try arithmetic.pi()
                do {
                    try draft.circular(pi: (Rational(pi.lower, arithmetic.scale), Rational(pi.upper, arithmetic.scale)), arithmetic: arithmetic)
                    return draft.finish()
                } catch is DecimalPrecisionAmbiguity { continue }
            }
            throw MathError.nonConvergence("Could not separate a viewport edge or coordinate from a trigonometric landmark")
        }
        var report = builder
        let negative = LimitClassification.negativeInfinity, positive = LimitClassification.positiveInfinity
        let zero = try GraphAxisValue(0), one = try GraphAxisValue(1), minusOne = try GraphAxisValue(-1)
        func angle(_ quarters: Int64) throws -> GraphAxisValue {
            if degrees { return try GraphAxisValue(Rational(quarters * 90)) }
            let arithmetic = try DecimalArithmetic(digits: 64, requestedDigits: 17)
            let pi = try arithmetic.pi()
            return try GraphAxisValue(multiple: Rational(BigInteger(quarters), 2), offset: 0,
                pi: (Rational(pi.lower, arithmetic.scale), Rational(pi.upper, arithmetic.scale)))
        }
        switch name {
        case "ln", "log", "log2", "log10":
            try report.singular(0, left: nil, right: (parameter ?? 10) > 1 ? negative : positive)
            try report.zero(1)
        case "exp":
            // Keep the solver's independent search status for exp.
            report.zerosEnumerated = false
            report.ends(zero, nil)
        case "sqrt", "cbrt", "root", "nthroot":
            let degree = parameter ?? (name == "sqrt" ? 2 : 3)
            let even = try degree.numerator.quotientAndRemainder(dividingBy: 2).remainder.isZero
            if degree < 0 {
                try report.singular(0, left: even ? nil : negative, right: positive, order: degree == -1 ? 1 : nil)
                report.ends(even ? nil : zero, zero)
            } else {
                try report.zero(0)
                if even { try report.endpoint(0, y: zero, kind: .minimum) }
            }
        case "sinh", "asinh", "arcsinh":
            try report.zero(0)
        case "cosh":
            try report.endpoint(0, y: one, kind: .minimum, stationary: true)
        case "sech":
            try report.endpoint(0, y: one, kind: .maximum, stationary: true)
            report.ends(zero,zero)
        case "tanh":
            try report.zero(0); report.ends(minusOne,one)
        case "csch", "coth":
            try report.singular(0, left: negative, right: positive, order: 1)
            if name == "csch" { report.ends(zero, zero) } else { report.ends(minusOne, one) }
        case "atanh", "arctanh":
            try report.singular(-1, left: nil, right: negative)
            try report.singular(1, left: positive, right: nil)
            try report.zero(0)
        case "acoth":
            try report.singular(-1, left: negative, right: nil)
            try report.singular(1, left: nil, right: positive)
            report.ends(zero, zero)
        case "acsch":
            try report.singular(0, left: negative, right: positive)
            report.ends(zero, zero)
        case "acosh", "arccosh", "asech":
            if name == "asech" { try report.singular(0, left: nil, right: positive) }
            try report.endpoint(1, y: zero, kind: .minimum)
            try report.zero(1)
        case "asin", "arcsin", "acsc", "arccsc":
            try report.endpoint(-1, y: angle(-1), kind: .minimum)
            try report.endpoint(1, y: angle(1), kind: .maximum)
            if name == "asin" || name == "arcsin" { try report.zero(0) }
            else { report.ends(zero,zero) }
        case "acos", "arccos", "asec", "arcsec":
            try report.endpoint(-1, y: angle(2), kind: .maximum)
            try report.endpoint(1, y: zero, kind: .minimum)
            try report.zero(1)
            if name == "asec" || name == "arcsec" { try report.ends(angle(1),angle(1)) }
        case "atan", "arctan":
            try report.zero(0); try report.ends(angle(-1),angle(1))
        case "acot", "arccot":
            try report.ends(angle(2),zero)
        default: return nil
        }
        return report.finish()
    }
}
