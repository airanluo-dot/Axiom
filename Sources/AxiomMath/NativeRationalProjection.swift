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
