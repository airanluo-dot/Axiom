import Foundation

/// Numerical real roots of degree <= 4, in ascending coefficient order.
/// Derivative critical points isolate sign-changing roots and expose even-multiplicity roots.
/// This is Float64 isolation with a residual tolerance, not a symbolic root-count certificate.
public enum LowDegreePolynomial {
    public static func realRoots(_ coefficients: [Double], tolerance: Double = 1e-12) throws -> [Double] {
        try validateTolerance(tolerance)
        guard !coefficients.isEmpty, coefficients.count <= 5, coefficients.allSatisfy(\.isFinite) else { throw NumericsError.invalidArgument("A polynomial needs one to five finite coefficients in ascending power order.") }
        var polynomial = coefficients
        while polynomial.count > 1 && polynomial.last == 0 { polynomial.removeLast() }
        let scale = polynomial.map(abs).max() ?? 0
        guard scale > 0 else { throw NumericsError.invalidArgument("The zero polynomial has infinitely many roots.") }
        let normalized = polynomial.map { $0 / scale }
        guard zip(polynomial, normalized).allSatisfy({ $0.0 == 0 || $0.1 != 0 }) else { throw NumericsError.unsupported("Polynomial coefficient normalization underflowed; rescale the variable.") }
        polynomial = normalized
        if polynomial.count == 1 { return [] }
        if polynomial.count == 2 {
            let root = -polynomial[0] / polynomial[1]
            guard root.isFinite else { throw NumericsError.nonFiniteResult }
            return [root]
        }
        let degree = polynomial.count - 1
        let derivative = (1...degree).map { Double($0) * polynomial[$0] }
        let critical = try realRoots(derivative, tolerance: tolerance * 0.1)
        let leadLog = log(abs(polynomial[degree]))
        var logBound = 0.0
        for i in 0..<degree where polynomial[i] != 0 {
            logBound = max(logBound, log(2) + (log(abs(polynomial[i])) - leadLog) / Double(degree - i))
        }
        guard logBound < log(Double.greatestFiniteMagnitude) else { throw NumericsError.unsupported("A finite polynomial root bound cannot be represented in binary64.") }
        let bound = exp(logBound)
        let knots = [-bound] + critical.filter { $0 > -bound && $0 < bound } + [bound]
        var roots: [Double] = []
        for criticalPoint in knots where normalizedResidual(polynomial, at: criticalPoint) <= tolerance { roots.append(criticalPoint) }
        for index in 1..<knots.count {
            var lower = knots[index - 1], upper = knots[index]
            var lowValue = evaluation(polynomial, at: lower), highValue = evaluation(polynomial, at: upper)
            // A critical point already accepted as a multiple root is the interval boundary,
            // not an additional sign-changing root displaced by roundoff.
            if abs(lowValue.signed) <= tolerance * lowValue.magnitude || abs(highValue.signed) <= tolerance * highValue.magnitude { continue }
            guard (lowValue.signed < 0) != (highValue.signed < 0) else { continue }
            for _ in 0..<1100 {
                let middle = lower / 2 + upper / 2
                if middle == lower || middle == upper { break }
                let value = evaluation(polynomial, at: middle)
                if value.signed == 0 { lower = middle; upper = middle; break }
                if (value.signed < 0) == (lowValue.signed < 0) { lower = middle; lowValue = value }
                else { upper = middle; highValue = value }
                if upper - lower <= tolerance * max(Double.leastNonzeroMagnitude, abs(middle)) { break }
            }
            let candidate = lower / 2 + upper / 2
            if normalizedResidual(polynomial, at: candidate) <= 16 * tolerance { roots.append(candidate) }
            else { throw NumericsError.notConverged("An isolated polynomial root could not be validated at the requested tolerance.") }
        }
        var unique: [Double] = []
        for root in roots.sorted() {
            if let last = unique.last, abs(root - last) <= 8 * tolerance * max(Double.leastNonzeroMagnitude, max(abs(root), abs(last))) {
                if normalizedResidual(polynomial, at: root) < normalizedResidual(polynomial, at: last) { unique[unique.count - 1] = root }
            } else { unique.append(root) }
        }
        return unique
    }

    public static func normalizedResidual(_ coefficients: [Double], at value: Double) -> Double {
        let result = evaluation(coefficients, at: value)
        return result.magnitude == 0 ? 0 : abs(result.signed) / result.magnitude
    }

    private static func evaluation(_ coefficients: [Double], at x: Double) -> (signed: Double, magnitude: Double) {
        var value = 0.0, magnitude = 0.0
        for coefficient in coefficients.reversed() { value = value * x + coefficient; magnitude = magnitude * abs(x) + abs(coefficient) }
        if value.isFinite, magnitude.isFinite { return (value, magnitude) }
        // Rescale polynomial terms in logarithms when Horner evaluation overflows.
        let logX = log(abs(x))
        var terms: [(log: Double, sign: Double)] = []
        for (power, coefficient) in coefficients.enumerated() where coefficient != 0 {
            let sign = (coefficient < 0 ? -1.0 : 1.0) * (x < 0 && power % 2 == 1 ? -1 : 1)
            terms.append((log(abs(coefficient)) + Double(power) * logX, sign))
        }
        let largest = terms.map(\.log).max() ?? 0
        value = 0; magnitude = 0
        for term in terms { let size = exp(term.log - largest); value += term.sign * size; magnitude += size }
        return (value, magnitude)
    }
}
