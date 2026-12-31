import Foundation
import CNativeMath

/// Reports the libraries actually linked into this running engine.
public struct NativeMathBackendInfo: Codable, Sendable, Equatable {
    public let integerLibrary: String
    public let integerVersion: String
    public let elementaryLibrary: String
    public let elementaryVersion: String
    public let elementaryThreadLocalState: Bool
    public let polynomialLibrary: String
    public let polynomialVersion: String
    public let polynomialFactorLibrary: String
    public let polynomialFactorVersion: String

    public static var current: NativeMathBackendInfo {
        NativeMathBackendInfo(integerLibrary: "GMP", integerVersion: String(cString: axiom_bigint_backend_version()),
                              elementaryLibrary: "MPFR", elementaryVersion: String(cString: axiom_decimal_backend_version()),
                              elementaryThreadLocalState: axiom_decimal_backend_thread_safe() != 0,
                              polynomialLibrary: "SymEngine", polynomialVersion: String(cString: axiom_polynomial_backend_version()),
                              polynomialFactorLibrary: "FLINT", polynomialFactorVersion: String(cString: axiom_polynomial_factor_backend_version()))
    }
}

enum NativeDecimalElementary {
    static func evaluate(_ operation: String, input: BigInteger, places: Int) throws -> BigInteger {
        try Task.checkCancellation()
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = input.description.utf8CString.withUnsafeBufferPointer { buffer in
            operation.withCString { operation in
                axiom_decimal_elementary(operation, buffer.baseAddress, buffer.count - 1,
                                         UInt32(places), &output, &length)
            }
        }
        guard status == AXIOM_NATIVE_SUCCESS else {
            switch status {
            case AXIOM_NATIVE_DOMAIN, AXIOM_NATIVE_INVALID_ARGUMENT:
                throw MathError.domain("Invalid input for native high-precision \(operation)")
            case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
                throw MathError.resourceLimit("Native high-precision \(operation) exceeds the precision or size budget")
            case AXIOM_NATIVE_UNSUPPORTED:
                throw MathError.unsupported("Native high-precision \(operation) is unavailable")
            default:
                throw MathError.nonConvergence("Native high-precision \(operation) failed")
            }
        }
        guard let output else { throw MathError.nonConvergence("Native high-precision operation returned no value") }
        defer { axiom_native_free(output) }
        let value = try BigInteger(String(cString: output))
        try Task.checkCancellation()
        return value
    }
}
