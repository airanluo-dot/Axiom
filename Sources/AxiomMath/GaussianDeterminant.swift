import CNativeMath
import Foundation

extension MathMatrix {
    /// Mixed matrices keep exact real cells. The real and imaginary components
    /// of an approximate input mean their stored binary64 values, not the
    /// decimal rendering of those values.
    func complexDeterminant() throws -> ComplexNumber {
        try Task.checkCancellation()
        guard isSquare else { throw MathError.dimensionMismatch("Determinant requires a square matrix") }
        if rowCount == 1, case .complex(let number) = self[0, 0] { return number }

        // Do not turn the dense backend budget into a dimension limit on
        // triangular matrices. Only diagonal entries determine this product.
        var upper = true, lower = true
        scan: for i in values.indices {
            try Task.checkCancellation()
            for j in values[i].indices where i != j {
                let empty: Bool
                switch values[i][j] {
                case .exact(let q): empty = q.isZero
                case .complex(let z): empty = z.real == 0 && z.imaginary == 0
                default: empty = try values[i][j].requireReal() == 0
                }
                if !empty {
                    if i > j { upper = false } else { lower = false }
                    if !upper && !lower { break scan }
                }
            }
        }
        if upper || lower {
            var real: Rational = 1, imaginary: Rational = 0
            var work = MatrixWorkBudget()
            for i in values.indices {
                try Task.checkCancellation()
                let (a, b) = try Self.components(self[i, i])
                let next = try work.check(real * a - imaginary * b)
                imaginary = try work.check(real * b + imaginary * a)
                real = next
            }
            return try Self.projectDeterminant(real, imaginary)
        }

        guard rowCount <= 128 else { throw MathError.resourceLimit("Dense complex determinant exceeds order 128") }
        // Multiply each row by its own positive common denominator. D*A has
        // Gaussian-integer entries and det(A) = det(D*A) / product(D_ii).
        var scale = BigInteger.one
        var text = ""
        for row in values {
            try Task.checkCancellation()
            let parts = try row.map(Self.components)
            var common = BigInteger.one
            for (x, y) in parts {
                for component in [x, y] where !component.isInteger {
                    let divisor = BigInteger.gcd(common, component.denominator)
                    common = try common.quotientAndRemainder(dividingBy: divisor).quotient * component.denominator
                    guard common.decimalDigitCount <= 2467 else {
                        throw MathError.resourceLimit("Complex determinant row denominator exceeds the native budget")
                    }
                }
            }
            scale = scale * common
            guard scale.decimalDigitCount <= 100_000 else {
                throw MathError.resourceLimit("Complex determinant scale exceeds 100000 digits")
            }
            for (x, y) in parts {
                for component in [x, y] {
                    let cleared = component * Rational(common)
                    guard cleared.isInteger else {
                        throw MathError.nonConvergence("Complex determinant denominator clearing was not exact")
                    }
                    guard cleared.numerator.decimalDigitCount <= 2467 else {
                        throw MathError.resourceLimit("Complex determinant component exceeds the native budget")
                    }
                    if !text.isEmpty { text.append(";") }
                    text.append(cleared.numerator.description)
                    guard text.utf8.count <= 4_194_304 else {
                        throw MathError.resourceLimit("Complex determinant input exceeds 4 MiB")
                    }
                }
            }
        }
        try Task.checkCancellation()
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = text.utf8CString.withUnsafeBufferPointer {
            axiom_gaussian_integer_determinant(rowCount, $0.baseAddress, $0.count - 1, &output, &length)
        }
        defer { axiom_native_free(output) }
        try Task.checkCancellation()
        if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
            throw MathError.resourceLimit("Native complex determinant exceeds the coefficient or work budget")
        }
        guard status == AXIOM_NATIVE_SUCCESS, let output, (3...200_002).contains(length) else {
            throw MathError.nonConvergence("Native complex determinant failed (status \(status.rawValue))")
        }
        let value = String(cString: output)
        let parts = value.split(separator: ";", omittingEmptySubsequences: false)
        guard value.utf8.count == length, parts.count == 2 else {
            throw MathError.nonConvergence("Invalid native complex determinant representation")
        }
        let real = try Rational(BigInteger(String(parts[0])), scale)
        let imaginary = try Rational(BigInteger(String(parts[1])), scale)
        return try Self.projectDeterminant(real, imaginary)
    }

    private static func components(_ value: MathValue) throws -> (Rational, Rational) {
        switch value {
        case .exact(let q): return (q, 0)
        case .complex(let z): return (try Rational(exactBinary64: z.real), try Rational(exactBinary64: z.imaginary))
        default: return (try Rational(exactBinary64: value.requireReal()), 0)
        }
    }

    private static func projectDeterminant(_ real: Rational, _ imaginary: Rational) throws -> ComplexNumber {
        ComplexNumber(real: try MatrixAccumulation.project(real), imaginary: try MatrixAccumulation.project(imaginary))
    }
}
