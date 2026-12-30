import Foundation
import CNativeMath

enum NativePolynomial {
    static func power(_ coefficients: [Rational], exponent: Int) throws -> [Rational] {
        try Task.checkCancellation()
        guard (0...64).contains(exponent) else { throw MathError.resourceLimit("Native polynomial exponent exceeds 64") }
        let input = coefficients.map(\.description).joined(separator: ";")
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = input.utf8CString.withUnsafeBufferPointer {
            axiom_polynomial_power($0.baseAddress, $0.count - 1, UInt32(exponent), &output, &length)
        }
        guard status == AXIOM_NATIVE_SUCCESS else {
            if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
                throw MathError.resourceLimit("Native polynomial expansion exceeds the degree or coefficient budget")
            }
            throw MathError.nonConvergence("Native polynomial expansion failed (status \(status.rawValue))")
        }
        guard let output else { throw MathError.nonConvergence("Native polynomial expansion returned no coefficients") }
        defer { axiom_native_free(output) }
        let values = try String(cString: output).split(separator: ";", omittingEmptySubsequences: false).map { source -> Rational in
            let parts = source.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 1 || parts.count == 2 else { throw MathError.nonConvergence("Invalid native polynomial coefficient") }
            let numerator = try BigInteger(String(parts[0]))
            return parts.count == 1 ? Rational(numerator) : try Rational(numerator, BigInteger(String(parts[1])))
        }
        try Task.checkCancellation()
        return values
    }
}
