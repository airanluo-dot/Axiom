import Foundation
import AxiomMath
import AxiomNumerics

/// One numerical backend serves inline document fits and structured requests.
public enum RegressionFunctionBridge {
    public static func install(into engine: inout MathEngine) {
        engine.registerRegressionBackend { specification, predictor in
            try fit(specification, predictor: predictor)
        }
    }

    static func fit(_ specification: MathRegressionSpecification,
                    predictor: RegressionPredictor) throws -> MathRegressionFit {
        try Task.checkCancellation()
        if let design = specification.design {
            let analysis = try Statistics.linearModelAnalysis(design: design, observed: specification.observed, offset: specification.offset)
            let fit = analysis.fit
            return try MathRegressionFit(specification: specification, estimates: fit.coefficients,
                predicted: fit.predicted, residuals: fit.residuals, sumSquaredErrors: fit.sumSquaredErrors,
                rSquared: fit.rSquared, residualStandardError: fit.residualStandardError,
                standardErrors: analysis.standardErrors, rank: analysis.rank, iterations: fit.iterations,
                converged: fit.converged, method: fit.method, notes: analysis.diagnostics)
        }
        let count = specification.observed.count
        var cachedParameters: [Double]?, cachedValues: [Double] = []
        func predictions(_ parameters: [Double]) throws -> [Double] {
            try Task.checkCancellation()
            if cachedParameters == parameters { return cachedValues }
            let values = try predictor(parameters)
            guard values.count == count, values.allSatisfy(\.isFinite) else {
                throw MathError.domain("A regression model must return one finite prediction for every observation")
            }
            cachedParameters = parameters; cachedValues = values
            return values
        }
        let result = try Statistics.nonlinearRegression(x: (0..<count).map(Double.init), y: specification.observed,
            initialParameters: specification.initial, maxIterations: specification.maximumIterations,
            tolerance: specification.tolerance) { index, parameters in
                try predictions(parameters)[Int(index)]
            }
        let rank = try fullLocalRank(parameters: result.coefficients, observations: count, predictor: predictor)
        var notes = ["Local nonlinear least squares from the supplied initial parameters; convergence does not establish a global minimum",
                     "Local identifiability is checked with a column-scaled finite-difference Jacobian; nonlinear coefficients do not acquire exact OLS t-test provenance"]
        if rank == nil { notes.append("Full local Jacobian rank was not established; parameters cannot be published into dependent expressions.") }
        if !result.converged { notes.append("The local optimizer reached its stopping limit without convergence; parameters cannot be published into dependent expressions.") }
        return try MathRegressionFit(specification: specification, estimates: result.coefficients,
            predicted: result.predicted, residuals: result.residuals, sumSquaredErrors: result.sumSquaredErrors,
            rSquared: result.rSquared, residualStandardError: result.residualStandardError,
            standardErrors: Array(repeating: nil, count: result.coefficients.count), rank: rank,
            iterations: result.iterations, converged: result.converged, method: result.method, notes: notes)
    }

    private static func fullLocalRank(parameters: [Double], observations: Int,
                                      predictor: RegressionPredictor) throws -> Int? {
        let columns = parameters.count
        var jacobian = Array(repeating: Array(repeating: 0.0, count: columns), count: observations)
        for j in parameters.indices {
            try Task.checkCancellation()
            let h = 6e-6 * max(1, abs(parameters[j]))
            var above = parameters, below = parameters
            above[j] += h; below[j] -= h
            guard above[j].isFinite, below[j].isFinite, above[j] != below[j] else { return nil }
            let upper: [Double], lower: [Double]
            do { upper = try predictor(above); lower = try predictor(below) }
            catch is CancellationError { throw CancellationError() }
            catch { return nil }
            guard upper.count == observations, lower.count == observations else { return nil }
            var column: [Double] = []
            for i in 0..<observations { column.append((upper[i] / 2 - lower[i] / 2) / h) }
            let scale = column.map(abs).max() ?? 0
            guard scale.isFinite, scale > 0, column.allSatisfy(\.isFinite) else { return nil }
            for i in 0..<observations { jacobian[i][j] = column[i] / scale }
        }
        do {
            _ = try Matrix(jacobian).leastSquares(Array(repeating: 0, count: observations), tolerance: 1e-10)
            return columns
        } catch is CancellationError { throw CancellationError() }
        catch { return nil }
    }
}

extension AutomationService {
    func inlineRegressionOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let engine = try engine(arguments)
        let parameters: [String]?
        if let supplied = arguments["parameters"] {
            guard let list = supplied.arrayValue, list.allSatisfy({ $0.stringValue != nil }) else {
                throw AutomationError.invalidArgument("parameters must be an array of mathematical names")
            }
            parameters = list.compactMap(\.stringValue)
        } else { parameters = nil }
        let initial: [String: Double]
        if let supplied = arguments["initial"] {
            guard let object = supplied.objectValue else { throw AutomationError.invalidArgument("initial must map parameter names to finite numbers") }
            initial = try object.mapValues { value in
                guard let number = value.numberValue, number.isFinite else { throw AutomationError.invalidArgument("Initial parameter values must be finite") }
                return number
            }
        } else { initial = [:] }
        return try .from(engine.regression(arguments.string("expression"), parameters: parameters, initial: initial,
            maximumIterations: arguments.integer("maxIterations", default: 200, range: 1...10_000),
            tolerance: arguments.number("tolerance", default: 1e-9)))
    }
}
