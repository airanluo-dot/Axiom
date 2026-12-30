import Foundation

public struct LinearRegressionAnalysis: Codable, Sendable {
    public let fit: RegressionResult
    public let count: Int
    public let degreesOfFreedom: Int
    public let meanX: Double
    public let meanY: Double
    public let slopeStandardError: Double?
    public let interceptStandardError: Double?
    public let assumptions: [String]
}

public extension Statistics {
    /// Unweighted ordinary least squares with an intercept. Centering before
    /// rescaling keeps large coordinate offsets out of the normal equations.
    /// Slope inference uses residual variance/(centered sum of squares of x).
    /// Reference: https://docs.scipy.org/doc/scipy/reference/generated/scipy.stats.linregress.html
    static func linearRegressionAnalysis(x: [Double], y: [Double]) throws -> LinearRegressionAnalysis {
        guard x.count == y.count, x.count >= 2, x.allSatisfy(\.isFinite), y.allSatisfy(\.isFinite) else {
            throw NumericsError.invalidArgument("A linear fit requires at least two finite paired observations.")
        }
        try Task.checkCancellation()
        let sx = x.map(abs).max() ?? 0, sy = max(y.map(abs).max() ?? 0, Double.leastNormalMagnitude)
        guard sx > 0 else { throw NumericsError.invalidArgument("A linear fit requires nonconstant x coordinates.") }
        func offsets(_ values: [Double], scale: Double) -> [Double] {
            let origin = values[0]
            return values.map { value in
                let difference = value - origin
                return difference.isFinite ? difference / scale : value / scale - origin / scale
            }
        }
        func sum(_ values: [Double]) throws -> Double {
            var total = 0.0, correction = 0.0
            for (i, value) in values.enumerated() {
                if i % 1024 == 0 { try Task.checkCancellation() }
                let adjusted = value - correction, next = total + adjusted
                correction = (next - total) - adjusted; total = next
            }
            return total
        }
        let u = offsets(x, scale: sx), v = offsets(y, scale: sy), n = Double(x.count)
        let um = try sum(u) / n, vm = try sum(v) / n
        let du = u.map { $0 - um }, dv = v.map { $0 - vm }
        let xx = try sum(du.map { $0 * $0 }), xy = try sum(zip(du, dv).map { $0.0 * $0.1 })
        guard xx > 0, xx.isFinite else { throw NumericsError.invalidArgument("The x coordinates are constant or their spread cannot be resolved in binary64.") }
        let normalizedSlope = xy / xx
        let slope = scaledRegressionRatio(normalizedSlope, multiplyBy: sy, divideBy: sx)
        let mx = x[0].addingProduct(sx, um), my = y[0].addingProduct(sy, vm)
        let intercept = my.addingProduct(-slope, mx)
        var predicted: [Double] = [], residuals: [Double] = []
        predicted.reserveCapacity(x.count); residuals.reserveCapacity(x.count)
        var residualNorm = 0.0, normalizedResidualNorm = 0.0, centeredYNorm = 0.0
        for i in x.indices {
            if i % 1024 == 0 { try Task.checkCancellation() }
            let normalizedResidual = dv[i].addingProduct(-normalizedSlope, du[i])
            let residual = sy * normalizedResidual
            let prediction = y[0].addingProduct(sy, vm.addingProduct(normalizedSlope, du[i]))
            predicted.append(prediction); residuals.append(residual)
            residualNorm = hypot(residualNorm, residual)
            normalizedResidualNorm = hypot(normalizedResidualNorm, normalizedResidual)
            centeredYNorm = hypot(centeredYNorm, dv[i])
        }
        let squaredError = residualNorm * residualNorm
        guard [slope, intercept, mx, my, squaredError].allSatisfy(\.isFinite),
              predicted.allSatisfy(\.isFinite), residuals.allSatisfy(\.isFinite) else {
            throw NumericsError.unsupported("The fitted coefficients or sum of squared residuals exceed binary64 range; rescale the data.")
        }
        let df = x.count - 2
        let residualError = df > 0 ? residualNorm / sqrt(Double(df)) : nil
        let slopeError = df > 0 ? scaledRegressionRatio(normalizedResidualNorm / sqrt(Double(df)) / sqrt(xx), multiplyBy: sy, divideBy: sx) : nil
        let interceptError: Double?
        if let residualError, let slopeError {
            interceptError = hypot(residualError / sqrt(n), slopeError * mx)
            guard slopeError.isFinite, interceptError?.isFinite == true else {
                throw NumericsError.unsupported("Regression parameter uncertainty exceeds binary64 range; rescale the data.")
            }
        } else { interceptError = nil }
        let ratio = centeredYNorm > 0 ? normalizedResidualNorm / centeredYNorm : nil
        let rSquared = ratio.map { min(1, max(0, 1 - $0 * $0)) }
        let fit = RegressionResult(coefficients: [intercept, slope], predicted: predicted, residuals: residuals,
            sumSquaredErrors: squaredError, rSquared: rSquared, residualStandardError: residualError,
            iterations: 1, converged: true, method: "Centered and scaled ordinary least squares; residuals evaluated in centered coordinates")
        return LinearRegressionAnalysis(fit: fit, count: x.count, degreesOfFreedom: df, meanX: mx, meanY: my,
            slopeStandardError: slopeError, interceptStandardError: interceptError,
            assumptions: ["Linear conditional mean with an intercept", "Independent errors with constant variance", "Normal errors for exact finite-sample t inference", "x coordinates treated as fixed or conditioned upon"])
    }

    static func regressionSlopeTest(x: [Double], y: [Double], nullSlope: Double = 0,
                                    alternative: TestAlternative = .twoSided, confidence: Double = 0.95) throws -> HypothesisTestResult {
        try validateConfidence(confidence)
        guard nullSlope.isFinite else { throw NumericsError.invalidArgument("The null slope must be finite.") }
        let analysis = try linearRegressionAnalysis(x: x, y: y)
        guard analysis.degreesOfFreedom > 0, let error = analysis.slopeStandardError, error > 0 else {
            throw NumericsError.invalidArgument("Slope t inference requires at least three pairs and positive residual variation; a zero standard error does not define a finite t statistic.")
        }
        let estimate = analysis.fit.coefficients[1], score = (estimate - nullSlope) / error
        guard score.isFinite else { throw NumericsError.unsupported("The slope statistic is outside binary64 range.") }
        let distribution = Distribution.studentT(degreesOfFreedom: Double(analysis.degreesOfFreedom))
        let interval = try symmetricInterval(estimate: estimate, standardError: error, distribution: distribution,
            confidence: confidence, method: "Linear regression slope Student t interval")
        return HypothesisTestResult(statistic: score, pValue: try pValue(score, distribution: distribution, alternative: alternative),
            degreesOfFreedom: Double(analysis.degreesOfFreedom), standardError: error, alternative: alternative,
            estimate: estimate, nullValue: nullSlope, confidenceInterval: interval,
            method: "Ordinary least-squares slope Student t test; independent normal constant-variance errors; intercept estimated")
    }
}

private func scaledRegressionRatio(_ value: Double, multiplyBy scale: Double, divideBy denominator: Double) -> Double {
    if value == 0 { return value }
    return Double(sign: value.sign, exponent: value.exponent + scale.exponent - denominator.exponent,
                  significand: abs(value.significand * scale.significand / denominator.significand))
}
