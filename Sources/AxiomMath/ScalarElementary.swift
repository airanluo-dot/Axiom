import Foundation
import CNativeMath

/// Ordinary scalar evaluation. The rational argument, not a pre-rounded
/// Double, determines the real domain and the distance from a pole.
enum ScalarElementary {
    private static func enclosed(_ operation: String, _ input: Rational, parameter: Rational? = nil,
                                 degrees: Bool = false) throws -> Double {
        try Task.checkCancellation()
        var output = 0.0, precision: UInt32 = 0
        let status = operation.withCString { operation in
            input.description.utf8CString.withUnsafeBufferPointer { x in
                (parameter?.description ?? "").utf8CString.withUnsafeBufferPointer { y in
                    axiom_scientific_binary64(operation, x.baseAddress, x.count - 1,
                        y.baseAddress, y.count - 1, degrees ? 1 : 0, &output, &precision)
                }
            }
        }
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return output
        case AXIOM_NATIVE_DOMAIN:
            if ["sec", "csc", "cot", "csch", "coth", "pi:sec", "pi:csc", "pi:cot"].contains(operation) { throw MathError.divisionByZero }
            throw MathError.domain("\(operation) is undefined at the supplied argument")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("\(operation) exceeds the scalar input or finite nonzero binary64 range")
        default:
            throw MathError.nonConvergence("Native \(operation) bounds did not establish a binary64 value at \(precision) bits")
        }
    }

    /// Project the complete geometric area factor without rounding sqrt(q)
    /// or pi separately. This is internal; it adds no user expression function.
    static func piTimesSquareRoot(_ square: Rational) throws -> MathValue {
        .real(try enclosed("pi_sqrt", square))
    }

    /// Enclose the complete elliptic perimeter from rational axis invariants.
    /// Neither a semiaxis nor a complementary elliptic parameter is narrowed.
    static func ellipsePerimeter(squaredAxisSum: Rational, squaredAxisProduct: Rational) throws -> MathValue {
        .real(try enclosed("ellipse_perimeter", squaredAxisSum, parameter: squaredAxisProduct))
    }

    /// Two valid logarithms can each underflow before their quotient is formed.
    /// Unary natural, common and binary logs keep the shared MPFR projection.
    static func logarithm(_ value: Rational, base: Rational) throws -> MathValue {
        guard !value.isZero else { throw MathError.domain("Logarithm of zero is undefined") }
        guard base > 0, base != 1 else { throw MathError.domain("Logarithm base must be positive and unequal to 1") }
        let magnitude = value.numerator.isNegative ? -value : value
        let real = try enclosed("log", magnitude, parameter: base)
        if value.numerator.isNegative {
            let divisor = try base.elementaryBinary64("log")
            guard divisor != 0 else { throw MathError.resourceLimit("Complex logarithm exceeds binary64 range") }
            return try checked(.complex(.init(real: real, imaginary: .pi / divisor)))
        }
        return .real(real)
    }

    static func exactUnary(_ name: String, _ x: Rational, degrees: Bool) throws -> MathValue? {
        let operation = name.hasPrefix("arc") ? "a" + name.dropFirst(3) : name
        switch operation {
        case "acsch":
            guard !x.isZero else { throw MathError.divisionByZero }
            return .real(try enclosed("asinh", Rational(x.denominator, x.numerator)))
        case "sin", "cos", "tan", "sec", "csc", "cot", "atan", "acot":
            return .real(try enclosed(operation, x, degrees: degrees))
        case "sinh", "cosh", "tanh", "sech", "csch", "coth", "asinh", "exp", "degrees", "radians":
            return .real(try enclosed(operation, x))
        case "cbrt": return try root(.exact(x), degree: .integer(3))
        default: return nil
        }
    }

    static func circular(_ name: String, piMultiple: Rational, offset: Rational) throws -> MathValue {
        .real(try enclosed("pi:" + name, offset, parameter: piMultiple))
    }

    static func fractionalFactorial(_ argument: Rational) throws -> MathValue {
        .real(try enclosed("gamma", argument + 1))
    }

    static func root(_ value: MathValue, degree: MathValue) throws -> MathValue {
        if case .exact(let x) = value, case .exact(let n) = degree, n.isInteger,
           let integer = n.numerator.int64Value, (-100_000...100_000).contains(integer) {
            guard integer != 0 else { throw MathError.domain("Zeroth root is undefined") }
            guard !x.isZero || integer > 0 else { throw MathError.domain("Zero to a negative root degree is undefined") }
            let order = Int(abs(integer))
            if x.numerator.isNegative && order.isMultiple(of: 2) {
                // Preserve the principal complex root. In particular the
                // square root has an exactly zero real component on this axis.
                let magnitude = try enclosed("root", -x, parameter: n)
                if order == 2 { return .complex(.init(real: 0, imaginary: integer < 0 ? -magnitude : magnitude)) }
                let angle = Double.pi / Double(integer)
                return .complex(.init(real: magnitude * cos(angle), imaginary: magnitude * sin(angle)))
            }
            // GMP proves perfect powers by zero remainders for the numerator and denominator.
            let a = try x.numerator.magnitude.nthRoot(order)
            let b = try x.denominator.nthRoot(order)
            if a.remainder.isZero, b.remainder.isZero {
                let numerator = x.numerator.isNegative ? -a.root : a.root
                let result = try integer < 0 ? Rational(b.root, numerator) : Rational(numerator, b.root)
                // The existing negative odd-root branch returns a real value.
                // Keep its type, but project only the proven rational root.
                if x.numerator.isNegative { return .real(try MathValue.exact(result).requireReal()) }
                return .exact(result)
            }
            return .real(try enclosed("root", x, parameter: n))
        }
        let x = try value.requireReal(), n = try degree.requireReal()
        guard n != 0 else { throw MathError.domain("Zeroth root is undefined") }
        if x < 0 {
            let odd: Bool
            if case .exact(let rational) = degree {
                odd = try rational.isInteger && !rational.numerator.quotientAndRemainder(dividingBy: 2).remainder.isZero
            } else {
                odd = abs(n.truncatingRemainder(dividingBy: 2)) == 1
            }
            if odd { return try checked(.real(-pow(-x, 1 / n))) }
        }
        // Keep the exact reciprocal for the shared principal-branch guard.
        // A noninteger exponent can otherwise project to an integer.
        if case .exact(let degree) = degree {
            return try arithmetic("^", value, .exact(Rational(1).divided(by: degree)))
        }
        return try arithmetic("^", value, .real(1 / n))
    }

    /// Keep the binary64 plotting path inexpensive. Reduce in degrees before
    /// scaling, so an adjacent value is not snapped to an axis by a tolerance.
    static func circular(_ name: String, _ x: Double, degrees: Bool) throws -> Double {
        let sine: Double, cosine: Double
        if degrees {
            let angle = x.truncatingRemainder(dividingBy: 360)
            let quarter = (angle / 90).rounded()
            let radians = x == 0 ? x : (angle - quarter * 90) * (.pi / 180)
            let s = sin(radians), c = cos(radians)
            switch (Int(quarter) % 4 + 4) % 4 {
            case 0: (sine, cosine) = (s, c)
            case 1: (sine, cosine) = (c, -s)
            case 2: (sine, cosine) = (-s, -c)
            default: (sine, cosine) = (-c, s)
            }
        } else {
            // A finite binary64 radian is a rational number. Apart from zero
            // it cannot be an exact multiple of pi/2. Range reduction by the
            // rounded Double.pi can incorrectly turn even large integers into
            // poles. Explicit symbolic turns have their own source-based path.
            sine = sin(x)
            cosine = cos(x)
        }
        switch name {
        case "sin": return sine
        case "cos": return cosine
        case "tan":
            guard cosine != 0 else { throw MathError.domain("Tangent is undefined at an odd multiple of π/2") }
            if sine == 0 { return sine }
            return degrees ? sine / cosine : tan(x)
        case "sec":
            guard cosine != 0 else { throw MathError.divisionByZero }
            return 1 / cosine
        case "csc":
            guard sine != 0 else { throw MathError.divisionByZero }
            return 1 / sine
        default:
            guard sine != 0 else { throw MathError.divisionByZero }
            return cosine / sine
        }
    }
}
