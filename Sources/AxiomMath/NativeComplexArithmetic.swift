import Foundation

/// Ordinary products keep their bounded binary64 path. Intermediate range
/// loss or significant cancellation reuses the existing GMP rational engine
/// and certified MPFR conversion of the actual input bit patterns.
enum NativeComplexArithmetic {
    private static func validate(_ a: ComplexNumber, _ b: ComplexNumber) throws {
        try Task.checkCancellation()
        guard a.isFinite, b.isFinite else { throw MathError.domain("Complex arithmetic requires finite binary64 components") }
    }

    private static func unsafeProduct(_ a: Double, _ b: Double, _ product: Double) -> Bool {
        !product.isFinite || product.isSubnormal || (product == 0 && a != 0 && b != 0)
    }

    private static func cancellation(_ first: Double, _ second: Double, _ result: Double) -> Bool {
        first != 0 && second != 0 && abs(result) <= 0.5 * max(abs(first), abs(second))
    }

    private static func finiteResult(_ result: ComplexNumber, mathematicalZero: Bool) throws -> ComplexNumber {
        guard result.isFinite, result.real != 0 || result.imaginary != 0 || mathematicalZero else {
            throw MathError.unsupported("Nonzero complex arithmetic result exceeds finite binary64 range")
        }
        return result
    }

    static func scale(_ value: ComplexNumber, by scalar: Double, divide: Bool = false) throws -> ComplexNumber {
        try validate(value, .init(real: scalar))
        if divide && scalar == 0 { throw MathError.divisionByZero }
        let result = divide
            ? ComplexNumber(real: value.real / scalar, imaginary: value.imaginary / scalar)
            : ComplexNumber(real: value.real * scalar, imaginary: value.imaginary * scalar)
        return try finiteResult(result, mathematicalZero:
            (value.real == 0 && value.imaginary == 0) || (!divide && scalar == 0))
    }

    static func scalarDivided(_ scalar: Double, by value: ComplexNumber) throws -> ComplexNumber {
        try validate(.init(real: scalar), value)
        let result: ComplexNumber
        if value.imaginary == 0 {
            guard value.real != 0 else { throw MathError.divisionByZero }
            result = ComplexNumber(real: scalar / value.real, imaginary: -value.imaginary * scalar)
        } else if value.real == 0 {
            result = ComplexNumber(real: value.real * scalar, imaginary: -scalar / value.imaginary)
        } else { return try divide(.init(real: scalar), value) }
        return try finiteResult(result, mathematicalZero: scalar == 0)
    }

    static func multiply(_ a: ComplexNumber, _ b: ComplexNumber) throws -> ComplexNumber {
        try validate(a, b)
        let ac = a.real * b.real, bd = a.imaginary * b.imaginary
        let ad = a.real * b.imaginary, bc = a.imaginary * b.real
        let result = ComplexNumber(real: ac - bd, imaginary: ad + bc)
        if !result.isFinite || result.real.isSubnormal || result.imaginary.isSubnormal
            || unsafeProduct(a.real, b.real, ac) || unsafeProduct(a.imaginary, b.imaginary, bd)
            || unsafeProduct(a.real, b.imaginary, ad) || unsafeProduct(a.imaginary, b.real, bc)
            || cancellation(ac, bd, result.real) || cancellation(ad, bc, result.imaginary) {
            return try exact(a, b, divide: false, zeroSigns: result)
        }
        return result
    }

    static func divide(_ a: ComplexNumber, _ b: ComplexNumber) throws -> ComplexNumber {
        try validate(a, b)
        guard b.real != 0 || b.imaginary != 0 else { throw MathError.divisionByZero }
        // Retain the already verified scaled ordinary quotient. The exact
        // fallback below handles the intermediate loss that scaling alone
        // cannot resolve, including cancellation after normalizing a numerator.
        let scale = max(abs(b.real), abs(b.imaginary))
        let br = b.real / scale, bi = b.imaginary / scale
        let denominator = br * br + bi * bi
        func normalized(_ value: Double) -> Double {
            let scaled = value / scale
            return scaled.isFinite ? scaled / denominator : (value / denominator) / scale
        }
        let ar = normalized(a.real), ai = normalized(a.imaginary)
        let result = ComplexNumber(real: ar * br + ai * bi, imaginary: ai * br - ar * bi)
        let ac = a.real * b.real, bd = a.imaginary * b.imaginary
        let bc = a.imaginary * b.real, ad = a.real * b.imaginary
        let realNumerator = ac + bd, imaginaryNumerator = bc - ad
        let cc = b.real * b.real, dd = b.imaginary * b.imaginary, rawDenominator = cc + dd
        if !result.isFinite || result.real.isSubnormal || result.imaginary.isSubnormal
            || !realNumerator.isFinite || !imaginaryNumerator.isFinite || !rawDenominator.isFinite
            || rawDenominator == 0 || rawDenominator.isSubnormal
            || unsafeProduct(a.real, b.real, ac) || unsafeProduct(a.imaginary, b.imaginary, bd)
            || unsafeProduct(a.imaginary, b.real, bc) || unsafeProduct(a.real, b.imaginary, ad)
            || unsafeProduct(b.real, b.real, cc) || unsafeProduct(b.imaginary, b.imaginary, dd)
            || cancellation(ac, bd, realNumerator) || cancellation(bc, ad, imaginaryNumerator)
            || (result.real == 0 && realNumerator != 0) || (result.imaginary == 0 && imaginaryNumerator != 0) {
            return try exact(a, b, divide: true, zeroSigns: result)
        }
        return result
    }

    private static func exact(_ a: ComplexNumber, _ b: ComplexNumber,
                              divide: Bool, zeroSigns: ComplexNumber) throws -> ComplexNumber {
        // Four binary64 values have bounded exact rational representations.
        // The converter already uses the IEEE sign/significand/exponent bits;
        // no decimal spelling is reinterpreted and no precision is guessed.
        let ar = try SpatialMath.rational(.real(a.real)), ai = try SpatialMath.rational(.real(a.imaginary))
        let br = try SpatialMath.rational(.real(b.real)), bi = try SpatialMath.rational(.real(b.imaginary))
        let real: Rational, imaginary: Rational
        if divide {
            let denominator = br * br + bi * bi
            real = try (ar * br + ai * bi).divided(by: denominator)
            imaginary = try (ai * br - ar * bi).divided(by: denominator)
        } else {
            real = ar * br - ai * bi
            imaginary = ar * bi + ai * br
        }
        func rounded(_ value: Rational, zeroSign: Double) throws -> Double {
            // An exact algebraic zero has no rational sign. Preserve an
            // existing IEEE zero sign when the ordinary path established it;
            // exact cancellation after an infinity/NaN intermediate is +0.
            if value.isZero { return zeroSign == 0 ? zeroSign : 0 }
            return try value.roundedBinary64()
        }
        let result = try ComplexNumber(real: rounded(real, zeroSign: zeroSigns.real),
                                       imaginary: rounded(imaginary, zeroSign: zeroSigns.imaginary))
        try Task.checkCancellation()
        return try finiteResult(result, mathematicalZero: real.isZero && imaginary.isZero)
    }
}
