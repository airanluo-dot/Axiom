import Foundation
import CNativeMath

/// Exact coefficient access to the same native QQ[x] factorization used by
/// MathEngine.factor. Coefficients run from constant to highest degree.
/// The native bridge verifies the factor product before returning success.
public struct RationalPolynomialFactorization: Sendable {
    public struct Factor: Sendable {
        public let coefficients: [Rational]
        public let multiplicity: Int

        /// An exact count, not a root approximation. This narrow shared
        /// helper for geometry and equation solving supports squarefree integer factors of degree≤4
        /// returned by the established factorization backend.
        public func realRootCount() throws -> Int {
            try Task.checkCancellation()
            guard (2...5).contains(coefficients.count), coefficients.allSatisfy(\.isInteger) else {
                throw MathError.unsupported("Exact native root counts require an integer factor of degree at most four")
            }
            let input = coefficients.map(\.description).joined(separator: ";")
            var roots: Int32 = -1
            let status = input.utf8CString.withUnsafeBufferPointer {
                axiom_polynomial_real_root_count($0.baseAddress, $0.count - 1, &roots)
            }
            if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
                throw MathError.resourceLimit("Exact native root count exceeds the coefficient budget")
            }
            guard status == AXIOM_NATIVE_SUCCESS, (0..<coefficients.count).contains(Int(roots)) else {
                throw MathError.nonConvergence("Exact native root count failed (status \(status.rawValue))")
            }
            try Task.checkCancellation()
            return Int(roots)
        }
    }

    public let content: Rational
    public let factors: [Factor]

    /// Retains the existing native degree, coefficient and allocation limits.
    /// No expression parsing, coordinate projection or root approximation is
    /// performed by this coefficient-only adapter.
    public static func factor(_ coefficients: [Rational]) throws -> Self {
        let result = try NativePolynomial.factor(coefficients)
        return Self(content: result.content, factors: result.factors.map {
            Factor(coefficients: $0.coefficients, multiplicity: $0.multiplicity)
        })
    }
}
