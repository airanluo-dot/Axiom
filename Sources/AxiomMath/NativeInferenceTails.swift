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

public extension NativeInferenceTails {
    /// Exact-law inverse for Student t and chi-square with one or two
    /// degrees of freedom. Student location and scale precede projection.
    static func closedQuantile(_ family: Family, probability: Double, degrees: Double,
                               location: Double = 0, scale: Double = 1) throws -> Double {
        try Task.checkCancellation()
        var value = 0.0, precision: UInt32 = 0
        let status = axiom_inference_special_quantile(family.rawValue, probability, degrees, location, scale,
                                                       &value, &precision)
        try Task.checkCancellation()
        try checkQuantile(status, bits: precision)
        return value
    }

    /// Compare the exact midpoint of two IEEE values to the mathematical
    /// quantile. Equal arguments compare a single representable point.
    static func quantileOrder(_ family: Family, probability: Double, degrees: Double,
                              location: Double = 0, scale: Double = 1,
                              first: Double, second: Double) throws -> Int {
        try Task.checkCancellation()
        var order: Int32 = 0, precision: UInt32 = 0
        let status = axiom_inference_quantile_order(family.rawValue, probability, degrees, location, scale,
                                                     first, second, &order, &precision)
        try Task.checkCancellation()
        try checkQuantile(status, bits: precision)
        return Int(order)
    }

    private static func checkQuantile(_ status: AxiomNativeStatus, bits: UInt32) throws {
        switch status {
        case AXIOM_NATIVE_SUCCESS: return
        case AXIOM_NATIVE_DOMAIN, AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Invalid distribution quantile arguments or unbounded endpoint")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Native distribution inversion exceeded its working budget")
        case AXIOM_NATIVE_UNSUPPORTED:
            throw MathError.unsupported("No closed quantile formula at the supplied degrees of freedom")
        default:
            throw MathError.nonConvergence("Quantile comparison remained unresolved at \(bits) bits")
        }
    }
}

public extension NativeInferenceTails {
    /// Complete finite Student-t interval, including its affine map, rounded
    /// only after the native probability bounds agree. No density approximation.
    static func studentIntervalProbability(from lower: Double, through upper: Double,
                                           degrees: Double, location: Double = 0,
                                           scale: Double = 1) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0, bits: UInt32 = 0
        let status = axiom_student_interval_binary64(lower, upper, degrees, location, scale,
                                                     &result, &bits)
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return result
        case AXIOM_NATIVE_INVALID_ARGUMENT, AXIOM_NATIVE_DOMAIN:
            throw MathError.domain("Invalid finite Student t interval or distribution parameters")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("The native Student t interval exceeds its working budget")
        default:
            throw MathError.nonConvergence("Student t interval bounds could not determine one binary64 probability at \(bits) bits")
        }
    }
}
