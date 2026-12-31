import Foundation

public struct MatrixIntegralResult: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case converged, evaluationBudgetExhausted, nonConvergence }

    public let kind: String
    public let arithmetic: String
    public let expression: String?
    public let variable: String?
    public let lower: Double
    public let upper: Double
    public let tolerance: Double
    public let rows: Int
    public let columns: Int
    /// Typed real matrix and absolute error estimates in the original units.
    /// All three result fields are absent when a numerical stop occurs.
    public let value: MathValue?
    public let estimatedError: [[Double]]?
    public let maximumEstimatedError: Double?
    public let evaluations: Int
    public let maximumEvaluations: Int
    public let entryEvaluations: Int
    public let maximumEntryEvaluations: Int
    public let method: String
    public let status: Status
    public let converged: Bool
    public let isProven: Bool
    public let diagnostics: [String]
}

public enum FiniteIntegralResult: Sendable {
    case scalar(NumericalResult)
    case matrix(MatrixIntegralResult)

    /// An unresolved matrix is never an operand for subsequent arithmetic.
    public func resolvedValue() throws -> MathValue {
        switch self {
        case .scalar(let result): return .real(result.value)
        case .matrix(let result):
            guard result.converged, let value = result.value else {
                throw MathError.nonConvergence(result.diagnostics.first ?? "Matrix integration did not converge")
            }
            return value
        }
    }
}

extension MathEngine {
    /// A supplied global of the same name belongs to the called functions.
    /// The dummy coordinate shadows it only in the integrand. When a free
    /// global has no explicit binding, preserve direct calculus's existing
    /// coordinate convention. Formula integral(...) has its own local binder.
    func integrationSampler(_ expression: MathExpression, variable: String) -> (Double) throws -> MathValue {
        let captured = Self.canonicalBindings(constants)
        let randomSource = expression.description
        return { coordinate in
            try Task.checkCancellation()
            guard options.maximumSteps > 0, options.maximumRecursionDepth > 0 else {
                throw MathError.resourceLimit("Evaluation limits must be positive")
            }
            var locals = captured
            locals[variable] = .real(coordinate)
            let evaluator = ExpressionEvaluator(engine: self, globalBindings: captured[variable] == nil ? locals : captured,
                                                 randomSource: randomSource)
            evaluator.localTurns.removeValue(forKey: variable)
            return try evaluator.evaluate(expression, variables: locals, depth: 0)
        }
    }

    public func integrateFinite(_ source: String, variable rawVariable: String = "x", lower: Double, upper: Double,
                                tolerance: Double = 1e-9, maximumEvaluations: Int = 500_000) throws -> FiniteIntegralResult {
        let expression = try parse(source), variable = Self.canonicalIdentifier(rawVariable)
        return try NumericalQuadrature.typed(lower: lower, upper: upper, tolerance: tolerance,
            maximumEvaluations: maximumEvaluations, expression: source, variable: rawVariable, emptyShape: {
                let captured = Self.canonicalBindings(constants)
                return try ExpressionEvaluator(engine: self, globalBindings: captured)
                    .emptyIntegralShape(expression, variable: variable, variables: captured)
            }, function: integrationSampler(expression, variable: variable))
    }
}

private struct MatrixSamples: QuadratureValue {
    let cells: [Double]
    var quadratureFinite: Bool { cells.allSatisfy(\.isFinite) }
    static func combine(_ a: Self, _ b: Self, _ c: Self, _ body: (Double, Double, Double) -> Double) throws -> Self {
        guard a.cells.count == b.cells.count, a.cells.count == c.cells.count else {
            throw MathError.dimensionMismatch("Matrix quadrature sample sizes disagree")
        }
        var cells: [Double] = []
        cells.reserveCapacity(a.cells.count)
        for i in a.cells.indices {
            if i & 1023 == 0 { try Task.checkCancellation() }
            let value = body(a.cells[i], b.cells[i], c.cells[i])
            guard value.isFinite else { throw MathError.nonConvergence("A matrix quadrature intermediate exceeded binary64 range") }
            cells.append(value)
        }
        return .init(cells: cells)
    }
}

/// Use a separate binary exponent for each cell. Choose it only once, at
/// the first nonzero sample. Earlier samples of that entry were all zero.
/// The shared Simpson test still compares errors in the ORIGINAL units.
private final class MatrixSampleScale {
    private var exponents: [Int?]
    private var peaks: [Double]
    private let intervalExponent: Int

    init(count: Int, intervalExponent: Int) {
        exponents = Array(repeating: nil, count: count)
        peaks = Array(repeating: 0, count: count)
        self.intervalExponent = intervalExponent
    }

    func normalized(_ matrix: MathMatrix) throws -> MatrixSamples {
        var cells: [Double] = []
        cells.reserveCapacity(exponents.count)
        for row in matrix.values {
            try Task.checkCancellation()
            for entry in row {
                let value = try entry.requireReal()
                if value == 0 { cells.append(value); continue }
                let index = cells.count
                peaks[index] = max(peaks[index], abs(value))
                let shift = exponents[index] ?? value.exponent
                exponents[index] = shift
                let normalized = Double(sign: value.sign, exponent: value.exponent - shift, significand: value.significand)
                guard normalized.isNormal else {
                    throw MathError.nonConvergence("A nonzero matrix sample cannot retain its working precision at the chosen scale")
                }
                cells.append(normalized)
            }
        }
        return MatrixSamples(cells: cells)
    }

    func acceptable(_ errors: MatrixSamples, budget: Double) -> Bool {
        for (index, error) in errors.cells.enumerated() where error != 0 {
            guard error > 0, budget > 0 else { return false }
            let exponent = error.exponent + (exponents[index] ?? 0) + intervalExponent
            if exponent > budget.exponent || (exponent == budget.exponent && error.significand > budget.significand) {
                return false
            }
        }
        return true
    }

    func projected(_ value: Double, index: Int, error: Bool) throws -> Double {
        if value == 0 { return value }
        let exponent = value.exponent + (exponents[index] ?? 0) + intervalExponent
        let actual = Double(sign: value.sign, exponent: exponent, significand: value.significand)
        guard actual.isFinite else { throw MathError.nonConvergence("A matrix integral exceeds finite binary64 range") }
        if error {
            // Round a positive subnormal estimate upward if the final
            // projection would underestimate it, including underflow to 0.
            if actual == 0 || actual.exponent < exponent ||
               (actual.exponent == exponent && actual.significand < value.significand) { return actual.nextUp }
        } else if actual == 0 {
            throw MathError.nonConvergence("A nonzero matrix integral is below binary64 range")
        }
        return actual
    }

    /// Include a scale-sensitive roundoff estimate even when opposite
    /// signed panels cancel. gamma_n uses the maximum reduction path
    /// (recursive joins plus grid additions), with ten further operations
    /// for the leaf width, Simpson weights and correction.
    /// Richardson correction uses (16*fine-coarse)/15, giving an absolute
    /// weight sum of at most 17/15 times the interval width.
    func roundoff(index: Int, width: Double, reductionDepth: Int) -> Double {
        let peak = peaks[index]
        if width == 0 || peak == 0 { return 0 }
        let nu = Double(reductionDepth + 10) * (Double.ulpOfOne / 2)
        let factor = (17.0 / 15) * nu / (1 - nu)
        let estimate = Double(sign: .plus, exponent: width.exponent + peak.exponent,
                              significand: width.significand * peak.significand * factor)
        return max(estimate, Double.leastNonzeroMagnitude)
    }
}

extension NumericalQuadrature {
    static func typed(lower: Double, upper: Double, tolerance: Double, maximumEvaluations: Int = 500_000,
                      expression: String? = nil, variable: String? = nil,
                      emptyShape: () throws -> IntegralShape, function: (Double) throws -> MathValue) throws -> FiniteIntegralResult {
        try validate(lower: lower, upper: upper, tolerance: tolerance, maximumEvaluations: maximumEvaluations)
        let rows: Int, columns: Int
        var first: MathValue?
        if lower == upper {
            let shape = try emptyShape()
            if shape.isScalar {
                return .scalar(.init(value: 0, estimatedError: 0, evaluations: 0, method: "adaptive Simpson"))
            }
            guard case .matrix(let r, let c) = shape else {
                throw MathError.unsupported("A zero-length integral requires a structurally known scalar or matrix shape")
            }
            rows = r
            columns = c
        } else {
            // This is the first required Simpson node. Reuse it exactly
            // once, without a separate type probe or evaluating extra points.
            first = try function(min(lower, upper))
            try Task.checkCancellation()
            guard let matrix = first?.matrixValue else {
                return .scalar(try integrate(lower: lower, upper: upper, tolerance: tolerance,
                                              maximumEvaluations: maximumEvaluations) { x in
                    let sample = try first ?? function(x)
                    first = nil
                    guard sample.matrixValue == nil else {
                        throw MathError.dimensionMismatch("Scalar integrand became a matrix at \(x)")
                    }
                    return try sample.requireReal()
                })
            }
            rows = matrix.rowCount
            columns = matrix.columnCount
        }

        let count = rows * columns, maximumEntryEvaluations = 5_000_000
        let limit = min(maximumEvaluations, maximumEntryEvaluations / count)
        // Use a dyadic change of coordinates when widths themselves would
        // cause underflow in a panel or overflow in a grid sum. The mapping
        // is checked for representably distinct points before accepting a panel.
        let a = min(lower, upper), b = max(lower, upper), width = b - a
        let rescale = width > 0 && (width < Double.leastNormalMagnitude.squareRoot()
                                    || width > Double.greatestFiniteMagnitude.squareRoot())
        let scale = MatrixSampleScale(count: count, intervalExponent: rescale ? width.exponent : 0)
        let coordinateMap: ((Double) -> Double)? = rescale ? { position in
            if position <= 0 { return a }
            if position >= width.significand { return b }
            return a + Double(sign: .plus, exponent: position.exponent + width.exponent,
                              significand: position.significand)
        } : nil
        var evaluations = 0
        let method = lower == upper ? "Zero-length interval with structural matrix shape"
            : "Shared adaptive Simpson panels with independent grids and per-entry error estimates"
        func report(_ status: MatrixIntegralResult.Status, value: MathValue? = nil,
                    errors: [[Double]]? = nil, messages: [String]) -> FiniteIntegralResult {
            .matrix(.init(kind: "matrix", arithmetic: "binary64", expression: expression, variable: variable,
                          lower: lower, upper: upper, tolerance: tolerance,
                          rows: rows, columns: columns, value: value, estimatedError: errors,
                          maximumEstimatedError: errors?.joined().max(), evaluations: evaluations,
                          maximumEvaluations: maximumEvaluations, entryEvaluations: evaluations * count,
                          maximumEntryEvaluations: maximumEntryEvaluations, method: method,
                          status: status, converged: status == .converged, isProven: false, diagnostics: messages))
        }
        do {
            let zero = MatrixSamples(cells: Array(repeating: 0, count: count))
            let start = rescale ? (lower < upper ? 0 : width.significand) : lower
            let end = rescale ? (lower < upper ? width.significand : 0) : upper
            let result = try adaptive(lower: start, upper: end, tolerance: tolerance, maximumEvaluations: limit,
                                      zero: zero, coordinateMap: coordinateMap, acceptable: scale.acceptable) { x in
                try Task.checkCancellation()
                let sample = try first ?? function(x)
                first = nil
                try Task.checkCancellation()
                guard let matrix = sample.matrixValue, matrix.rowCount == rows, matrix.columnCount == columns else {
                    throw MathError.dimensionMismatch("Expected a \(rows) by \(columns) matrix throughout the interval. The integrand changed shape at \(x)")
                }
                evaluations += 1
                return try scale.normalized(matrix)
            }
            var values: [[MathValue]] = [], errors: [[Double]] = []
            for row in 0..<rows {
                try Task.checkCancellation()
                var entries: [MathValue] = [], estimates: [Double] = []
                for column in 0..<columns {
                    let i = row * columns + column
                    let entry = try scale.projected(result.value.cells[i], index: i, error: false)
                    let error = try scale.projected(result.error.cells[i], index: i, error: true)
                    // Do not promise an absolute tolerance below the output
                    // spacing even when the two computed grids agree exactly.
                    let estimate = max(error, entry == 0 ? 0 : entry.ulp,
                                       scale.roundoff(index: i, width: width, reductionDepth: result.reductionDepth))
                    guard estimate <= tolerance else {
                        throw MathError.nonConvergence("Requested matrix tolerance is below the estimated binary64 rounding resolution")
                    }
                    entries.append(.real(entry))
                    estimates.append(estimate)
                }
                values.append(entries)
                errors.append(estimates)
            }
            return try report(.converged, value: .matrix(MathMatrix(values)), errors: errors,
                messages: ["Per-entry estimates include adaptive error, grid disagreement, observed-scale rounding and output spacing. Finite samples cannot rule out narrow features, shape changes or singularities between nodes."])
        } catch let stop as BudgetExhausted {
            try Task.checkCancellation()
            return report(.evaluationBudgetExhausted,
                          messages: ["Matrix quadrature reached its shared limit of \(stop.limit) evaluations.",
                                     "No partial matrix was returned. This stop does not establish divergence."])
        } catch MathError.nonConvergence(let message) {
            try Task.checkCancellation()
            return report(.nonConvergence,
                          messages: [message, "No partial matrix was returned. This stop does not establish divergence."])
        }
    }
}
