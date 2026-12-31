import CNativeMath

/// Narrow access to the existing native MPFR/FLINT libraries for normal tails
/// and inverse probabilities. It does not change the engine's global precision.
public enum NativeNormal {
    /// A scaled CDF/survival value, with multiplication before final rounding.
    /// The multiplier is 1 or 2; inputs must be finite and deviation positive.
    public static func probability(_ x: Double, mean: Double, standardDeviation: Double,
                                   upperTail: Bool = false, multiplier: UInt32 = 1) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0, precision: UInt32 = 0
        let status = axiom_normal_probability_binary64(x, mean, standardDeviation,
            upperTail ? 1 : 0, multiplier, &result, &precision)
        try Task.checkCancellation()
        try check(status, operation: "normal probability", precision: precision)
        return result
    }

    /// Finite interval mass. The endpoint probabilities are subtracted in
    /// directed MPFR precision, with one final rounding to binary64.
    public static func intervalProbability(from lower: Double, through upper: Double,
                                           mean: Double, standardDeviation: Double) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0, precision: UInt32 = 0
        let status = axiom_normal_interval_binary64(lower, upper, mean, standardDeviation, &result, &precision)
        try Task.checkCancellation()
        try check(status, operation: "normal interval probability", precision: precision)
        return result
    }

    /// Quantile and affine location/scale are enclosed together before the
    /// final projection. The caller handles a correctly rounded infinity.
    public static func quantile(_ probability: Double, mean: Double, standardDeviation: Double) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0, precision: UInt32 = 0
        let status = axiom_normal_quantile_binary64(probability, mean, standardDeviation, &result, &precision)
        try Task.checkCancellation()
        try check(status, operation: "normal quantile", precision: precision)
        return result
    }

    private static func check(_ status: AxiomNativeStatus, operation: String, precision: UInt32) throws {
        switch status {
        case AXIOM_NATIVE_SUCCESS: return
        case AXIOM_NATIVE_DOMAIN, AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Invalid inputs or an unbounded endpoint in native \(operation)")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Native \(operation) exceeded its allocation or precision budget at \(precision) bits")
        case AXIOM_NATIVE_INDETERMINATE:
            throw MathError.nonConvergence("Native \(operation) bounds did not certify one binary64 rounding within \(precision) bits")
        default:
            throw MathError.nonConvergence("Native \(operation) failed at \(precision) bits")
        }
    }
}
