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



    private struct ComplexRowReduction {
        let original: [[(Rational, Rational)]]
        let rows: [[(Rational, Rational)]]
        let pivots: [Int]
        var rank: Int { pivots.count }
    }

    func complexReducedRowEchelon(tolerance: Double) throws -> MathMatrix {
        try projectComplexReduction(exactComplexReduction(), tolerance: tolerance)
    }

    /// These operations use the same exact certified row space. Only requested
    /// computed basis coordinates are projected; rank and original columns
    /// never need an approximate copy of unrelated free RREF coordinates.
    func complexVectorSpace(_ operation: MatrixOperation, tolerance: Double) throws -> MathValue {
        try Task.checkCancellation()
        if operation == .leftnullspace {
            return try transposed().complexVectorSpace(.nullspace, tolerance: tolerance)
        }
        let reduced = try exactComplexReduction()
        switch operation {
        case .rank:
            return .integer(Int64(reduced.rank))
        case .columnspace:
            return .list(try reduced.pivots.map { column in
                try Task.checkCancellation()
                return .matrix(try MathMatrix(values.map { [$0[column]] }))
            })
        case .rowspace:
            let projected = try projectComplexReduction(reduced, tolerance: tolerance)
            return .list(try projected.values.prefix(reduced.rank).map { row in
                try Task.checkCancellation()
                return .matrix(try MathMatrix([row]))
            })
        case .nullspace:
            return .list(try projectComplexKernel(reduced, tolerance: tolerance))
        default:
            throw MathError.unsupported("This operation is not a complex vector-space extraction")
        }
    }

    /// Rank and row equivalence are exact over the original rational or stored
    /// binary64 components. Projection is deferred to the requested result.
    private func exactComplexReduction() throws -> ComplexRowReduction {
        try Task.checkCancellation()
        let m = rowCount, n = columnCount
        guard 8 * m * n * min(m, n) <= 5_000_000 else {
            throw MathError.resourceLimit("Complex RREF exceeds its scalar work budget")
        }
        var work = MatrixWorkBudget()
        var original: [[(Rational, Rational)]] = []
        var text = "", byteCount = 0
        for row in values {
            try Task.checkCancellation()
            let parts = try row.map(Self.gaussianComponents)
            var common = BigInteger.one
            for (x, y) in parts {
                for component in [x, y] {
                    _ = try work.check(component)
                    if component.isInteger { continue }
                    let divisor = BigInteger.gcd(common, component.denominator)
                    common = try common.quotientAndRemainder(dividingBy: divisor).quotient * component.denominator
                    guard common.decimalDigitCount <= 100_000 else {
                        throw MathError.resourceLimit("Complex RREF row denominator exceeds 100000 digits")
                    }
                }
            }
            original.append(parts)
            for (x, y) in parts {
                for component in [x, y] {
                    let cleared = try work.check(component * Rational(common))
                    guard cleared.isInteger else {
                        throw MathError.nonConvergence("Complex RREF denominator clearing was not exact")
                    }
                    let token = cleared.numerator.description
                    byteCount += token.utf8.count + (text.isEmpty ? 0 : 1)
                    guard byteCount <= 4_194_304 else {
                        throw MathError.resourceLimit("Complex RREF input exceeds 4 MiB")
                    }
                    if !text.isEmpty { text.append(";") }
                    text.append(token)
                }
            }
        }

        try Task.checkCancellation()
        var output: UnsafeMutablePointer<CChar>?
        var length = 0
        let status = text.utf8CString.withUnsafeBufferPointer {
            axiom_gaussian_integer_rref(m, n, $0.baseAddress, $0.count - 1, &output, &length)
        }
        defer { axiom_native_free(output) }
        try Task.checkCancellation()
        if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE {
            throw MathError.resourceLimit("Native complex RREF exceeds its coefficient, memory or work budget")
        }
        guard status == AXIOM_NATIVE_SUCCESS, let output, (5...16_777_216).contains(length) else {
            throw MathError.nonConvergence("Native complex RREF failed (status \(status.rawValue))")
        }
        let representation = String(cString: output)
        let tokens = representation.split(separator: ";", omittingEmptySubsequences: false)
        guard representation.utf8.count == length, tokens.count == 3 + 2 * m * n,
              let rank = Int(tokens[0]), String(rank) == tokens[0], (0...min(m, n)).contains(rank) else {
            throw MathError.nonConvergence("Invalid native complex RREF representation")
        }
        let components = try tokens.dropFirst().enumerated().map { index, token -> BigInteger in
            if index & 63 == 0 { try Task.checkCancellation() }
            let value = try BigInteger(String(token))
            guard value.description == token else {
                throw MathError.nonConvergence("Invalid native complex RREF component")
            }
            return value
        }
        let u = components[0], v = components[1]
        let norm = u * u + v * v
        guard !norm.isZero else { throw MathError.nonConvergence("Zero native complex RREF denominator") }
        var exact: [[(Rational, Rational)]] = []
        for i in 0..<m {
            try Task.checkCancellation()
            var exactRow: [(Rational, Rational)] = []
            for j in 0..<n {
                let index = 2 + 2 * (i * n + j)
                let a = components[index], b = components[index + 1]
                let x = try work.check(Rational(a * u + b * v, norm))
                let y = try work.check(Rational(b * u - a * v, norm))
                exactRow.append((x, y))
            }
            exact.append(exactRow)
        }
        var pivots: [Int] = []
        for i in 0..<m {
            let first = exact[i].firstIndex { !$0.0.isZero || !$0.1.isZero }
            if i >= rank {
                guard first == nil else { throw MathError.nonConvergence("Nonzero trailing native RREF row") }
                continue
            }
            guard let first, first > (pivots.last ?? -1),
                  exact[i][first].0 == 1, exact[i][first].1.isZero else {
                throw MathError.nonConvergence("Invalid native RREF pivot")
            }
            for other in 0..<m where other != i {
                guard exact[other][first].0.isZero, exact[other][first].1.isZero else {
                    throw MathError.nonConvergence("Noncanonical native RREF pivot column")
                }
            }
            pivots.append(first)
        }
        return ComplexRowReduction(original: original, rows: exact, pivots: pivots)
    }


    private func projectComplexReduction(_ reduced: ComplexRowReduction, tolerance: Double) throws -> MathMatrix {
        var rows: [[MathValue]] = []
        var certified = true
        for exactRow in reduced.rows {
            try Task.checkCancellation()
            var row: [MathValue] = []
            for (x, y) in exactRow {
                let z = try Self.projectPair(x, y)
                row.append(.complex(z))
                if try !Self.projectionCertified(x, rounded: z.real, tolerance: tolerance)
                    || !Self.projectionCertified(y, rounded: z.imaginary, tolerance: tolerance) {
                    certified = false
                }
            }
            rows.append(row)
        }
        let result = try MathMatrix(rows)
        if !certified {
            try verifyComplexRREFReconstruction(original: reduced.original, reduced: result,
                                                pivots: reduced.pivots, tolerance: tolerance)
        }
        return result
    }

    private func projectComplexKernel(_ reduced: ComplexRowReduction, tolerance: Double) throws -> [MathValue] {
        let pivotSet = Set(reduced.pivots)
        let freeColumns = (0..<columnCount).filter { !pivotSet.contains($0) }
        var result: [MathValue] = []
        var work = MatrixWorkBudget()
        var originalNorm: Rational?
        for free in freeColumns {
            try Task.checkCancellation()
            var exact = Array(repeating: (Rational(0), Rational(0)), count: columnCount)
            exact[free] = (1, 0)
            for (row, pivot) in reduced.pivots.enumerated() {
                let (x, y) = reduced.rows[row][free]
                exact[pivot] = (-x, -y)
            }
            var rows: [[MathValue]] = []
            var certified = true
            for (x, y) in exact {
                _ = try work.check(x)
                _ = try work.check(y)
                let z = try Self.projectPair(x, y)
                rows.append([.complex(z)])
                if try !Self.projectionCertified(x, rounded: z.real, tolerance: tolerance)
                    || !Self.projectionCertified(y, rounded: z.imaginary, tolerance: tolerance) {
                    certified = false
                }
            }
            if !certified {
                let rounded = try rows.map { try Self.gaussianComponents($0[0]) }
                if originalNorm == nil {
                    var norm: Rational = 0
                    for row in reduced.original {
                        var sum: Rational = 0
                        for (a, b) in row {
                            sum = try work.check(sum + Self.absolute(a) + Self.absolute(b))
                        }
                        norm = max(norm, sum)
                    }
                    originalNorm = norm
                }
                guard let norm = originalNorm else {
                    throw MathError.nonConvergence("Missing original kernel norm")
                }
                try verifyComplexKernelVector(original: reduced.original, rounded: rounded,
                                              originalNorm: norm, tolerance: tolerance, work: &work)
            }
            result.append(.matrix(try MathMatrix(rows)))
        }
        return result
    }

    /// The exact kernel construction has A*v=0. Test the actual rounded v
    /// only when the sufficient componentwise bound is inconclusive.
    private func verifyComplexKernelVector(
        original: [[(Rational, Rational)]], rounded: [(Rational, Rational)],
        originalNorm: Rational, tolerance: Double, work: inout MatrixWorkBudget
    ) throws {
        var vectorNorm: Rational = 0
        for (x, y) in rounded {
            vectorNorm = max(vectorNorm, try work.check(Self.absolute(x) + Self.absolute(y)))
        }
        let scale = try work.check(originalNorm * vectorNorm)
        let limit = try work.check(Rational(exactBinary64: tolerance) * max(1, scale))
        for row in original {
            try Task.checkCancellation()
            var real: Rational = 0, imaginary: Rational = 0
            for ((a, b), (x, y)) in zip(row, rounded) {
                let realProduct = try work.check(a * x - b * y)
                let imaginaryProduct = try work.check(a * y + b * x)
                real = try work.check(real + realProduct)
                imaginary = try work.check(imaginary + imaginaryProduct)
            }
            let residual = try work.check(Self.absolute(real) + Self.absolute(imaginary))
            guard residual <= limit else {
                throw MathError.nonConvergence("The rounded complex kernel vector exceeds the requested relative residual tolerance")
            }
        }
    }

    private func verifyComplexRREFReconstruction(
        original: [[(Rational, Rational)]], reduced: MathMatrix,
        pivots: [Int], tolerance: Double
    ) throws {
        var work = MatrixWorkBudget()
        let rounded = try reduced.values.prefix(pivots.count).map { row in
            try row.map(Self.gaussianComponents)
        }
        var coefficientNorm: Rational = 0, reducedNorm: Rational = 0
        for row in original {
            var sum: Rational = 0
            for pivot in pivots {
                let (x, y) = row[pivot]
                sum = try work.check(sum + Self.absolute(x) + Self.absolute(y))
            }
            coefficientNorm = max(coefficientNorm, sum)
        }
        for row in rounded {
            var sum: Rational = 0
            for (x, y) in row { sum = try work.check(sum + Self.absolute(x) + Self.absolute(y)) }
            reducedNorm = max(reducedNorm, sum)
        }
        let scale = try work.check(coefficientNorm * reducedNorm)
        let limit = try work.check(Rational(exactBinary64: tolerance) * max(1, scale))
        for i in original.indices {
            try Task.checkCancellation()
            var rowResidual: Rational = 0
            for j in 0..<columnCount {
                var real: Rational = 0, imaginary: Rational = 0
                for (k, pivot) in pivots.enumerated() {
                    let (a, b) = original[i][pivot], (x, y) = rounded[k][j]
                    let realProduct = try work.check(a * x - b * y)
                    let imaginaryProduct = try work.check(a * y + b * x)
                    real = try work.check(real + realProduct)
                    imaginary = try work.check(imaginary + imaginaryProduct)
                }
                let (a, b) = original[i][j]
                rowResidual = try work.check(rowResidual + Self.absolute(real - a) + Self.absolute(imaginary - b))
            }
            guard rowResidual <= limit else {
                throw MathError.nonConvergence("The rounded complex RREF exceeds the requested relative reconstruction tolerance")
            }
        }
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
