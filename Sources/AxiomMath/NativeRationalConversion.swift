import CNativeMath

extension Rational {
    /// Correctly rounded IEEE binary64 conversion, optionally of the real
    /// square root. MPFR outward bounds must round to the same nearest-even
    /// value. This leaves the existing approximate `doubleValue` API intact.
    /// A rounded zero or infinity is returned when required by IEEE arithmetic;
    /// consumers that need a finite nonzero value must apply their range policy.
    /// Inputs are limited to 4096 decimal bytes per integer and 32768 MPFR bits.
    public func roundedBinary64(squareRoot: Bool = false) throws -> Double {
        try Task.checkCancellation()
        var result = 0.0
        let status = numerator.description.utf8CString.withUnsafeBufferPointer { numerator in
            denominator.description.utf8CString.withUnsafeBufferPointer { denominator in
                axiom_rational_binary64(numerator.baseAddress, numerator.count - 1,
                                        denominator.baseAddress, denominator.count - 1,
                                        squareRoot ? 1 : 0, &result)
            }
        }
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return result
        case AXIOM_NATIVE_DOMAIN, AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Invalid exact rational or real square root in native binary64 conversion")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Native rational conversion exceeds its size or precision budget")
        case AXIOM_NATIVE_INDETERMINATE:
            throw MathError.nonConvergence("Native rational bounds cannot determine one binary64 rounding within the precision budget")
        default:
            throw MathError.nonConvergence("Native rational binary64 conversion failed")
        }
    }
}
