import CNativeMath

extension Rational {
    /// Correctly rounded projection of the entire rational (or square root).
    /// This ordinary-evaluator entry retains the existing 100000-digit exact
    /// magnitude budget. The separate bounded roundedBinary64 API is unchanged.
    /// IEEE zero/infinity are returned; consumers apply their own range policy.
    public func binary64(squareRoot: Bool = false) throws -> Double {
        try elementaryBinary64(squareRoot ? "sqrt" : "identity")
    }

    func elementaryBinary64(_ operation: String, degrees: Bool = false, maximumPrecision: UInt32 = 1_048_576) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0, precision: UInt32 = 0
        let status = operation.withCString { operation in
            numerator.description.utf8CString.withUnsafeBufferPointer { numerator in
                denominator.description.utf8CString.withUnsafeBufferPointer { denominator in
                    axiom_rational_project_binary64(operation,
                        numerator.baseAddress, numerator.count - 1,
                        denominator.baseAddress, denominator.count - 1, degrees ? 1 : 0, maximumPrecision, &result, &precision)
                }
            }
        }
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return result
        case AXIOM_NATIVE_DOMAIN, AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Invalid rational argument for native \(operation) projection")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Native rational projection exceeds the 100000-digit input or allocation budget")
        case AXIOM_NATIVE_INDETERMINATE:
            throw MathError.nonConvergence("Native rational \(operation) bounds did not certify binary64 rounding within \(precision) bits")
        default:
            throw MathError.nonConvergence("Native rational \(operation) projection failed (status \(status.rawValue))")
        }
    }
}

/// The geometry adapter supplies four points in the document's binary64
/// coordinates. Compare the unrounded difference against its original bound.
package enum PlanarLength {
    package static func difference(_ a: (Double, Double), _ b: (Double, Double),
                                   _ c: (Double, Double), _ d: (Double, Double),
                                   tolerance: Double) throws -> (value: Double, withinTolerance: Bool) {
        try Task.checkCancellation()
        var result = 0.0, accepted: Int32 = 0, precision: UInt32 = 0
        let coordinates = [a.0, a.1, b.0, b.1, c.0, c.1, d.0, d.1]
        let status = coordinates.withUnsafeBufferPointer { buffer in
            axiom_segment_length_difference(buffer.baseAddress, buffer.count, tolerance,
                                            &result, &accepted, &precision)
        }
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return (result, accepted != 0)
        case AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Segment residuals require finite points and nonnegative finite tolerance")
        case AXIOM_NATIVE_RESOURCE_LIMIT:
            throw MathError.resourceLimit("A nonzero length residual is outside finite nonzero binary64 range")
        case AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Unable to allocate geometry measurement storage")
        default:
            throw MathError.nonConvergence("Length residual bounds did not certify rounding within \(precision) bits")
        }
    }
}
