import CNativeMath
import Foundation

/// Binary64 complex elementary operations supplied by the platform C99 math
/// runtime. This does not change the real-domain or MPFR evaluator contracts.
enum NativeComplexHyperbolic {
    static var backendDescription: String { String(cString: axiom_complex_backend()) }

    static func applyIfSupported(_ name: String, to value: ComplexNumber) throws -> ComplexNumber? {
        let operation: AxiomComplexFunction
        switch name {
        case "sinh": operation = AXIOM_COMPLEX_SINH
        case "cosh": operation = AXIOM_COMPLEX_COSH
        case "tanh": operation = AXIOM_COMPLEX_TANH
        case "sech": operation = AXIOM_COMPLEX_SECH
        case "csch": operation = AXIOM_COMPLEX_CSCH
        case "coth": operation = AXIOM_COMPLEX_COTH
        case "asinh", "arcsinh": operation = AXIOM_COMPLEX_ASINH
        case "acosh", "arccosh": operation = AXIOM_COMPLEX_ACOSH
        case "atanh", "arctanh": operation = AXIOM_COMPLEX_ATANH
        case "asech": operation = AXIOM_COMPLEX_ASECH
        case "acsch": operation = AXIOM_COMPLEX_ACSCH
        case "acoth": operation = AXIOM_COMPLEX_ACOTH
        default: return nil
        }
        try Task.checkCancellation()
        guard value.isFinite else { throw MathError.domain("Complex \(name) requires finite binary64 components") }
        if value.real == 0 && value.imaginary == 0 && ["csch", "coth", "asech", "acsch", "acoth"].contains(name) {
            throw MathError.divisionByZero
        }
        var real = 0.0, imaginary = 0.0
        let status = axiom_complex_hyperbolic(operation, value.real, value.imaginary, &real, &imaginary)
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: return ComplexNumber(real: real, imaginary: imaginary)
        case AXIOM_NATIVE_DOMAIN: throw MathError.domain("Complex \(name) is undefined at this pole")
        case AXIOM_NATIVE_RESOURCE_LIMIT:
            throw MathError.unsupported("Complex \(name) exceeds finite binary64 range, or its nonzero reciprocal underflows binary64")
        default: throw MathError.unsupported("The platform complex runtime could not evaluate \(name)")
        }
    }
}
