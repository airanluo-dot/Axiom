import Foundation
import CNativeMath

/// Exact stored coefficients enter the existing FLINT rational-matrix inverse.
/// MPFR rounds only the verified inverse; this returns approximate components,
/// never an exactness claim about the original approximate input expression.
package enum NativeComplexMatrixInverse {
    private static let zero: Rational = 0
    private static let maximumInputBytes = 64 * 1024 * 1024

    private static func components(_ value: MathValue) throws -> (Rational, Rational) {
        switch value {
        case .exact(let number): return (number, zero)
        case .complex(let number):
            return (try Rational(exactBinary64: number.real),
                    try Rational(exactBinary64: number.imaginary))
        default:
            return (try Rational(exactBinary64: value.requireReal()), zero)
        }
    }

    package static func inverted(_ matrix: MathMatrix, tolerance: Double) throws -> MathMatrix {
        try Task.checkCancellation()
        guard matrix.isSquare else { throw MathError.dimensionMismatch("Matrix inversion requires a square matrix") }
        let size = matrix.rowCount
        let (cells, cellOverflow) = size.multipliedReportingOverflow(by: size)
        let (componentCount, countOverflow) = cells.multipliedReportingOverflow(by: 2)
        guard !cellOverflow, !countOverflow, (1...1024).contains(size) else {
            throw MathError.resourceLimit("Matrix dimensions must not exceed 1024")
        }
        var source = "", byteCount = 0, diagonal = true
        source.reserveCapacity(min(maximumInputBytes, componentCount * 2))
        func append(_ number: Rational) throws {
            let text = number.isZero ? "0" : number.description
            let separator = byteCount == 0 ? 0 : 1
            guard text.utf8.count <= maximumInputBytes - byteCount - separator else {
                throw MathError.resourceLimit("Complex matrix inverse input exceeds the 64 MiB encoding budget")
            }
            if separator != 0 { source.append(";") }
            source.append(text)
            byteCount += text.utf8.count + separator
        }
        for row in 0..<size {
            try Task.checkCancellation()
            for column in 0..<size {
                let (real, imaginary) = try components(matrix[row, column])
                if row != column, !real.isZero || !imaginary.isZero { diagonal = false }
                try append(real)
                try append(imaginary)
            }
        }
        var output: UnsafeMutablePointer<Double>?
        var count = 0
        defer { if let output { axiom_native_free(output) } }
        let status = source.utf8CString.withUnsafeBufferPointer {
            axiom_complex_matrix_inverse($0.baseAddress, $0.count - 1, size, tolerance, &output, &count)
        }
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: break
        case AXIOM_NATIVE_DOMAIN:
            throw MathError.domain("A singular matrix has no inverse")
        case AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Invalid input or tolerance for native complex matrix inversion")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Complex matrix inversion exceeds its expanded work, memory, coefficient or projection budget")
        case AXIOM_NATIVE_UNSUPPORTED:
            throw MathError.unsupported("A nonzero complex matrix inverse component is outside finite nonzero binary64 range")
        case AXIOM_NATIVE_NON_CONVERGENCE:
            throw MathError.nonConvergence("The rounded complex inverse does not meet the requested relative residual tolerance")
        default:
            throw MathError.nonConvergence("Native complex matrix inversion could not certify its exact identity or final projection (status \(status.rawValue))")
        }
        guard let output, count == componentCount else {
            throw MathError.nonConvergence("Native complex matrix inversion returned an invalid result shape")
        }
        let numbers = UnsafeBufferPointer(start: output, count: count)
        var rows: [[MathValue]] = []
        rows.reserveCapacity(size)
        for row in 0..<size {
            try Task.checkCancellation()
            var values: [MathValue] = []
            values.reserveCapacity(size)
            for column in 0..<size {
                let offset = 2 * (row * size + column)
                var real = numbers[offset], imaginary = numbers[offset + 1]
                guard real.isFinite, imaginary.isFinite else {
                    throw MathError.nonConvergence("Native complex matrix inverse returned a nonfinite component")
                }
                // A diagonal reciprocal has the established scalar zero
                // orientation: Re(1/z) has Re(z)'s zero sign, and Im(1/z)
                // negates Im(z)'s zero sign. General exact algebraic zeros
                // have no oriented rational sign and remain canonical +0.
                if diagonal, row == column, case .complex(let original) = matrix[row, column] {
                    if real == 0, original.real == 0 { real = original.real }
                    if imaginary == 0, original.imaginary == 0 { imaginary = -original.imaginary }
                }
                values.append(.complex(ComplexNumber(real: real, imaginary: imaginary)))
            }
            rows.append(values)
        }
        return try MathMatrix(rows)
    }
}
