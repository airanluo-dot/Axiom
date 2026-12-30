import Foundation

extension Rational {
    /// The exact rational represented by the supplied finite IEEE binary64
    /// value. This does not certify the mathematical expression which produced
    /// that rounded value; for example, a stored approximation of pi remains
    /// an approximation of pi.
    public init(exactBinary64 value: Double) throws {
        guard value.isFinite else { throw MathError.domain("Only finite binary64 values have an exact rational representation") }
        self = try seriesBinaryRational(value)
    }
}
