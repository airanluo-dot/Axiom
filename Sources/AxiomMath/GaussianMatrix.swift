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
                if try !Self.isZeroEntry(values[i][j]) {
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
                let (a, b) = try Self.gaussianComponents(self[i, i])
                let next = try work.check(real * a - imaginary * b)
                imaginary = try work.check(real * b + imaginary * a)
                real = next
            }
            return try Self.projectPair(real, imaginary)
        }

        let solution = try gaussianElimination(inverse: false)
        let denominator = solution.totalScale
        let real = try Rational(solution.parts[0], denominator)
        let imaginary = try Rational(solution.parts[1], denominator)
        return try Self.projectPair(real, imaginary)
    }

    func complexInverse(tolerance: Double) throws -> MathMatrix {
        try Task.checkCancellation()
        guard isSquare else { throw MathError.dimensionMismatch("Inverse requires a square matrix") }
        if let direct = try monomialInverse(tolerance: tolerance) { return direct }
        let n = rowCount
        guard 8 * n * n * n <= 5_000_000 else {
            throw MathError.resourceLimit("Dense complex inverse exceeds its scalar work budget")
        }
        let solution: (parts: [BigInteger], scales: [BigInteger], totalScale: BigInteger)
        do {
            solution = try gaussianElimination(inverse: true)
        } catch MathError.resourceLimit {
            // A very long exact ratio can be inexpensive in rational form
            // even though its cleared Gaussian coefficients are out of budget.
            return try NativeComplexMatrixInverse.inverted(self, tolerance: tolerance)
        }
        // The native result satisfies M X = X M = d I for M = D A.
        // Hence A^-1 = (X/d) D. Restore column j with the ROW scale D[j].
        // Rationalize d once. Only the final components enter binary64.
        let u = solution.parts[0], v = solution.parts[1]
        let norm = u * u + v * v
        guard !norm.isZero else { throw MathError.nonConvergence("Zero native inverse denominator") }
        var work = MatrixWorkBudget()
        var rows: [[MathValue]] = []
        for i in 0..<n {
            try Task.checkCancellation()
            var row: [MathValue] = []
            for j in 0..<n {
                let offset = 2 + (i * n + j) * 2
                let a = solution.parts[offset], b = solution.parts[offset + 1]
                let scale = solution.scales[j]
                let x = try work.check(Rational((a * u + b * v) * scale, norm))
                let y = try work.check(Rational((b * u - a * v) * scale, norm))
                let z = try Self.projectPair(x, y)
                guard try Self.projectionCertified(x, rounded: z.real, tolerance: tolerance),
                      try Self.projectionCertified(y, rounded: z.imaginary, tolerance: tolerance) else {
                    // The sufficient entrywise bound was inconclusive. Test
                    // both actual residuals before reporting non-convergence.
                    return try NativeComplexMatrixInverse.inverted(self, tolerance: tolerance)
                }
                row.append(.complex(z))
            }
            rows.append(row)
        }
        return try MathMatrix(rows)
    }

    private static func absolute(_ q: Rational) -> Rational { q.numerator.isNegative ? -q : q }

    /// For B the rounded inverse, |B - A⁻¹| ≤ t |B| entry by entry
    /// in the real block representation implies both product residuals
    /// have infinity norm ≤ t ‖A‖∞ ‖B‖∞. Normal nearest-even projection
    /// is within half a spacing. At zero the projection rejects underflow.
    private static func projectionCertified(_ value: Rational, rounded: Double, tolerance: Double) throws -> Bool {
        if rounded == 0 { return value.isZero }
        if rounded.isNormal && tolerance >= Double.ulpOfOne / 2 { return true }
        let binary = try Rational(exactBinary64: rounded)
        return try absolute(value - binary) <= Rational(exactBinary64: tolerance) * absolute(binary)
    }

    private static func isZeroEntry(_ value: MathValue) throws -> Bool {
        switch value {
        case .exact(let q): return q.isZero
        case .complex(let z): return z.real == 0 && z.imaginary == 0
        default: return try value.requireReal() == 0
        }
    }

    /// A permutation of a diagonal matrix only needs reciprocal values
    /// in transposed positions. Keep the entire 1...1024 public range.
    private func monomialInverse(tolerance: Double) throws -> MathMatrix? {
        var positions: [Int] = []
        var seen = Set<Int>()
        for row in values {
            try Task.checkCancellation()
            var selected: Int?
            for j in row.indices where try !Self.isZeroEntry(row[j]) {
                guard selected == nil else { return nil }
                selected = j
            }
            guard let j = selected, seen.insert(j).inserted else {
                throw MathError.domain("Singular complex matrix")
            }
            positions.append(j)
        }
        let zero = MathValue.complex(ComplexNumber(real: 0, imaginary: 0))
        var rows = Array(repeating: Array(repeating: zero, count: rowCount), count: rowCount)
        var work = MatrixWorkBudget()
        for (i, j) in positions.enumerated() {
            try Task.checkCancellation()
            let entry = self[i, j]
            let (a, b) = try Self.gaussianComponents(entry)
            let norm = try work.check(a * a + b * b)
            let z = try Self.projectPair(a.divided(by: norm), (-b).divided(by: norm))
            if tolerance < Double.ulpOfOne / 2 || z.real.isSubnormal || z.imaginary.isSubnormal {
                // The permuted products reduce to independent scalar blocks.
                // Keep the exact residual, including nonzero subnormals.
                let x = try Rational(exactBinary64: z.real), y = try Rational(exactBinary64: z.imaginary)
                let residual = Self.absolute(a * x - b * y - 1) + Self.absolute(a * y + b * x)
                let scale = (Self.absolute(a) + Self.absolute(b)) * (Self.absolute(x) + Self.absolute(y))
                let limit = try Rational(exactBinary64: tolerance) * max(1, scale)
                guard residual <= limit else {
                    throw MathError.nonConvergence("The rounded complex reciprocal exceeds the requested relative residual tolerance")
                }
            }
            if case .complex(let original) = entry {
                rows[j][i] = .complex(ComplexNumber(real: a.isZero ? original.real : z.real,
                                                   imaginary: b.isZero ? -original.imaginary : z.imaginary))
            } else {
                rows[j][i] = .complex(z)
            }
        }
        return try MathMatrix(rows)
    }

    private func gaussianElimination(inverse: Bool) throws -> (parts: [BigInteger], scales: [BigInteger], totalScale: BigInteger) {
        guard rowCount <= 128 else { throw MathError.resourceLimit("Dense complex matrix exceeds order 128") }
        // Multiplying each row by its positive denominator makes the
        // entries Gaussian integers. Keep scale factors per row.
        var scales: [BigInteger] = []
        var scale = BigInteger.one
        var text = ""
        for row in values {
            try Task.checkCancellation()
            let parts = try row.map(Self.gaussianComponents)
            var common = BigInteger.one
            for (x, y) in parts {
                for component in [x, y] where !component.isInteger {
                    let divisor = BigInteger.gcd(common, component.denominator)
                    common = try common.quotientAndRemainder(dividingBy: divisor).quotient * component.denominator
                    guard common.decimalDigitCount <= 2467 else {
                        throw MathError.resourceLimit("Complex matrix row denominator exceeds the native budget")
                    }
                }
            }
            scales.append(common)
            if !inverse {
                scale = scale * common
                guard scale.decimalDigitCount <= 100_000 else {
                    throw MathError.resourceLimit("Complex matrix scale exceeds 100000 digits")
                }
            }
            for (x, y) in parts {
                for component in [x, y] {
                    let cleared = component * Rational(common)
                    guard cleared.isInteger else {
                        throw MathError.nonConvergence("Complex matrix denominator clearing was not exact")
                    }
                    guard cleared.numerator.decimalDigitCount <= 2467 else {
                        throw MathError.resourceLimit("Complex matrix component exceeds the native budget")
                    }
                    if !text.isEmpty { text.append(";") }
                    text.append(cleared.numerator.description)
                    guard text.utf8.count <= 4_194_304 else {
                        throw MathError.resourceLimit("Complex matrix input exceeds 4 MiB")
                    }
                }
            }
        }
        try Task.checkCancellation()
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = text.utf8CString.withUnsafeBufferPointer {
            if inverse {
                return axiom_gaussian_integer_inverse(rowCount, $0.baseAddress, $0.count - 1, &output, &length)
            }
            return axiom_gaussian_integer_determinant(rowCount, $0.baseAddress, $0.count - 1, &output, &length)
        }
        defer { axiom_native_free(output) }
        try Task.checkCancellation()
        if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
            throw MathError.resourceLimit("Native complex matrix exceeds the coefficient or work budget")
        }
        if inverse && status == AXIOM_NATIVE_DOMAIN { throw MathError.domain("Singular complex matrix") }
        let capacity = inverse ? 16_777_216 : 200_002
        guard status == AXIOM_NATIVE_SUCCESS, let output, (3...capacity).contains(length) else {
            throw MathError.nonConvergence("Native Gaussian elimination failed (status \(status.rawValue))")
        }
        let value = String(cString: output)
        let parts = value.split(separator: ";", omittingEmptySubsequences: false)
        let expected = inverse ? 2 + 2 * rowCount * rowCount : 2
        guard value.utf8.count == length, parts.count == expected else {
            throw MathError.nonConvergence("Invalid native Gaussian matrix representation")
        }
        let entries = try parts.enumerated().map { index, text -> BigInteger in
            if index & 63 == 0 { try Task.checkCancellation() }
            let number = try BigInteger(String(text))
            guard number.description == text else {
                throw MathError.nonConvergence("Invalid Gaussian-integer output component")
            }
            return number
        }
        return (entries, scales, scale)
    }

    static func gaussianComponents(_ value: MathValue) throws -> (Rational, Rational) {
        switch value {
        case .exact(let q): return (q, 0)
        case .complex(let z): return (try Rational(exactBinary64: z.real), try Rational(exactBinary64: z.imaginary))
        default: return (try Rational(exactBinary64: value.requireReal()), 0)
        }
    }

    private static func projectPair(_ real: Rational, _ imaginary: Rational) throws -> ComplexNumber {
        ComplexNumber(real: try MatrixAccumulation.project(real), imaginary: try MatrixAccumulation.project(imaginary))
    }
}
