import Foundation

extension GeometryMath {
    /// Perimeter of an explicit ellipse or a real bounded quadratic locus.
    /// Exact rational invariants include the actual IEEE ratios of .real inputs.
    static func ellipsePerimeter(_ object: MathGeometryObject) throws -> MathValue {
        try Task.checkCancellation()
        let total: Rational
        let product: Rational
        if object.kind == .ellipse {
            let a = try SpatialMath.rational(object.parameters[0])
            let b = try SpatialMath.rational(object.parameters[1])
            guard a > 0, b > 0 else { throw MathError.domain("Ellipse semiaxes must be positive") }
            let aa = a * a, bb = b * b
            _ = try checked(.exact(aa)); _ = try checked(.exact(bb))
            total = aa + bb
            product = aa * bb
        } else {
            guard object.kind == .conic, object.parameters.count == 6 else {
                throw MathError.domain("A bounded nondegenerate ellipse is required")
            }
            let q = try object.parameters.map(SpatialMath.rational)
            let a = q[0], b = q[1], c = q[2], d = q[3], e = q[4], f = q[5]
            let delta = 4 * a * c - b * b
            _ = try checked(.exact(delta))
            guard delta > 0 else {
                throw MathError.domain("A finite conic perimeter requires a bounded real nondegenerate ellipse")
            }
            // Four times the homogeneous determinant, accumulated in QQ.
            // H/delta is the constant after translating to the exact center.
            let h = delta * f + b * d * e - a * e * e - c * d * d
            _ = try checked(.exact(h))
            guard !h.isZero, h.numerator.isNegative != a.numerator.isNegative else {
                throw MathError.domain("An empty or point conic locus has no nondegenerate elliptic perimeter")
            }
            let shifted = try h.divided(by: delta)
            _ = try checked(.exact(shifted))
            // The positive normalized quadratic's inverse has eigenvalues
            // a_axis² and b_axis². Its trace and determinant are rational even
            // when neither axis is rational or individually representable.
            total = try (-4 * shifted * (a + c)).divided(by: delta)
            product = try (4 * shifted * shifted).divided(by: delta)
        }
        _ = try checked(.exact(total)); _ = try checked(.exact(product))
        try Task.checkCancellation()
        return try ScalarElementary.ellipsePerimeter(squaredAxisSum: total, squaredAxisProduct: product)
    }
}
