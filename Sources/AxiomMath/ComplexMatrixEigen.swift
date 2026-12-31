import Foundation
import CNativeMath

/// The existing FLINT complex algebraic field supplies exact characteristic
/// roots and right nullspaces. Projection and requested residuals are separate
/// from exact algebraic multiplicity; no floating threshold decides rank.
enum NativeComplexMatrixEigen {
    private struct RoundedRoot: Hashable {
        let real: UInt64
        let imaginary: UInt64
        init(_ value: ComplexNumber) {
            real = value.real == 0 ? 0 : value.real.bitPattern
            imaginary = value.imaginary == 0 ? 0 : value.imaginary.bitPattern
        }
    }

    static func evaluate(_ operation: MatrixOperation, matrix: MathMatrix, tolerance: Double) throws -> MathValue {
        try Task.checkCancellation()
        guard operation == .eigenvalues || operation == .eigenvectors else {
            throw MathError.unsupported("This exact algebraic matrix operation requires eigenvalues or eigenvectors")
        }
        guard matrix.isSquare else {
            throw MathError.dimensionMismatch("Eigendecomposition requires a square matrix")
        }
        guard tolerance.isFinite, tolerance > 0, tolerance < 1 else {
            throw MathError.domain("Matrix tolerance must be finite and strictly between zero and one")
        }
        if try isDiagonal(matrix) {
            return try diagonal(operation, matrix: matrix, tolerance: tolerance)
        }
        guard matrix.rowCount <= 4 else {
            throw MathError.resourceLimit("The exact complex algebraic eigenspectrum is bounded to non-diagonal order four")
        }
        let n = matrix.rowCount
        let wantVectors = operation == .eigenvectors
        let maximumBytes = 4 * 1024 * 1024
        var input = "", byteCount = 0
        for row in matrix.values {
            try Task.checkCancellation()
            for value in row {
                let (real, imaginary) = try MathMatrix.gaussianComponents(value)
                for part in [real, imaginary] {
                    let text = part.isZero ? "0" : part.description
                    let separator = byteCount == 0 ? 0 : 1
                    guard text.utf8.count <= maximumBytes - byteCount - separator else {
                        throw MathError.resourceLimit("Complex eigenspectrum encoding exceeds four MiB")
                    }
                    if separator != 0 { input.append(";") }
                    input.append(text)
                    byteCount += separator + text.utf8.count
                }
            }
        }
        var output: UnsafeMutablePointer<Double>?
        var count = 0, geometricDimension: Int32 = -1
        var precision: UInt32 = 0, stage: Int32 = 0
        defer { if let output { axiom_native_free(output) } }
        let status = input.utf8CString.withUnsafeBufferPointer {
            axiom_complex_matrix_eigen($0.baseAddress, $0.count - 1, n, wantVectors ? 1 : 0,
                                       tolerance, &output, &count, &geometricDimension, &precision, &stage)
        }
        try Task.checkCancellation()
        switch status {
        case AXIOM_NATIVE_SUCCESS: break
        case AXIOM_NATIVE_INVALID_ARGUMENT, AXIOM_NATIVE_DOMAIN:
            throw MathError.domain("Invalid source or tolerance for complex algebraic eigendecomposition")
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Complex eigendecomposition exceeds its exact algebraic degree, coefficient, encoding or work budget")
        case AXIOM_NATIVE_UNSUPPORTED:
            throw MathError.unsupported("A nonzero complex eigenvalue or required eigenvector component is outside finite nonzero binary64 range")
        case AXIOM_NATIVE_NON_CONVERGENCE where stage == 4:
            throw MathError.nonConvergence("Two distinct exact eigenvalues collide in the required binary64 output")
        case AXIOM_NATIVE_NON_CONVERGENCE where stage == 5:
            throw MathError.nonConvergence("The projected complex eigenspectrum exceeds the requested tolerance")
        default:
            throw MathError.nonConvergence("FLINT could not certify the complete exact complex spectrum or its final projection (stage \(stage), status \(status.rawValue))")
        }
        let expectedCount = 2*n + (wantVectors ? 2*n*n : 0)
        guard let output, count == expectedCount, stage == 0,
              precision <= 32768,
              wantVectors ? (1...n).contains(Int(geometricDimension)) : geometricDimension == -1 else {
            throw MathError.nonConvergence("Native complex eigendecomposition returned an invalid result contract")
        }
        let numbers = UnsafeBufferPointer(start: output, count: count)
        guard numbers.allSatisfy(\.isFinite) else {
            throw MathError.nonConvergence("Native complex eigendecomposition returned a nonfinite component")
        }
        func value(at offset: Int) -> MathValue {
            .complex(ComplexNumber(real: numbers[offset], imaginary: numbers[offset + 1]))
        }
        if !wantVectors {
            return .list((0..<n).map { value(at: 2*$0) })
        }
        // Columns are paired with the independently requested eigenvalue order.
        // A defective root has repeated valid directions, never an invented
        // complete eigenbasis; native geometric_dimension certifies that rank.
        return .list(try (0..<n).map { column in
            try Task.checkCancellation()
            return .matrix(try MathMatrix((0..<n).map { row in [value(at: 2*n + 2*(row*n + column))] }))
        })
    }

    private static func isDiagonal(_ matrix: MathMatrix) throws -> Bool {
        for row in 0..<matrix.rowCount {
            try Task.checkCancellation()
            for column in 0..<matrix.columnCount where row != column {
                let value = matrix[row, column]
                switch value {
                case .exact(let q): if !q.isZero { return false }
                case .complex(let z): if z.real != 0 || z.imaginary != 0 { return false }
                default: if try value.requireReal() != 0 { return false }
                }
            }
        }
        return true
    }

    private static func absolute(_ value: Rational) -> Rational { value < 0 ? -value : value }

    private static func diagonal(_ operation: MatrixOperation, matrix: MathMatrix, tolerance: Double) throws -> MathValue {
        var roots: [MathValue] = []
        var projected: [RoundedRoot: (Rational, Rational)] = [:]
        let limit = try Rational(exactBinary64: tolerance)
        var work = MatrixWorkBudget()
        for index in 0..<matrix.rowCount {
            try Task.checkCancellation()
            let original = matrix[index, index]
            let (a, b) = try MathMatrix.gaussianComponents(original)
            var real = try MatrixAccumulation.project(a), imaginary = try MatrixAccumulation.project(b)
            let x = try Rational(exactBinary64: real), y = try Rational(exactBinary64: imaginary)
            let error = try work.check(absolute(a - x) + absolute(b - y))
            let bound = try work.check(limit * max(1, absolute(x) + absolute(y)))
            guard error <= bound else {
                throw MathError.nonConvergence("The projected complex eigenvalue exceeds the requested tolerance")
            }
            if case .complex(let number) = original {
                if a.isZero { real = number.real }
                if b.isZero { imaginary = number.imaginary }
            } else if case .real(let number) = original, a.isZero {
                real = number
            }
            let result = ComplexNumber(real: real, imaginary: imaginary)
            let key = RoundedRoot(result)
            if let previous = projected[key], previous.0 != a || previous.1 != b {
                throw MathError.nonConvergence("Two distinct exact eigenvalues collide in the required binary64 output")
            }
            projected[key] = (a, b)
            roots.append(.complex(result))
        }
        if operation == .eigenvalues { return .list(roots) }
        let zero = MathValue.complex(ComplexNumber(real: 0, imaginary: 0))
        let one = MathValue.complex(ComplexNumber(real: 1, imaginary: 0))
        return .list(try (0..<matrix.rowCount).map { column in
            try Task.checkCancellation()
            return .matrix(try MathMatrix((0..<matrix.rowCount).map { row in [row == column ? one : zero] }))
        })
    }
}
