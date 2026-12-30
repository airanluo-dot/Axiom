import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

public struct ComplexScalar: Codable, Equatable, Sendable {
    public let real: Double
    public let imaginary: Double
    public init(real: Double, imaginary: Double = 0) { self.real = real; self.imaginary = imaginary }
    public var magnitude: Double { hypot(real, imaginary) }
    public static func + (a: Self, b: Self) -> Self { Self(real: a.real + b.real, imaginary: a.imaginary + b.imaginary) }
    public static func - (a: Self, b: Self) -> Self { Self(real: a.real - b.real, imaginary: a.imaginary - b.imaginary) }
    public static func * (a: Self, b: Self) -> Self { Self(real: a.real * b.real - a.imaginary * b.imaginary, imaginary: a.real * b.imaginary + a.imaginary * b.real) }
    public static func * (a: Self, b: Double) -> Self { Self(real: a.real * b, imaginary: a.imaginary * b) }
}

#if canImport(Accelerate)
extension Matrix {
    /// Inputs are globally normalized by the caller; R remains in those units.
    /// DGEQRF does not establish rank, so Axiom's relative diagonal threshold
    /// is checked before DTRTRS is allowed to report a full-rank solution.
    static func acceleratedQR(_ normalized: [[Double]], response: [Double], tolerance: Double) throws -> (solution: [Double], upper: [[Double]], method: String) {
        let rows = normalized.count, columns = normalized[0].count
        guard rows <= Int(Int32.max), columns <= Int(Int32.max) else { throw NumericsError.invalidArgument("Matrix exceeds LAPACK index limits.") }
        var m = __CLPK_integer(rows), n = __CLPK_integer(columns), lda = __CLPK_integer(rows), ldb = __CLPK_integer(rows)
        var nrhs: __CLPK_integer = 1, info: __CLPK_integer = 0, queryLength: __CLPK_integer = -1
        let columnMajor = (0..<columns).flatMap { column in normalized.map { $0[column] } }
        var a = columnMajor, b = response, tau = Array(repeating: 0.0, count: columns), query = [0.0]
        try Task.checkCancellation()
        dgeqrf_(&m, &n, &a, &lda, &tau, &query, &queryLength, &info)
        var workLength = try nativeWorkspaceLength(query[0], info: info, operation: "DGEQRF")
        var work = Array(repeating: 0.0, count: Int(workLength))
        a = columnMajor
        dgeqrf_(&m, &n, &a, &lda, &tau, &work, &workLength, &info)
        guard info == 0 else { throw NumericsError.notConverged("LAPACK QR factorization failed (info=\(info)).") }
        try Task.checkCancellation()
        guard a.allSatisfy(\.isFinite), tau.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        for i in 0..<columns where abs(a[i * rows + i]) <= tolerance { throw NumericsError.singularMatrix }

        var side: Int8 = 76, transpose: Int8 = 84
        dormqr_(&side, &transpose, &m, &nrhs, &n, &a, &lda, &tau, &b, &ldb, &query, &queryLength, &info)
        workLength = try nativeWorkspaceLength(query[0], info: info, operation: "DORMQR")
        work = Array(repeating: 0.0, count: Int(workLength))
        b = response
        dormqr_(&side, &transpose, &m, &nrhs, &n, &a, &lda, &tau, &b, &ldb, &work, &workLength, &info)
        guard info == 0 else { throw NumericsError.notConverged("LAPACK QR response projection failed (info=\(info)).") }
        try Task.checkCancellation()
        var upperTriangle: Int8 = 85, noTranspose: Int8 = 78, nonunitDiagonal: Int8 = 78
        dtrtrs_(&upperTriangle, &noTranspose, &nonunitDiagonal, &n, &nrhs, &a, &lda, &b, &ldb, &info)
        if info > 0 { throw NumericsError.singularMatrix }
        guard info == 0 else { throw NumericsError.notConverged("LAPACK triangular solve failed (info=\(info)).") }
        try Task.checkCancellation()
        let solution = Array(b.prefix(columns))
        guard solution.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        let upper = (0..<columns).map { i in (0..<columns).map { j in j < i ? 0 : a[j * rows + i] } }
        return (solution, upper, "Apple Accelerate LAPACK DGEQRF/DORMQR/DTRTRS; scaled input")
    }

    static func acceleratedSymmetricEigen(_ normalized: [[Double]]) throws -> (values: [Double], vectors: [[Double]]) {
        let count = normalized.count
        guard count <= Int(Int32.max) else { throw NumericsError.invalidArgument("Matrix exceeds LAPACK index limits.") }
        var n = __CLPK_integer(count), lda = __CLPK_integer(count), info: __CLPK_integer = 0
        var job: Int8 = 86, upperTriangle: Int8 = 85, queryLength: __CLPK_integer = -1
        let columnMajor = (0..<count).flatMap { column in normalized.map { $0[column] } }
        var a = columnMajor, values = Array(repeating: 0.0, count: count), query = [0.0]
        try Task.checkCancellation()
        dsyev_(&job, &upperTriangle, &n, &a, &lda, &values, &query, &queryLength, &info)
        var workLength = try nativeWorkspaceLength(query[0], info: info, operation: "DSYEV")
        var work = Array(repeating: 0.0, count: Int(workLength))
        a = columnMajor
        dsyev_(&job, &upperTriangle, &n, &a, &lda, &values, &work, &workLength, &info)
        guard info == 0 else { throw NumericsError.notConverged("LAPACK symmetric eigenvalue iteration failed (info=\(info)); partial eigenpairs are not returned.") }
        try Task.checkCancellation()
        guard a.allSatisfy(\.isFinite), values.allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
        return (values, (0..<count).map { row in (0..<count).map { a[$0 * count + row] } })
    }
}

private func nativeWorkspaceLength(_ value: Double, info: __CLPK_integer, operation: String) throws -> __CLPK_integer {
    guard info == 0, value.isFinite, value >= 1, value < Double(Int32.max) else {
        throw NumericsError.notConverged("LAPACK \(operation) workspace query failed (info=\(info)).")
    }
    return __CLPK_integer(ceil(value))
}
#endif
public struct GeneralEigenDecomposition: Codable, Sendable {
    public let eigenvalues: [ComplexScalar]
    /// Row-major matrix; each column is a right eigenvector for the corresponding eigenvalue.
    public let eigenvectors: [[ComplexScalar]]
    public let maximumResidual: Double
    public let method: String
    public let notes: [String]
}
public struct SingularValueDecomposition: Codable, Sendable {
    /// Thin U and Vᵀ: A = U * diag(singularValues) * vTranspose.
    public let u: Matrix
    public let singularValues: [Double]
    public let vTranspose: Matrix
    public let maximumResidual: Double
    public let method: String
}

public extension Matrix {
    /// General real-matrix eigenpairs, including complex conjugates, using native Accelerate LAPACK on macOS.
    /// Portable builds retain an analytic 1×1/2×2 path and the symmetric Jacobi path.
    func eigendecomposition(tolerance: Double = 1e-12) throws -> GeneralEigenDecomposition {
        try validateTolerance(tolerance)
        guard isSquare else { throw NumericsError.dimensionMismatch("Eigendecomposition requires a square matrix.") }
        #if canImport(Accelerate)
        guard rowCount <= Int(Int32.max) else { throw NumericsError.invalidArgument("Matrix exceeds LAPACK index limits.") }
        var n = __CLPK_integer(rowCount), lda = __CLPK_integer(rowCount), ldvr = __CLPK_integer(rowCount), ldvl: __CLPK_integer = 1
        var jobvl: Int8 = 78, jobvr: Int8 = 86, info: __CLPK_integer = 0
        let columnMajor = (0..<columnCount).flatMap { column in (0..<rowCount).map { values[$0][column] } }
        var a = columnMajor, real = Array(repeating: 0.0, count: rowCount), imaginary = real
        var left = [0.0], right = Array(repeating: 0.0, count: rowCount * rowCount), query = [0.0], queryLength: __CLPK_integer = -1
        dgeev_(&jobvl, &jobvr, &n, &a, &lda, &real, &imaginary, &left, &ldvl, &right, &ldvr, &query, &queryLength, &info)
        guard info == 0, query[0].isFinite, query[0] > 0, query[0] < Double(Int32.max) else { throw NumericsError.notConverged("LAPACK eigenvalue workspace query failed (info=\(info)).") }
        var workLength = __CLPK_integer(ceil(query[0])), work = Array(repeating: 0.0, count: Int(ceil(query[0])))
        a = columnMajor
        dgeev_(&jobvl, &jobvr, &n, &a, &lda, &real, &imaginary, &left, &ldvl, &right, &ldvr, &work, &workLength, &info)
        guard info == 0 else { throw NumericsError.notConverged("LAPACK eigenvalue iteration failed (info=\(info)); partial eigenpairs are not returned as a complete solution.") }
        let eigenvalues = zip(real, imaginary).map { ComplexScalar(real: $0.0, imaginary: $0.1) }
        let eigenvectors: [[ComplexScalar]] = (0..<rowCount).map { row in
            (0..<rowCount).map { column in
                if imaginary[column] > 0 { return ComplexScalar(real: right[column * rowCount + row], imaginary: right[(column + 1) * rowCount + row]) }
                if imaginary[column] < 0 { return ComplexScalar(real: right[(column - 1) * rowCount + row], imaginary: -right[column * rowCount + row]) }
                return ComplexScalar(real: right[column * rowCount + row])
            }
        }
        return try checkedEigenpairs(eigenvalues, eigenvectors, method: "Apple Accelerate LAPACK DGEEV")
        #else
        if rowCount == 1 { return try checkedEigenpairs([ComplexScalar(real: values[0][0])], [[ComplexScalar(real: 1)]], method: "Analytic scalar eigendecomposition") }
        if rowCount == 2 {
            let scale = values.joined().map(abs).max() ?? 0
            if scale == 0 { return try checkedEigenpairs([ComplexScalar(real: 0),ComplexScalar(real: 0)], [[ComplexScalar(real: 1),ComplexScalar(real: 0)],[ComplexScalar(real: 0),ComplexScalar(real: 1)]], method: "Analytic 2×2 eigendecomposition") }
            let a = values[0][0] / scale, b = values[0][1] / scale, c = values[1][0] / scale, d = values[1][1] / scale
            let center = (a + d) / 2, discriminant = pow((a - d) / 2, 2) + b * c
            let delta = discriminant >= 0 ? ComplexScalar(real: sqrt(discriminant)) : ComplexScalar(real: 0, imaginary: sqrt(-discriminant))
            let roots = [ComplexScalar(real: center) + delta, ComplexScalar(real: center) - delta]
            var columns: [[ComplexScalar]] = []
            for (index, root) in roots.enumerated() {
                var v: [ComplexScalar]
                if abs(b) >= abs(c), b != 0 { v = [ComplexScalar(real: b), root - ComplexScalar(real: a)] }
                else if c != 0 { v = [root - ComplexScalar(real: d), ComplexScalar(real: c)] }
                else if a == d { v = index == 0 ? [ComplexScalar(real: 1),ComplexScalar(real: 0)] : [ComplexScalar(real: 0),ComplexScalar(real: 1)] }
                else { v = abs(root.real - a) < abs(root.real - d) ? [ComplexScalar(real: 1),ComplexScalar(real: 0)] : [ComplexScalar(real: 0),ComplexScalar(real: 1)] }
                let norm = hypot(v[0].magnitude, v[1].magnitude)
                v = v.map { $0 * (1 / norm) }; columns.append(v)
            }
            return try checkedEigenpairs(roots.map { $0 * scale }, (0..<2).map { row in columns.map { $0[row] } }, method: "Analytic real/complex 2×2 eigendecomposition")
        }
        let symmetric = try eigendecompositionSymmetric(tolerance: tolerance)
        return try checkedEigenpairs(symmetric.eigenvalues.map { ComplexScalar(real: $0) }, symmetric.eigenvectors.values.map { $0.map { ComplexScalar(real: $0) } }, method: "Portable symmetric Jacobi rotations")
        #endif
    }

    /// Native thin singular value decomposition. Requires the Apple Accelerate framework.
    func singularValueDecomposition() throws -> SingularValueDecomposition {
        #if canImport(Accelerate)
        guard rowCount <= Int(Int32.max), columnCount <= Int(Int32.max) else { throw NumericsError.invalidArgument("Matrix exceeds LAPACK index limits.") }
        let rankDimension = min(rowCount, columnCount)
        var m = __CLPK_integer(rowCount), n = __CLPK_integer(columnCount), lda = __CLPK_integer(rowCount), ldu = __CLPK_integer(rowCount), ldvt = __CLPK_integer(rankDimension)
        var jobu: Int8 = 83, jobvt: Int8 = 83, info: __CLPK_integer = 0
        let columnMajor = (0..<columnCount).flatMap { column in (0..<rowCount).map { values[$0][column] } }
        var a = columnMajor, singular = Array(repeating: 0.0, count: rankDimension)
        var u = Array(repeating: 0.0, count: rowCount * rankDimension), vt = Array(repeating: 0.0, count: rankDimension * columnCount)
        var query = [0.0], queryLength: __CLPK_integer = -1
        dgesvd_(&jobu, &jobvt, &m, &n, &a, &lda, &singular, &u, &ldu, &vt, &ldvt, &query, &queryLength, &info)
        guard info == 0, query[0].isFinite, query[0] > 0, query[0] < Double(Int32.max) else { throw NumericsError.notConverged("LAPACK SVD workspace query failed (info=\(info)).") }
        var workLength = __CLPK_integer(ceil(query[0])), work = Array(repeating: 0.0, count: Int(ceil(query[0])))
        a = columnMajor
        dgesvd_(&jobu, &jobvt, &m, &n, &a, &lda, &singular, &u, &ldu, &vt, &ldvt, &work, &workLength, &info)
        guard info == 0 else { throw NumericsError.notConverged("LAPACK SVD iteration failed (info=\(info)).") }
        let left = try Matrix((0..<rowCount).map { row in (0..<rankDimension).map { u[$0 * rowCount + row] } })
        let right = try Matrix((0..<rankDimension).map { row in (0..<columnCount).map { vt[$0 * rankDimension + row] } })
        var residual = 0.0
        for i in 0..<rowCount { for j in 0..<columnCount {
            let reconstructed = (0..<rankDimension).reduce(0.0) { $0 + left.values[i][$1] * singular[$1] * right.values[$1][j] }
            residual = max(residual, abs(values[i][j] - reconstructed))
        } }
        guard singular.allSatisfy(\.isFinite), residual.isFinite else { throw NumericsError.nonFiniteResult }
        return SingularValueDecomposition(u: left, singularValues: singular, vTranspose: right, maximumResidual: residual, method: "Apple Accelerate LAPACK DGESVD")
        #else
        throw NumericsError.unsupported("General SVD requires Apple Accelerate and is available in the native macOS build.")
        #endif
    }

    func pseudoinverse(tolerance: Double = 1e-12) throws -> Matrix {
        try validateTolerance(tolerance)
        let decomposition = try singularValueDecomposition(), cutoff = (decomposition.singularValues.first ?? 0) * tolerance
        let inverse = decomposition.singularValues.map { $0 > cutoff ? 1 / $0 : 0 }
        let values: [[Double]] = (0..<columnCount).map { i in
            (0..<rowCount).map { j in inverse.indices.reduce(0.0) { $0 + decomposition.vTranspose.values[$1][i] * inverse[$1] * decomposition.u.values[j][$1] } }
        }
        return try Matrix(values)
    }

    private func checkedEigenpairs(_ eigenvalues: [ComplexScalar], _ vectors: [[ComplexScalar]], method: String) throws -> GeneralEigenDecomposition {
        var residual = 0.0
        for column in 0..<rowCount {
            for row in 0..<rowCount {
                let product = (0..<rowCount).reduce(ComplexScalar(real: 0)) { $0 + vectors[$1][column] * values[row][$1] }
                residual = max(residual, (product - eigenvalues[column] * vectors[row][column]).magnitude)
            }
        }
        guard residual.isFinite, eigenvalues.allSatisfy({ $0.real.isFinite && $0.imaginary.isFinite }), vectors.joined().allSatisfy({ $0.real.isFinite && $0.imaginary.isFinite }) else { throw NumericsError.nonFiniteResult }
        return GeneralEigenDecomposition(eigenvalues: eigenvalues, eigenvectors: vectors, maximumResidual: residual, method: method, notes: ["Repeated or defective eigenvalues may have dependent eigenvectors; a complete eigenbasis is not assumed."])
    }
}
