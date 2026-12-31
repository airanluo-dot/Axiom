import CNativeMath

/// Native probability projections for Student t and chi-square inference.
/// Each call is bounded. No process-wide precision or exponent changes.
public enum NativeInferenceTails {
    public enum Family: Int32, Sendable { case studentT = 1, chiSquare = 2 }
    public enum Side: Int32, Sendable { case left = 0, right = 1, twoSided = 2 }

    public static func probability(_ family: Family, score: Double, degrees: Double, side: Side) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0, bits: UInt32 = 0
        let status = axiom_inference_probability_binary64(family.rawValue, score, degrees, side.rawValue, &result, &bits)
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return result
        case AXIOM_NATIVE_INVALID_ARGUMENT, AXIOM_NATIVE_DOMAIN:
            throw MathError.domain("Invalid input for the selected inference tail")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("The native inference tail exceeds its degree or memory budget")
        default:
            throw MathError.nonConvergence("Native inference bounds could not determine one binary64 probability at \(bits) bits")
        }
    }
}
