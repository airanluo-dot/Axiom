import CNativeMath
import Foundation

/// The shared binary64 complex path. Real and MPFR dispatch remain separate.
enum NativeComplexElementary {
    static var backendDescription: String { String(cString: axiom_complex_backend()) }

    static func applyIfSupported(_ name: String, to value: ComplexNumber,
                                 angleMode: AngleMode) throws -> ComplexNumber? {
        let operation: AxiomComplexElementaryFunction
        switch name {
        case "sin": operation = AXIOM_COMPLEX_ELEMENTARY_SIN
        case "cos": operation = AXIOM_COMPLEX_ELEMENTARY_COS
        case "tan": operation = AXIOM_COMPLEX_ELEMENTARY_TAN
        case "sec": operation = AXIOM_COMPLEX_ELEMENTARY_SEC
        case "csc": operation = AXIOM_COMPLEX_ELEMENTARY_CSC
        case "cot": operation = AXIOM_COMPLEX_ELEMENTARY_COT
        case "asin", "arcsin": operation = AXIOM_COMPLEX_ELEMENTARY_ASIN
        case "acos", "arccos": operation = AXIOM_COMPLEX_ELEMENTARY_ACOS
        case "atan", "arctan": operation = AXIOM_COMPLEX_ELEMENTARY_ATAN
        case "asec", "arcsec": operation = AXIOM_COMPLEX_ELEMENTARY_ASEC
        case "acsc", "arccsc": operation = AXIOM_COMPLEX_ELEMENTARY_ACSC
        case "acot", "arccot": operation = AXIOM_COMPLEX_ELEMENTARY_ACOT
        case "exp": operation = AXIOM_COMPLEX_ELEMENTARY_EXP
        case "ln": operation = AXIOM_COMPLEX_ELEMENTARY_LOG
        case "sqrt": operation = AXIOM_COMPLEX_ELEMENTARY_SQRT
        case "log10": operation = AXIOM_COMPLEX_ELEMENTARY_LOG10
        case "log2": operation = AXIOM_COMPLEX_ELEMENTARY_LOG2
        default: return nil
        }
        let circular = [AXIOM_COMPLEX_ELEMENTARY_SIN, AXIOM_COMPLEX_ELEMENTARY_COS,
                        AXIOM_COMPLEX_ELEMENTARY_TAN, AXIOM_COMPLEX_ELEMENTARY_SEC,
                        AXIOM_COMPLEX_ELEMENTARY_CSC, AXIOM_COMPLEX_ELEMENTARY_COT].contains(operation)
        let inverse = [AXIOM_COMPLEX_ELEMENTARY_ASIN, AXIOM_COMPLEX_ELEMENTARY_ACOS,
                       AXIOM_COMPLEX_ELEMENTARY_ATAN, AXIOM_COMPLEX_ELEMENTARY_ASEC,
                       AXIOM_COMPLEX_ELEMENTARY_ACSC, AXIOM_COMPLEX_ELEMENTARY_ACOT].contains(operation)
        var input = value
        if circular && angleMode == .degrees {
            // Scale components directly. A complex multiplication by a real
            // scalar would combine signed zeros unnecessarily on branch cuts.
            let factor = Double.pi / 180
            input = ComplexNumber(real: value.real * factor, imaginary: value.imaginary * factor)
            if input.real == 0 && input.imaginary == 0 && (value.real != 0 || value.imaginary != 0)
                && ![AXIOM_COMPLEX_ELEMENTARY_COS, AXIOM_COMPLEX_ELEMENTARY_SEC].contains(operation) {
                throw MathError.unsupported("The nonzero complex angle is below binary64 radian range")
            }
        }
        let result = try apply(operation, to: input, name: name)
        if inverse && angleMode == .degrees {
            let factor = 180 / Double.pi
            return ComplexNumber(real: result.real * factor, imaginary: result.imaginary * factor)
        }
        return result
    }

    static func apply(_ operation: AxiomComplexElementaryFunction, to value: ComplexNumber,
                      name: String) throws -> ComplexNumber {
        try Task.checkCancellation()
        guard value.isFinite else { throw MathError.domain("Complex \(name) requires finite binary64 components") }
        if value.real == 0 && value.imaginary == 0,
           [AXIOM_COMPLEX_ELEMENTARY_CSC, AXIOM_COMPLEX_ELEMENTARY_COT,
            AXIOM_COMPLEX_ELEMENTARY_ASEC, AXIOM_COMPLEX_ELEMENTARY_ACSC].contains(operation) {
            throw MathError.divisionByZero
        }
        let (status, result) = call(operation, value)
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return result
        case AXIOM_NATIVE_DOMAIN: throw MathError.domain("Complex \(name) is undefined at this pole")
        case AXIOM_NATIVE_RESOURCE_LIMIT:
            throw MathError.unsupported("Complex \(name) exceeds finite binary64 range or its nonzero result underflows binary64")
        default: throw MathError.unsupported("The platform complex runtime could not evaluate \(name)")
        }
    }

    /// Existing nonthrowing ComplexNumber primitives keep their value-level
    /// signature. Like Foundation's nonthrowing scalar primitives, an invalid
    /// or unrepresentable result is nonfinite; evaluators use apply to obtain
    /// structured errors and cancellation, never this unchecked entry point.
    static func unchecked(_ operation: AxiomComplexElementaryFunction,
                          to value: ComplexNumber) -> ComplexNumber {
        let (status, result) = call(operation, value)
        return status == AXIOM_NATIVE_SUCCESS ? result : ComplexNumber(real: .nan, imaginary: .nan)
    }

    private static func call(_ operation: AxiomComplexElementaryFunction,
                             _ value: ComplexNumber) -> (AxiomNativeStatus, ComplexNumber) {
        var real = 0.0, imaginary = 0.0
        let status = axiom_complex_elementary(operation, value.real, value.imaginary, &real, &imaginary)
        return (status, ComplexNumber(real: real, imaginary: imaginary))
    }
}
