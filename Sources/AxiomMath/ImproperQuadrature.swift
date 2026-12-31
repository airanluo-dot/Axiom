import Foundation

public struct ImproperIntegralOptions: Codable, Sendable, Equatable {
    public var absoluteTolerance: Double
    public var relativeTolerance: Double
    public var maximumRefinements: Int
    public var maximumEvaluations: Int
    public var initialScale: Double
    public var useExtrapolation: Bool

    public init(absoluteTolerance: Double = 1e-9, relativeTolerance: Double = 1e-9, maximumRefinements: Int = 48,
                maximumEvaluations: Int = 250_000, initialScale: Double = 1, useExtrapolation: Bool = true) {
        self.absoluteTolerance = absoluteTolerance; self.relativeTolerance = relativeTolerance
        self.maximumRefinements = maximumRefinements; self.maximumEvaluations = maximumEvaluations
        self.initialScale = initialScale; self.useExtrapolation = useExtrapolation
    }

    func validate() throws {
        guard absoluteTolerance.isFinite, absoluteTolerance > 0, relativeTolerance.isFinite, relativeTolerance >= 0,
              (8...256).contains(maximumRefinements), (1...2_000_000).contains(maximumEvaluations), initialScale.isFinite, initialScale > 0 else {
            throw MathError.domain("Improper quadrature requires positive finite absolute tolerance, nonnegative finite relative tolerance, refinements 8...256, evaluations 1...2000000, and positive finite initialScale")
        }
    }
}

public enum ImproperIntegralStatus: String, Codable, Sendable {
    case converged, maximumRefinements, evaluationBudgetExhausted, roundoffLimited, undefinedIntegrand, unresolved
}

public struct IntegralRefinement: Codable, Sendable, Equatable {
    public let iteration: Int
    /// The last sampled finite boundary in the original coordinate system.
    public let cutoff: Double?
    /// The integral over the actually included part, before any tail estimate.
    public let partialValue: Double
    public let tailEstimate: Double?
    public let estimatedError: Double?
}

public struct IntegralComponent: Codable, Sendable, Equatable {
    public let lower: CalculusEndpoint
    public let upper: CalculusEndpoint
    public let converged: Bool
    public let status: ImproperIntegralStatus
    /// Present only after this component meets its estimated error target.
    public let value: Double?
    public let estimatedError: Double?
    public let evaluations: Int
    public let refinements: [IntegralRefinement]
    public let method: String
    public let diagnostics: [String]
}

public struct ImproperIntegralResult: Codable, Sendable, Equatable {
    public let lower: CalculusEndpoint
    public let upper: CalculusEndpoint
    /// No total is published if any independent component remains unresolved.
    public let value: Double?
    public let estimatedError: Double?
    public let converged: Bool
    public let status: ImproperIntegralStatus
    public let evaluations: Int
    public let components: [IntegralComponent]
    public let method: String
    public let isProven: Bool
    public let diagnostics: [String]
}

private enum ImproperQuadratureStop: Error {
    case budget, roundoff(String), undefined(Double, String)
}

private final class ImproperEvaluationBudget {
    let maximum: Int
    var count = 0
    init(_ maximum: Int) { self.maximum = maximum }
    func evaluate(_ x: Double, function: (Double) throws -> Double) throws -> Double {
        try Task.checkCancellation()
        guard x.isFinite else { throw ImproperQuadratureStop.roundoff("A transformed coordinate exceeds the finite binary64 range") }
        guard count < maximum else { throw ImproperQuadratureStop.budget }
        count += 1
        do {
            let value = try function(x)
            guard value.isFinite else { throw ImproperQuadratureStop.undefined(x, "A sampled integrand value is nonfinite") }
            return value
        } catch is CancellationError { throw CancellationError() }
        catch let stop as ImproperQuadratureStop { throw stop }
        catch { throw ImproperQuadratureStop.undefined(x, error.localizedDescription) }
    }
}

/// Endpoint distances use x=a+L*t²; infinite tails use
/// x=c±L*(1-t)/t, t∈(0,1]. Every finite transformed shell uses the SAME
/// adaptive Simpson implementation as ordinary expression integration.
///
/// The bounded tail estimate is a guarded Aitken/geometric extrapolation of
/// decreasing same-sign shell integrals, never an assertion of convergence of
/// arbitrary functions. Opposite infinite tails and sides of a singularity are
/// checked separately: a Cauchy principal value is not returned as an ordinary
/// improper integral. References and numerical limitations:
/// https://docs.scipy.org/doc/scipy/reference/generated/scipy.integrate.quad.html
/// https://dlmf.nist.gov/3.5.ii and https://dlmf.nist.gov/3.9.iii
public enum ImproperQuadrature {
    public static func integrate(lower: CalculusEndpoint, upper: CalculusEndpoint, breakpoints: [Double] = [],
                                 options: ImproperIntegralOptions = .init(), function: (Double) throws -> Double) throws -> ImproperIntegralResult {
        try lower.validate(); try upper.validate(); try options.validate(); try Task.checkCancellation()
        guard breakpoints.count <= 128, breakpoints.allSatisfy(\.isFinite) else { throw MathError.domain("At most 128 finite interior breakpoints are supported") }
        let reversed = ordered(upper, before: lower), first = reversed ? upper : lower, last = reversed ? lower : upper
        if first == last {
            guard first.finiteValue != nil, breakpoints.isEmpty else { throw MathError.domain("Equal infinite bounds do not define a zero-length finite integral") }
            return ImproperIntegralResult(lower: lower, upper: upper, value: 0, estimatedError: 0, converged: true, status: .converged,
                evaluations: 0, components: [], method: "zero-length finite interval", isProven: true, diagnostics: [])
        }
        guard first != .positiveInfinity, last != .negativeInfinity,
              breakpoints.allSatisfy({ ordered(first, before: .finite($0)) && ordered(.finite($0), before: last) }) else {
            throw MathError.domain("Breakpoints must lie strictly inside the ordered integration interval")
        }
        var points = Array(Set(breakpoints)).sorted().map(CalculusEndpoint.finite)
        if first == .negativeInfinity, last == .positiveInfinity, points.isEmpty { points = [.finite(0)] }
        let partitions = [first] + points + [last]
        let budget = ImproperEvaluationBudget(options.maximumEvaluations)
        // Two endpoint/tail components per partition, with additional room for
        // a finite anchor interval. Absolute budgets remain valid after large
        // positive and negative component values cancel in the final sum.
        let absoluteBudget = options.absoluteTolerance / Double(4 * (partitions.count - 1))
        guard absoluteBudget > 0 else { throw MathError.domain("The requested absolute tolerance underflows the component error budget") }
        var components: [IntegralComponent] = []
        var diagnostics = [
            "Error and tail values are numerical estimates, not rigorous global bounds or a proof of convergence.",
            "Undetected remote mass, narrow features or oscillations can invalidate finite-sampling estimates; supply known interior breakpoints.",
            "All one-sided components must converge independently. Opposite divergent parts are never canceled to report a Cauchy principal value."
        ]

        func failure(lower: CalculusEndpoint, upper: CalculusEndpoint, initialCount: Int, error: Error, method: String, refinements: [IntegralRefinement] = []) -> IntegralComponent {
            let status: ImproperIntegralStatus, message: String
            switch error {
            case ImproperQuadratureStop.budget: status = .evaluationBudgetExhausted; message = "The shared evaluation budget was exhausted; no convergence conclusion follows."
            case ImproperQuadratureStop.roundoff(let detail): status = .roundoffLimited; message = detail
            case ImproperQuadratureStop.undefined(let x, let detail): status = .undefinedIntegrand; message = "At x=\(x): \(detail). A known interior singularity must be supplied as a breakpoint."
            default: status = .unresolved; message = error.localizedDescription
            }
            return IntegralComponent(lower: lower, upper: upper, converged: false, status: status, value: nil, estimatedError: nil,
                evaluations: budget.count - initialCount, refinements: refinements, method: method,
                diagnostics: [message, "This stopping condition does not by itself establish that the integral diverges."])
        }

        func openComponent(endpoint: Double?, interior: Double, direction: Double, scale: Double, priorEvaluations: Int = 0) throws -> IntegralComponent {
            let infinite = endpoint == nil
            let bounds: (CalculusEndpoint, CalculusEndpoint)
            if let endpoint { bounds = (.finite(min(endpoint, interior)), .finite(max(endpoint, interior))) }
            else { bounds = direction > 0 ? (.finite(interior), .positiveInfinity) : (.negativeInfinity, .finite(interior)) }
            let method = infinite ? "reciprocal tail mapping with independent finite Simpson shells" : "squared endpoint-distance mapping with independent finite Simpson shells"
            let initialCount = budget.count - priorEvaluations
            var refinements: [IntegralRefinement] = [], shellValues: [Double] = [], shellErrors: [Double] = []
            var upperT = 1.0, partial = 0.0, compensation = 0.0, accumulatedError = 0.0
            var previousEstimate: Double?, stableExtrapolations = 0, smallShells = 0
            func coordinate(_ t: Double) throws -> Double {
                let x: Double
                if let endpoint {
                    let distance = (scale * t) * t
                    x = endpoint + direction * distance
                    guard distance > 0, x != endpoint else { throw ImproperQuadratureStop.roundoff("A transformed endpoint distance is smaller than representable binary64 spacing; the omitted tail has not been resolved") }
                } else { x = interior + direction * (scale * ((1 - t) / t)) }
                guard x.isFinite else { throw ImproperQuadratureStop.roundoff("An infinite-tail coordinate exceeds binary64 range before the tail estimate meets tolerance") }
                return x
            }
            do {
                for iteration in 0..<options.maximumRefinements {
                    try Task.checkCancellation()
                    let lowerT = upperT / 2
                    let relativeBudget = options.relativeTolerance * abs(partial) / Double(16 * options.maximumRefinements)
                    let localTolerance = max(absoluteBudget / Double(4 * options.maximumRefinements), relativeBudget.isFinite ? relativeBudget : 0)
                    guard localTolerance > 0 else { throw ImproperQuadratureStop.roundoff("The local quadrature tolerance underflows binary64") }
                    let shell = try NumericalQuadrature.integrate(lower: lowerT, upper: upperT, tolerance: localTolerance) { t in
                        let x = try coordinate(t), value = try budget.evaluate(x, function: function)
                        let factors = infinite ? [value, scale, 1 / t, 1 / t] : [value, 2, scale, t]
                        return try finiteProduct(factors)
                    }
                    let increment = shell.value - compensation, total = partial + increment
                    compensation = (total - partial) - increment; partial = total
                    accumulatedError += shell.estimatedError ?? 0
                    guard partial.isFinite, accumulatedError.isFinite else { throw ImproperQuadratureStop.roundoff("The partial integral or accumulated numerical error exceeds binary64 range") }
                    shellValues.append(shell.value); shellErrors.append(shell.estimatedError ?? 0)
                    let target = tolerance(absolute: absoluteBudget, relative: options.relativeTolerance, value: partial)
                    smallShells = abs(shell.value) <= target / 64 ? smallShells + 1 : 0
                    var estimate: Double?, tailEstimate: Double?, estimatedError: Double?

                    // Require several small shells. A single vanishing shell
                    // can be an oscillatory alias or a region preceding mass.
                    if smallShells >= 4 {
                        let recent = shellValues.suffix(4).map(abs).max() ?? 0
                        let error = accumulatedError + 8 * recent
                        if error.isFinite { estimate = partial; tailEstimate = 0; estimatedError = error }
                    }

                    if options.useExtrapolation, shellValues.count >= 4 {
                        let count = shellValues.count
                        let a = shellValues[count - 4], b = shellValues[count - 3], c = shellValues[count - 2], d = shellValues[count - 1]
                        if a != 0, b != 0, c != 0, d != 0, a.sign == b.sign, b.sign == c.sign, c.sign == d.sign {
                            let q0 = b / a, q1 = c / b, q2 = d / c
                            if q0 > 0, q1 > 0, q2 > 0, q0 < 0.995, q1 < 0.995, q2 < 0.995 {
                                let denominator = 1 - q2, tail = d * (q2 / denominator), candidate = partial + tail
                                let variation = abs(q2 - q1) + abs(q1 - q0)
                                let sensitivity = abs(d) * variation / (denominator * denominator)
                                let propagated = (shellErrors[count - 1] + q2 * shellErrors[count - 2]) / (denominator * denominator)
                                let change = previousEstimate.map { 4 * abs(candidate - $0) } ?? .infinity
                                let rounding = 64 * Double.ulpOfOne * max(abs(partial), abs(tail))
                                let error = accumulatedError + max(sensitivity, change, propagated, rounding)
                                if candidate.isFinite, tail.isFinite, error.isFinite {
                                    if estimatedError == nil || error < estimatedError! { estimate = candidate; tailEstimate = tail; estimatedError = error }
                                }
                                previousEstimate = candidate.isFinite ? candidate : nil
                            } else { previousEstimate = nil }
                        } else { previousEstimate = nil }
                    }
                    let cutoff = try coordinate(lowerT)
                    refinements.append(.init(iteration: iteration, cutoff: cutoff, partialValue: partial, tailEstimate: tailEstimate, estimatedError: estimatedError))
                    if let estimate, let estimatedError, estimatedError <= tolerance(absolute: absoluteBudget, relative: options.relativeTolerance, value: estimate) {
                        stableExtrapolations += 1
                        if iteration >= 7, stableExtrapolations >= 3 {
                            return IntegralComponent(lower: bounds.0, upper: bounds.1, converged: true, status: .converged,
                                value: estimate, estimatedError: estimatedError, evaluations: budget.count - initialCount, refinements: refinements, method: method,
                                diagnostics: ["Consecutive truncations satisfy the estimated tolerance. The finite tail extrapolation is not a global convergence proof."])
                        }
                    } else { stableExtrapolations = 0 }
                    upperT = lowerT
                }
                return IntegralComponent(lower: bounds.0, upper: bounds.1, converged: false, status: .maximumRefinements,
                    value: nil, estimatedError: refinements.last?.estimatedError, evaluations: budget.count - initialCount,
                    refinements: refinements, method: method,
                    diagnostics: ["The independent tail estimate did not meet tolerance within maximumRefinements. The integral may converge slowly, diverge, or remain numerically unresolved; none of these alternatives is asserted."])
            } catch is CancellationError { throw CancellationError() }
            catch { return failure(lower: bounds.0, upper: bounds.1, initialCount: initialCount, error: error, method: method, refinements: refinements) }
        }

        func finiteComponent(_ a: Double, _ b: Double) throws -> [IntegralComponent] {
            let initialCount = budget.count
            let method = "shared finite adaptive Simpson with independent initial grids"
            guard a < b, (b - a).isFinite else {
                return [failure(lower: .finite(a), upper: .finite(b), initialCount: initialCount,
                    error: ImproperQuadratureStop.roundoff("The finite interval width exceeds binary64 range; supply interior breakpoints"), method: method)]
            }
            do {
                func defined(_ x: Double) throws -> Bool {
                    do { _ = try budget.evaluate(x, function: function); return true }
                    catch ImproperQuadratureStop.undefined { return false }
                }
                let firstDefined = try defined(a), lastDefined = try defined(b)
                if firstDefined, lastDefined {
                    let value = try NumericalQuadrature.integrate(lower: a, upper: b, tolerance: absoluteBudget) { try budget.evaluate($0, function: function) }
                    return [IntegralComponent(lower: .finite(a), upper: .finite(b), converged: true, status: .converged,
                        value: value.value, estimatedError: value.estimatedError, evaluations: budget.count - initialCount,
                        refinements: [.init(iteration: 0, cutoff: b, partialValue: value.value, tailEstimate: 0, estimatedError: value.estimatedError)],
                        method: method, diagnostics: ["Finite quadrature error is an estimator; unobserved singularities or narrow features are not excluded."])]
                }
                // Attribute the actual endpoint probes to the first open
                // component. They are omitted from quadrature, never replaced
                // by guessed finite endpoint values.
                let probeEvaluations = budget.count - initialCount
                if !firstDefined, !lastDefined {
                    let middle = a + (b - a) / 2
                    guard middle > a, middle < b else { throw ImproperQuadratureStop.roundoff("There is no representable interior split between the singular endpoints") }
                    let left = try openComponent(endpoint: a, interior: middle, direction: 1, scale: middle - a, priorEvaluations: probeEvaluations)
                    let right = try openComponent(endpoint: b, interior: middle, direction: -1, scale: b - middle)
                    return [left, right]
                }
                let endpoint = firstDefined ? b : a, interior = firstDefined ? a : b
                let open = try openComponent(endpoint: endpoint, interior: interior, direction: firstDefined ? -1 : 1, scale: b - a, priorEvaluations: probeEvaluations)
                return [open]
            } catch is CancellationError { throw CancellationError() }
            catch { return [failure(lower: .finite(a), upper: .finite(b), initialCount: initialCount, error: error, method: method)] }
        }

        for index in 0..<(partitions.count - 1) {
            try Task.checkCancellation()
            let a = partitions[index], b = partitions[index + 1]
            switch (a, b) {
            case (.finite(let first), .finite(let last)): components += try finiteComponent(first, last)
            case (.finite(let bound), .positiveInfinity), (.negativeInfinity, .finite(let bound)):
                let direction = a == .negativeInfinity ? -1.0 : 1.0
                let scale = max(options.initialScale, bound.ulp * 32)
                let anchor = bound + direction * scale
                guard anchor.isFinite, anchor != bound else {
                    components.append(failure(lower: a, upper: b, initialCount: budget.count,
                        error: ImproperQuadratureStop.roundoff("No distinct finite tail anchor can be represented beyond this bound"), method: "reciprocal infinite-tail mapping"))
                    continue
                }
                if direction < 0 { components.append(try openComponent(endpoint: nil, interior: anchor, direction: direction, scale: scale)) }
                components += try finiteComponent(min(bound, anchor), max(bound, anchor))
                if direction > 0 { components.append(try openComponent(endpoint: nil, interior: anchor, direction: direction, scale: scale)) }
            default: throw MathError.domain("The endpoint partition does not define an ordered real interval")
            }
        }
        if reversed { diagnostics.append("Bounds were reversed; components describe ascending intervals and the total has its sign reversed.") }
        let failed = components.first { !$0.converged }
        var value: Double?, error: Double?, status = failed?.status ?? .converged
        if failed == nil {
            let values = components.compactMap(\.value), scale = values.map(abs).max() ?? 0
            let normalized = scale == 0 ? 0 : values.reduce(0) { $0 + $1 / scale }
            let total = normalized * scale, combinedError = components.reduce(0) { $0 + ($1.estimatedError ?? 0) }
            if total.isFinite, combinedError.isFinite, combinedError <= tolerance(absolute: options.absoluteTolerance, relative: options.relativeTolerance, value: total) {
                value = reversed ? -total : total; error = combinedError
            } else {
                status = .unresolved
                diagnostics.append("Component values could not be combined within the requested global error target or binary64 range.")
            }
        } else { diagnostics.append("At least one independent one-sided component is unresolved. No complete integral value is returned.") }
        return ImproperIntegralResult(lower: lower, upper: upper, value: value, estimatedError: error, converged: status == .converged,
            status: status, evaluations: budget.count, components: components,
            method: "independent component quadrature with finite-domain transformations and explicit tail estimates", isProven: false, diagnostics: diagnostics)
    }

    private static func ordered(_ a: CalculusEndpoint, before b: CalculusEndpoint) -> Bool {
        switch (a, b) {
        case (.negativeInfinity, .negativeInfinity), (.positiveInfinity, .positiveInfinity): return false
        case (.negativeInfinity, _), (_, .positiveInfinity): return true
        case (.positiveInfinity, _), (_, .negativeInfinity): return false
        case (.finite(let x), .finite(let y)): return x < y
        }
    }

    private static func tolerance(absolute: Double, relative: Double, value: Double) -> Double {
        let product = relative * abs(value)
        return max(absolute, product.isFinite ? product : Double.greatestFiniteMagnitude)
    }

    /// Exponent accumulation avoids an overflowing Jacobian when the weighted
    /// integrand itself remains representable. Inputs must already be finite.
    private static func finiteProduct(_ factors: [Double]) throws -> Double {
        if factors.contains(0) { return 0 }
        var exponent = 0, significand = 1.0, negative = false
        for factor in factors {
            guard factor.isFinite else { throw ImproperQuadratureStop.roundoff("The transformed integrand contains an unrepresentable factor") }
            negative = negative != (factor.sign == .minus)
            exponent += factor.exponent; significand *= abs(factor.significand)
            if significand >= 2 { significand /= 2; exponent += 1 }
        }
        let result = Double(sign: negative ? .minus : .plus, exponent: exponent, significand: significand)
        guard result.isFinite else { throw ImproperQuadratureStop.roundoff("The weighted transformed integrand exceeds binary64 range") }
        return result
    }
}

extension MathEngine {
    public func integrateImproperly(_ source: String, variable rawVariable: String = "x", lower: CalculusEndpoint, upper: CalculusEndpoint,
                                   breakpoints: [Double] = [], options: ImproperIntegralOptions = .init()) throws -> ImproperIntegralResult {
        let variable = Self.canonicalIdentifier(rawVariable), expression = try parse(source)
        let sample = integrationSampler(expression, variable: variable)
        return try ImproperQuadrature.integrate(lower: lower, upper: upper, breakpoints: breakpoints, options: options) { x in
            try sample(x).requireReal()
        }
    }
}
