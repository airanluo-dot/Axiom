import Foundation

extension GeometryMath {
    /// Area of the bounded real locus of Ax²+Bxy+Cy²+Dx+Ey+F=0.
    /// Work in QQ, including the exact IEEE values of approximate coefficients.
    /// Neither an expanded constant nor an intermediate semiaxis is projected.
    static func conicArea(_ conic: MathGeometryObject) throws -> MathValue {
        guard conic.kind == .conic, conic.parameters.count == 6 else {
            throw MathError.domain("A general quadratic conic is required")
        }
        try Task.checkCancellation()
        let q = try conic.parameters.map(SpatialMath.rational)
        let a = q[0], b = q[1], c = q[2], d = q[3], e = q[4], f = q[5]
        let determinant = 4 * a * c - b * b
        _ = try checked(.exact(determinant))
        guard determinant > 0 else {
            throw MathError.domain("A finite conic area requires a bounded real nondegenerate ellipse")
        }

        // The definite quadratic part has one exact center. Completing the
        // square separates empty and point loci from an actual ellipse,
        // regardless of a positive or negative common equation scale.
        let x = try (b * e - 2 * c * d).divided(by: determinant)
        let y = try (b * d - 2 * a * e).divided(by: determinant)
        _ = try checked(.exact(x)); _ = try checked(.exact(y))
        let shifted = try f + (d * x + e * y).divided(by: 2)
        _ = try checked(.exact(shifted))
        guard !shifted.isZero, shifted.numerator.isNegative != a.numerator.isNegative else {
            throw MathError.domain("An empty or point conic locus is not a nondegenerate real ellipse")
        }

        // area = 2π |shifted|/sqrt(4AC-B²). Form the positive rational
        // under one radical exactly, then enclose π*sqrt(q) as a whole.
        // For example sqrt(q) can round to zero while the final area does not.
        try Task.checkCancellation()
        let square = try (4 * shifted * shifted).divided(by: determinant)
        _ = try checked(.exact(square))
        return try ScalarElementary.piTimesSquareRoot(square)
    }
}
