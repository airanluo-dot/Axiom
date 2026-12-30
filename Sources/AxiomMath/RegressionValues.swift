import Foundation

/// A concrete least-squares problem. A design matrix certifies that the core
/// proved the model affine in its parameters; rows correspond to observations.
/// Observations are never fabricated from fitted values or summary statistics.
public struct MathRegressionSpecification: Codable, Sendable, Equatable {
    public let source: String
    public let parameterNames: [String]
    public let observed: [Double]
    public let design: [[Double]]?
    public let offset: [Double]?
    public let initial: [Double]
    public let maximumIterations: Int
    public let tolerance: Double

    public init(source: String, parameterNames: [String], observed: [Double], design: [[Double]]? = nil,
                offset: [Double]? = nil, initial: [Double], maximumIterations: Int = 200, tolerance: Double = 1e-9) throws {
        try Task.checkCancellation()
        let names = try parameterNames.map(MathEngine.validatedIdentifier)
        guard source.utf8.count <= 1_000_000, !names.isEmpty, names.count <= 64,
              Set(names).count == names.count, !observed.isEmpty, observed.count <= 100_000,
              initial.count == names.count, observed.allSatisfy(\.isFinite), initial.allSatisfy(\.isFinite),
              (1...10_000).contains(maximumIterations), tolerance.isFinite, tolerance > 0, tolerance < 1 else {
            throw MathError.domain("A regression requires unique parameters, finite observations/initial values, and valid iteration/tolerance limits")
        }
        guard observed.count >= names.count else { throw MathError.dimensionMismatch("The regression is underdetermined: fewer observations than free parameters") }
        if let design {
            guard design.count == observed.count, design.count * names.count <= 1_000_000,
                  design.allSatisfy({ $0.count == names.count && $0.allSatisfy(\.isFinite) }) else {
                throw MathError.dimensionMismatch("A regression design requires one finite row per observation, one column per parameter, and at most one million cells")
            }
        } else if offset != nil { throw MathError.domain("A fixed design offset requires an affine regression design") }
        if let offset {
            guard offset.count == observed.count, offset.allSatisfy(\.isFinite) else { throw MathError.dimensionMismatch("A regression offset must match the finite observation vector") }
        }
        self.source = source; self.parameterNames = names; self.observed = observed
        self.design = design; self.offset = offset; self.initial = initial
        self.maximumIterations = maximumIterations; self.tolerance = tolerance
    }
    private enum CodingKeys: String, CodingKey { case source, parameterNames, observed, design, offset, initial, maximumIterations, tolerance }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(source: c.decode(String.self, forKey: .source), parameterNames: c.decode([String].self, forKey: .parameterNames),
                      observed: c.decode([Double].self, forKey: .observed), design: c.decodeIfPresent([[Double]].self, forKey: .design),
                      offset: c.decodeIfPresent([Double].self, forKey: .offset), initial: c.decode([Double].self, forKey: .initial),
                      maximumIterations: c.decodeIfPresent(Int.self, forKey: .maximumIterations) ?? 200,
                      tolerance: c.decodeIfPresent(Double.self, forKey: .tolerance) ?? 1e-9)
    }
}

/// A numerical backend result with its complete fitting problem. Convergence
/// and full local rank are separate requirements before publishing parameters.
public struct MathRegressionFit: Codable, Sendable, Equatable, CustomStringConvertible {
    public let specification: MathRegressionSpecification
    public let estimates: [Double]
    public let predicted: [Double]
    public let residuals: [Double]
    public let sumSquaredErrors: Double
    public let rSquared: Double?
    public let residualStandardError: Double?
    public let standardErrors: [Double?]
    public let rank: Int?
    public let iterations: Int
    public let converged: Bool
    public let method: String
    public let notes: [String]
    public var sampleCount: Int { specification.observed.count }
    public var degreesOfFreedom: Int { sampleCount - specification.parameterNames.count }
    public var isPublishable: Bool { converged && rank == specification.parameterNames.count }

    public init(specification: MathRegressionSpecification, estimates: [Double], predicted: [Double], residuals: [Double],
                sumSquaredErrors: Double, rSquared: Double? = nil, residualStandardError: Double? = nil,
                standardErrors: [Double?] = [], rank: Int? = nil, iterations: Int, converged: Bool,
                method: String, notes: [String] = []) throws {
        try Task.checkCancellation()
        let count = specification.parameterNames.count
        let errors = standardErrors.isEmpty ? Array<Double?>(repeating: nil, count: count) : standardErrors
        guard estimates.count == count, predicted.count == specification.observed.count, residuals.count == predicted.count,
              estimates.allSatisfy(\.isFinite), predicted.allSatisfy(\.isFinite), residuals.allSatisfy(\.isFinite),
              sumSquaredErrors.isFinite, sumSquaredErrors >= 0, rSquared?.isFinite != false,
              rSquared.map({ $0 <= 1 + 1e-12 }) != false,
              residualStandardError.map({ $0.isFinite && $0 >= 0 }) != false,
              errors.count == count, errors.allSatisfy({ $0.map { $0.isFinite && $0 >= 0 } ?? true }),
              rank.map({ (0...count).contains($0) }) != false, iterations >= 0, !method.isEmpty else {
            throw MathError.domain("A regression backend returned invalid dimensions, coefficients or diagnostics")
        }
        if specification.design == nil, errors.contains(where: { $0 != nil }) {
            throw MathError.domain("A nonlinear fit cannot claim ordinary-least-squares coefficient standard errors")
        }
        if specification.observed.count <= count, residualStandardError != nil || errors.contains(where: { $0 != nil }) {
            throw MathError.domain("Parameter uncertainty requires positive residual degrees of freedom")
        }
        if rank != count, errors.contains(where: { $0 != nil }) {
            throw MathError.domain("Coefficient standard errors require a full-rank design")
        }
        self.specification = specification; self.estimates = estimates; self.predicted = predicted; self.residuals = residuals
        self.sumSquaredErrors = sumSquaredErrors; self.rSquared = rSquared; self.residualStandardError = residualStandardError
        self.standardErrors = errors; self.rank = rank; self.iterations = iterations; self.converged = converged
        self.method = method; self.notes = notes
    }
    public func parameterBindings() throws -> [String: MathValue] {
        guard converged else { throw MathError.nonConvergence("The regression did not converge; candidate coefficients were not published") }
        guard rank == specification.parameterNames.count else { throw MathError.domain("The fitted parameters are rank deficient or locally unidentifiable; coefficients were not published") }
        var values: [String: MathValue] = [:]
        for index in estimates.indices { values[specification.parameterNames[index]] = .regressionParameter(try MathRegressionParameter(fit: self, index: index)) }
        return values
    }
    public var description: String {
        let parameters = zip(specification.parameterNames, estimates).map { "\($0) = \($1)" }.joined(separator: ", ")
        let status = isPublishable ? (specification.design == nil ? "local fit" : "linear fit") : "unpublished candidate"
        return "\(parameters); SSE = \(sumSquaredErrors); \(status)"
    }
    private enum CodingKeys: String, CodingKey { case specification, estimates, predicted, residuals, sumSquaredErrors, rSquared, residualStandardError, standardErrors, rank, iterations, converged, method, notes }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(specification: c.decode(MathRegressionSpecification.self, forKey: .specification),
                      estimates: c.decode([Double].self, forKey: .estimates), predicted: c.decode([Double].self, forKey: .predicted),
                      residuals: c.decode([Double].self, forKey: .residuals), sumSquaredErrors: c.decode(Double.self, forKey: .sumSquaredErrors),
                      rSquared: c.decodeIfPresent(Double.self, forKey: .rSquared), residualStandardError: c.decodeIfPresent(Double.self, forKey: .residualStandardError),
                      standardErrors: c.decodeIfPresent([Double?].self, forKey: .standardErrors) ?? [], rank: c.decodeIfPresent(Int.self, forKey: .rank),
                      iterations: c.decode(Int.self, forKey: .iterations), converged: c.decode(Bool.self, forKey: .converged),
                      method: c.decode(String.self, forKey: .method), notes: c.decodeIfPresent([String].self, forKey: .notes) ?? [])
    }
}

/// A scalar estimate retaining the actual observations/design that produced it.
/// Statistical backends must recompute from this source before coefficient
/// inference; a cached estimate or standard error is not sufficient evidence.
public struct MathRegressionParameter: Codable, Sendable, Equatable, CustomStringConvertible {
    public let fit: MathRegressionFit
    public let index: Int
    public var name: String { fit.specification.parameterNames[index] }
    public var estimate: Double { fit.estimates[index] }
    public var standardError: Double? { fit.standardErrors[index] }
    public var sampleCount: Int { fit.sampleCount }
    public var degreesOfFreedom: Int { fit.degreesOfFreedom }
    public var hasOLSProvenance: Bool { fit.specification.design != nil && fit.isPublishable }
    public init(fit: MathRegressionFit, index: Int) throws {
        guard fit.isPublishable, fit.estimates.indices.contains(index) else { throw MathError.domain("A regression parameter must refer to an identified, converged fit and a valid parameter index") }
        self.fit = fit; self.index = index
    }
    public var description: String { String(estimate) }
    private enum CodingKeys: String, CodingKey { case fit, index }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(fit: c.decode(MathRegressionFit.self, forKey: .fit), index: c.decode(Int.self, forKey: .index))
    }
}

public typealias RegressionPredictor = @Sendable ([Double]) throws -> [Double]
public typealias RegressionBackend = @Sendable (MathRegressionSpecification, RegressionPredictor) throws -> MathRegressionFit
