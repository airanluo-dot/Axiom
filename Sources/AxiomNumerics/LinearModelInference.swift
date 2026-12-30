import Foundation

public struct LinearModelAnalysis: Codable, Sendable {
    public let fit: RegressionResult
    public let standardErrors: [Double?]
    public let degreesOfFreedom: Int
    public let rank: Int
    public let tolerance: Double
    public let hasIntercept: Bool
    public let diagnostics: [String]
}

public extension Statistics {
    /// Unweighted linear-in-parameter model, including a known additive offset.
    /// Columns are rescaled and, when an intercept is present, centered before
    /// the shared Householder QR. Coefficient uncertainties come from R^-1;
    /// no normal equation is formed. Rank is a numerical decision at tolerance.
    static func linearModelAnalysis(design: [[Double]], observed: [Double], offset: [Double]? = nil,
                                    tolerance: Double = 1e-12) throws -> LinearModelAnalysis {
        let original = try Matrix(design)
        let n = original.rowCount, p = original.columnCount
        try validateTolerance(tolerance)
        guard n >= p, observed.count == n, observed.allSatisfy(\.isFinite) else {
            throw NumericsError.invalidArgument("A linear model requires at least one observation per parameter and finite matched data.")
        }
        let offset = offset ?? Array(repeating: 0, count: n)
        guard offset.count == n, offset.allSatisfy(\.isFinite) else { throw NumericsError.dimensionMismatch("The known model offset needs one finite value per observation.") }
        let response = zip(observed, offset).map { $0.0 - $0.1 }
        guard response.allSatisfy(\.isFinite) else { throw NumericsError.unsupported("The response minus its known offset exceeds binary64; rescale the data.") }
        let constants = (0..<p).filter { j in design.allSatisfy { $0[j] == design[0][j] } }
        guard constants.count <= 1, !constants.contains(where: { design[0][$0] == 0 }) else { throw NumericsError.singularMatrix }
        let intercept = constants.first
        let assumptions = ["Unweighted ordinary least squares with fixed design and known offset", "Independent constant-variance errors; normal errors for exact finite-sample Student t inference", "Rank is determined numerically after column rescaling at tolerance \(tolerance)"]

        // Preserve the specialized centered-residual path for a straight line,
        // especially when predictor values share a very large location offset.
        if p == 2, let intercept {
            let predictor = 1 - intercept, constant = design[0][intercept]
            let line = try linearRegressionAnalysis(x: design.map { $0[predictor] }, y: response)
            var coefficients = Array(repeating: 0.0, count: p)
            coefficients[intercept] = line.fit.coefficients[0] / constant
            coefficients[predictor] = line.fit.coefficients[1]
            var errors: [Double?] = Array(repeating: nil, count: p)
            errors[intercept] = line.interceptStandardError.map { $0 / abs(constant) }
            errors[predictor] = line.slopeStandardError
            let predicted = zip(line.fit.predicted, offset).map { $0.0 + $0.1 }
            guard coefficients.allSatisfy(\.isFinite), predicted.allSatisfy(\.isFinite), errors.compactMap({ $0 }).allSatisfy(\.isFinite) else { throw NumericsError.nonFiniteResult }
            let fit = RegressionResult(coefficients: coefficients, predicted: predicted, residuals: line.fit.residuals,
                sumSquaredErrors: line.fit.sumSquaredErrors, rSquared: line.fit.rSquared,
                residualStandardError: line.fit.residualStandardError, iterations: 1, converged: true, method: line.fit.method)
            return .init(fit: fit, standardErrors: errors, degreesOfFreedom: n - p, rank: p, tolerance: tolerance,
                         hasIntercept: true, diagnostics: assumptions)
        }

        var normalized = design, means = Array(repeating: 0.0, count: p), scales = Array(repeating: 1.0, count: p)
        for j in 0..<p {
            try Task.checkCancellation()
            if j == intercept { for i in 0..<n { normalized[i][j] = 1 }; continue }
            let magnitude = design.reduce(0.0) { max($0, abs($1[j])) }
            guard magnitude > 0 else { throw NumericsError.singularMatrix }
            if intercept != nil {
                let origin = design[0][j]
                let shifted = design.map { row -> Double in
                    let difference = row[j] - origin
                    return difference.isFinite ? difference / magnitude : row[j] / magnitude - origin / magnitude
                }
                let meanShift = try linearModelSum(shifted) / Double(n)
                let centered = shifted.map { $0 - meanShift }
                let spread = centered.map(abs).max() ?? 0
                guard spread > 0 else { throw NumericsError.singularMatrix }
                means[j] = origin.addingProduct(magnitude, meanShift)
                scales[j] = magnitude * spread
                guard scales[j].isFinite, scales[j] > 0 else { throw NumericsError.unsupported("A model column's spread cannot be represented in binary64.") }
                for i in 0..<n { normalized[i][j] = centered[i] / spread }
            } else {
                scales[j] = magnitude
                for i in 0..<n { normalized[i][j] = design[i][j] / magnitude }
            }
        }
        let responseScale = max(response.map(abs).max() ?? 0, Double.leastNormalMagnitude)
        let scaledResponse = response.map { $0 / responseScale }
        let qr = try Matrix(normalized).leastSquaresFactorization(scaledResponse, tolerance: tolerance)
        let gamma = qr.solution
        var coefficients = Array(repeating: 0.0, count: p)
        for j in 0..<p where j != intercept {
            coefficients[j] = linearModelRatio(gamma[j], multiply: responseScale, divide: scales[j])
        }
        if let intercept {
            var value = gamma[intercept] * responseScale
            for j in 0..<p where j != intercept { value = value.addingProduct(-coefficients[j], means[j]) }
            coefficients[intercept] = value / design[0][intercept]
        }

        var inverseR = Array(repeating: Array(repeating: 0.0, count: p), count: p)
        for column in 0..<p {
            try Task.checkCancellation()
            for i in stride(from: p - 1, through: 0, by: -1) {
                var value = i == column ? 1.0 : 0.0
                if i + 1 < p { for j in (i + 1)..<p { value = value.addingProduct(-qr.upper[i][j], inverseR[j][column]) } }
                inverseR[i][column] = value / qr.upper[i][i]
            }
        }
        // QR keeps a separately scaled triangular factor. Restore its inverse
        // to the normalized design's original units before computing errors.
        inverseR = inverseR.map { $0.map { $0 / qr.upperScale } }
        var predicted: [Double] = [], residuals: [Double] = [], normalizedResidualNorm = 0.0
        for i in 0..<n {
            if i % 1024 == 0 { try Task.checkCancellation() }
            let fitted = try linearModelSum(zip(normalized[i], gamma).map { $0.0 * $0.1 })
            let residual = scaledResponse[i] - fitted
            normalizedResidualNorm = hypot(normalizedResidualNorm, residual)
            residuals.append(residual * responseScale)
            predicted.append(offset[i].addingProduct(responseScale, fitted))
        }
        let residualNorm = normalizedResidualNorm * responseScale, squaredError = residualNorm * residualNorm
        let df = n - p, sigmaNormalized = df > 0 ? normalizedResidualNorm / sqrt(Double(df)) : nil
        var errors: [Double?] = Array(repeating: nil, count: p)
        let uncertaintyResolved = normalizedResidualNorm > 64 * Double.ulpOfOne * max(1, sqrt(Double(n)))
        if let sigmaNormalized, uncertaintyResolved {
            for j in 0..<p {
                let norm: Double, denominator: Double
                if j == intercept {
                    var row = inverseR[j]
                    for k in 0..<p where k != j {
                        for c in 0..<p { row[c] = row[c].addingProduct(-means[k] / scales[k], inverseR[k][c]) }
                    }
                    norm = row.reduce(0) { hypot($0, $1) }; denominator = abs(design[0][j])
                } else { norm = inverseR[j].reduce(0) { hypot($0, $1) }; denominator = scales[j] }
                errors[j] = linearModelRatio(sigmaNormalized * norm, multiply: responseScale, divide: denominator)
            }
        }
        let mean: Double
        if intercept == nil { mean = 0 }
        else { mean = try linearModelSum(scaledResponse) / Double(n) }
        let totalNorm = scaledResponse.reduce(0) { hypot($0, $1 - mean) }
        let ratio = totalNorm > 0 ? normalizedResidualNorm / totalNorm : nil
        let rSquared = ratio.map { 1 - $0 * $0 }
        guard coefficients.allSatisfy(\.isFinite), predicted.allSatisfy(\.isFinite), residuals.allSatisfy(\.isFinite),
              squaredError.isFinite, errors.compactMap({ $0 }).allSatisfy(\.isFinite), rSquared?.isFinite != false else {
            throw NumericsError.unsupported("The fitted result or uncertainty exceeds binary64; rescale the model and data.")
        }
        let residualError = sigmaNormalized.map { $0 * responseScale }
        let fit = RegressionResult(coefficients: coefficients, predicted: predicted, residuals: residuals,
            sumSquaredErrors: squaredError, rSquared: rSquared, residualStandardError: residualError,
            iterations: 1, converged: true, method: "Centered and column-scaled Householder QR ordinary least squares; \(qr.method)")
        var notes = assumptions
        if intercept == nil { notes.append("No constant design column: R squared uses the uncentered response after the known offset.") }
        if df > 0, !uncertaintyResolved { notes.append("Residual variation is at or below this binary64 QR calculation's resolution; coefficient standard errors and t inference are unresolved.") }
        if residualNorm > 0, squaredError == 0 { notes.append("The sum of squared errors underflows binary64; uncertainty still uses the unsquared residual norm.") }
        return .init(fit: fit, standardErrors: errors, degreesOfFreedom: df, rank: p,
                     tolerance: tolerance, hasIntercept: intercept != nil, diagnostics: notes)
    }

    static func regressionCoefficientTest(design: [[Double]], observed: [Double], offset: [Double]? = nil,
                                          coefficientIndex: Int, nullValue: Double = 0,
                                          alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateConfidence(confidence)
        let analysis = try linearModelAnalysis(design: design, observed: observed, offset: offset)
        guard analysis.fit.coefficients.indices.contains(coefficientIndex), nullValue.isFinite else {
            throw NumericsError.invalidArgument("The coefficient index and null value must identify a finite model coefficient.")
        }
        guard analysis.degreesOfFreedom > 0, let error = analysis.standardErrors[coefficientIndex], error > 0 else {
            throw NumericsError.invalidArgument("Coefficient t inference requires residual degrees of freedom and positive residual variation.")
        }
        let estimate = analysis.fit.coefficients[coefficientIndex], score = (estimate - nullValue) / error
        guard score.isFinite else { throw NumericsError.unsupported("The coefficient statistic is outside binary64.") }
        let distribution = Distribution.studentT(degreesOfFreedom: Double(analysis.degreesOfFreedom))
        let interval = try symmetricInterval(estimate: estimate, standardError: error, distribution: distribution,
            confidence: confidence, method: "Ordinary least-squares coefficient Student t interval")
        return HypothesisTestResult(statistic: score, pValue: try pValue(score, distribution: distribution, alternative: alternative),
            degreesOfFreedom: Double(analysis.degreesOfFreedom), standardError: error, alternative: alternative,
            estimate: estimate, nullValue: nullValue, confidenceInterval: interval,
            method: "Ordinary least-squares coefficient Student t test; independent normal constant-variance errors")
    }
}

private func linearModelSum(_ values: [Double]) throws -> Double {
    var total = 0.0, correction = 0.0
    for (i, value) in values.enumerated() {
        if i % 1024 == 0 { try Task.checkCancellation() }
        let adjusted = value - correction, next = total + adjusted
        correction = (next - total) - adjusted; total = next
    }
    return total
}

private func linearModelRatio(_ value: Double, multiply: Double, divide: Double) -> Double {
    if value == 0 { return value }
    return Double(sign: value.sign, exponent: value.exponent + multiply.exponent - divide.exponent,
                  significand: abs(value.significand * multiply.significand / divide.significand))
}
