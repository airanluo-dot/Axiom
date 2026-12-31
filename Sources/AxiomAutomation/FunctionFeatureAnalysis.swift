import Foundation
import AxiomMath

public struct FunctionFeaturePoint: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, Hashable { case zero, verticalIntercept, localMinimum, localMaximum, stationaryInflection, stationary, boundaryCandidate, intersection }
    public let x: Double
    public let y: Double
    public let kind: Kind
    public let isProven: Bool
    public let method: String
    public let exactX: String?
    public let exactY: String?
    public let locationIsApproximate: Bool
    /// The first nonzero derivative order, present only when established.
    public internal(set) var contactOrder: Int?

    public init(x: Double, y: Double, kind: Kind, isProven: Bool, method: String,
                exactX: String? = nil, exactY: String? = nil, locationIsApproximate: Bool = true) {
        self.x = x; self.y = y; self.kind = kind; self.isProven = isProven; self.method = method
        self.exactX = exactX; self.exactY = exactY; self.locationIsApproximate = locationIsApproximate
    }
}

public struct FunctionComparison: Codable, Sendable, Equatable {
    public let expression: String
    public let solution: EquationSolution?
    public let points: [FunctionFeaturePoint]
    public let diagnostic: String?
}

public struct FunctionFeatureAnalysis: Codable, Sendable, Equatable {
    /// Set when the caller selected a workspace block, absent for direct expressions.
    public internal(set) var selection: WorkspaceFeatureSelection?
    public let expression: String
    public let variable: String
    public let classification: String
    public let freeSymbols: [String]
    /// Names requiring bindings before this is a numerical function.
    public internal(set) var unboundSymbols: [String]?
    public let searchInterval: [Double]
    public let domainConditions: [String]
    public let domainConditionsComplete: Bool
    public let domain: ExpressionDomainAnalysis
    public let rational: RationalGraphAnalysis?
    public internal(set) var elementary: ElementaryGraphAnalysis?
    public let zeros: EquationSolution?
    public let zerosDiagnostic: String?
    public let derivative: String?
    public let derivativeDiagnostic: String?
    public let stationaryCandidates: EquationSolution?
    public let keyPoints: [FunctionFeaturePoint]
    public let excludedCandidates: [Double]
    public let comparisons: [FunctionComparison]
    public let notes: [String]
}

/// Key points use original formulas independently of display pixels. Algebraic
/// proof, finite evidence, and completeness are separate pieces of information.
public enum FunctionFeatureAnalyzer {
    public static func analyze(_ source: String, engine originalEngine: MathEngine, variable rawVariable: String = "x",
        interval: ClosedRange<Double> = -10...10, comparisons: [String] = [], maximumPoints: Int = 256) throws -> FunctionFeatureAnalysis {
        let variable = try MathEngine.validatedIdentifier(rawVariable)
        guard interval.lowerBound.isFinite, interval.upperBound.isFinite, interval.lowerBound < interval.upperBound,
              (interval.upperBound - interval.lowerBound).isFinite, comparisons.count <= WorkspaceFeatureSelection.comparisonLimit, (1...4096).contains(maximumPoints) else {
            throw AutomationError.invalidArgument("Feature analysis needs a finite increasing interval, at most 32 comparisons, and 1...4096 points")
        }
        var engine = originalEngine
        engine.removeVariable(name: variable)
        let body = try functionBody(source, variable: variable)
        let expression = try engine.parse(body)
        let domain = try engine.inspectRealDomain(body)
        let rational = try engine.analyzeRationalGraph(body, variable: variable, interval: interval)
        let elementary = try engine.elementaryGraph(expression, variable: variable, interval: interval, maximumPoints: maximumPoints)
        var zeros: EquationSolution?, zerosDiagnostic: String?, derivative: MathExpression?, derivativeDiagnostic: String?
        var stationary: EquationSolution?, points: [FunctionFeaturePoint] = [], notes = domain.diagnostics
        func recoverable(_ error: Error) throws -> String {
            if error is CancellationError { throw CancellationError() }
            if case MathError.resourceLimit = error { throw error }
            return error.localizedDescription
        }
        func append(_ point: FunctionFeaturePoint) throws {
            guard points.count < maximumPoints else { throw MathError.resourceLimit("Automatic key points exceed the requested budget; narrow the search interval or raise maximumPoints") }
            points.append(point)
        }
        if rational?.domainIsEmpty != true {
            func enumerated(_ locations: [ElementaryGraphAnalysis.Point], method: String) -> EquationSolution {
                var result = EquationSolution(status: locations.isEmpty ? .none : .finite,
                    roots: locations.map(\.x), exactRoots: locations.map(\.exactX),
                    excludedPoints: elementary?.verticalAsymptotes.map(\.x) ?? [],
                    method: method, notes: ["Enumeration is restricted to the requested closed interval."], isComplete: true)
                result.exactExcludedPoints = elementary?.verticalAsymptotes.map(\.exactX)
                return result
            }
            if let elementary {
                for point in elementary.points {
                    let kind: FunctionFeaturePoint.Kind
                    switch point.kind {
                    case .zero: kind = .zero
                    case .minimum: kind = .localMinimum
                    case .maximum: kind = .localMaximum
                    }
                    var result = FunctionFeaturePoint(x: point.x, y: point.y, kind: kind, isProven: true,
                        method: point.method, exactX: point.exactX, exactY: point.exactY,
                        locationIsApproximate: point.approximateLocation)
                    if point.stationary { result.contactOrder = 2 }
                    try append(result)
                }
                if elementary.zerosEnumerated {
                    zeros = enumerated(elementary.points.filter { $0.kind == .zero },
                        method: "Exact zero set of a standard function with an affine argument.")
                }
                if elementary.stationaryPointsEnumerated {
                    stationary = enumerated(elementary.points.filter(\.stationary),
                        method: "The affine argument has nonzero slope. The outer derivative determines all stationary points in this interval.")
                }
            }
            if zeros == nil {
                do {
                    let solved = try engine.solve("(\(body))=0", variable: variable, interval: interval)
                    zeros = solved
                    let exact = try exactRootValues(solved, engine: engine)
                    var verifiedExactProjections = [Double: Int]()
                    for root in exact {
                        let value = try engine.evaluate(expression, bindings: [variable: .exact(root)])
                        guard case .exact(let result) = value, result.isZero else { continue }
                        verifiedExactProjections[try root.binary64(), default: 0] += 1
                        if let point = try exactPoint(root, value: result, kind: .zero,
                            method: "Exact substitution verifies the original expression; the displayed binary64 coordinate may differ from this exact input.") { try append(point) }
                    }
                    for x in solved.roots {
                        // Match each exact result once. Distinct algebraic roots
                        // can round onto the same coordinate as a rational root.
                        if let count = verifiedExactProjections[x], count > 0 {
                            verifiedExactProjections[x] = count - 1
                            continue
                        }
                        try Task.checkCancellation()
                        let y = try engine.evaluateReal(expression, variables: [variable: x])
                        let isExact = try verifiedExactProjections[x] == nil && exactZero(expression, x: x, variable: variable, engine: engine)
                        try append(.init(x: x, y: y, kind: .zero, isProven: isExact,
                            method: isExact ? "Exact substitution verifies this real zero in the original expression." : "The shared solver verified this numeric root against the original expression; completeness is reported separately.",
                            exactX: isExact ? try Rational(exactBinary64: x).description : nil, exactY: isExact ? "0" : nil,
                            locationIsApproximate: !isExact))
                    }
                } catch { zerosDiagnostic = try recoverable(error) }
            }
            var locatedAllContacts = elementary?.stationaryPointsEnumerated == true
            var contactLocations = [Double: Int]()
            if rational != nil {
                do {
                    let verified = try engine.rationalGraphContacts(expression, variable: variable, interval: interval)
                    locatedAllContacts = verified.allFactorsLocated
                    for contact in verified.contacts {
                        let kind: FunctionFeaturePoint.Kind = contact.order.isMultiple(of: 2)
                            ? (contact.increasingOnRight ? .localMinimum : .localMaximum)
                            : .stationaryInflection
                        var point = FunctionFeaturePoint(x: contact.x, y: contact.y, kind: kind, isProven: true,
                            method: "The original domain includes this exact coordinate. The derivative numerator vanishes to order \(contact.order - 1). The first nonzero derivative has order \(contact.order) and is \(contact.increasingOnRight ? "positive" : "negative").",
                            exactX: contact.exactX, exactY: contact.exactY,
                            locationIsApproximate: contact.locationIsApproximate)
                        point.contactOrder = contact.order
                        try append(point)
                        contactLocations[contact.x, default: 0] += 1
                    }
                } catch { notes.append(try recoverable(error)) }
            }
            do {
                let derived = try engine.derivative(expression, variable: variable)
                derivative = derived
                if stationary == nil {
                    stationary = try engine.solve("(\(derived))=0", variable: variable, interval: interval)
                }
                if !locatedAllContacts {
                    for x in stationary?.roots ?? [] {
                        try Task.checkCancellation()
                        if let count = contactLocations[x], count > 0 {
                            contactLocations[x] = count - 1
                            continue
                        }
                        // A rounded candidate alone cannot distinguish a pole,
                        // hole or another root at the same display position.
                        if rational?.excludedPoints?.roots.contains(x) == true {
                            notes.append("An unresolved stationary projection coincides with an original exclusion. No finite feature was inferred there.")
                            continue
                        }
                        if let point = try classify(x: x, expression: expression, derivative: derived, engine: engine,
                            variable: variable, interval: interval, rational: rational != nil, boundary: false) { try append(point) }
                    }
                }
            } catch { derivativeDiagnostic = try recoverable(error) }
            var boundaryCandidates: [Double] = []
            // A rational expression is smooth throughout its original domain.
            // Solving its denominators again and evaluating at rounded roots
            // would turn excluded points into fictitious finite extrema.
            let boundaries = rational == nil && elementary == nil ? (domain.boundaryCandidates ?? []) : []
            for boundary in boundaries.prefix(64) {
                try Task.checkCancellation()
                do {
                    let roots = try engine.solve("(\(boundary.expression))=0", variable: variable, interval: interval).roots
                    for x in roots {
                        if try branchMayBeActive(boundary.when, at: x, variable: variable, interval: interval, engine: engine) { boundaryCandidates.append(x) }
                    }
                }
                catch { notes.append(try recoverable(error)) }
            }
            if boundaries.count > 64 { notes.append("Only the first 64 structural boundary expressions were searched; boundary enumeration is incomplete.") }
            for x in boundaryCandidates.sorted() {
                if points.contains(where: { $0.kind != .zero && abs($0.x - x) <= 1e-10 * max(1, abs(x)) }) { continue }
                if let point = try classify(x: x, expression: expression, derivative: derivative, engine: engine,
                    variable: variable, interval: interval, rational: false, boundary: true) { try append(point) }
            }
            if interval.contains(0) {
                do {
                    let exactValue = try engine.evaluate(expression, bindings: [variable: .integer(0)])
                    let method = "Evaluate the original expression at zero; no point is produced outside its domain."
                    if case .exact(let value) = exactValue {
                        if let point = try exactPoint(0, value: value, kind: .verticalIntercept, method: method) { try append(point) }
                    } else if let value = exactValue.realValue, value.isFinite {
                        try append(.init(x: 0, y: value, kind: .verticalIntercept, isProven: false, method: method, exactX: "0"))
                    }
                } catch { _ = try recoverable(error) }
            }
        } else {
            zeros = .init(status: .none, roots: [], method: "exact original-domain analysis", notes: ["The original expression is undefined for every real input."], isComplete: true)
        }
        var intersections: [FunctionComparison] = []
        for other in comparisons {
            try Task.checkCancellation()
            do {
                let otherBody = try functionBody(other, variable: variable), otherAST = try engine.parse(otherBody)
                let solved = try engine.solve("(\(body))=(\(otherBody))", variable: variable, interval: interval)
                let exact = try exactRootValues(solved, engine: engine)
                var found: [FunctionFeaturePoint] = []
                var verifiedExactProjections = [Double: Int]()
                for root in exact {
                    let first = try engine.evaluate(expression, bindings: [variable: .exact(root)])
                    let second = try engine.evaluate(otherAST, bindings: [variable: .exact(root)])
                    guard case .exact(let value) = first, case .exact(let otherValue) = second, value == otherValue else { continue }
                    verifiedExactProjections[try root.binary64(), default: 0] += 1
                    if let point = try exactPoint(root, value: value, kind: .intersection,
                        method: "Exact substitution into both original functions proves this intersection; the numeric coordinates are display projections.") { found.append(point) }
                }
                for x in solved.roots {
                    // Match each exact result once. Distinct algebraic roots
                    // can round onto the same coordinate as a rational root.
                    if let count = verifiedExactProjections[x], count > 0 {
                        verifiedExactProjections[x] = count - 1
                        continue
                    }
                    try Task.checkCancellation()
                    let first = try engine.evaluateReal(expression, variables: [variable: x]), second = try engine.evaluateReal(otherAST, variables: [variable: x])
                    guard first.isFinite, second.isFinite, abs(first - second) <= 1e-7 * max(1, abs(first), abs(second)) else {
                        throw MathError.nonConvergence("An intersection candidate failed original-equation verification")
                    }
                    found.append(.init(x: x, y: first, kind: .intersection,
                        isProven: try verifiedExactProjections[x] == nil && exactZero(.binary("-", expression, otherAST), x: x, variable: variable, engine: engine),
                        method: "Both original functions were evaluated at the same root; identity, finite, none and undetermined remain separate solution statuses."))
                }
                guard found.count <= maximumPoints else { throw MathError.resourceLimit("An intersection result exceeds maximumPoints") }
                intersections.append(.init(expression: other, solution: solved, points: found, diagnostic: nil))
            } catch { intersections.append(.init(expression: other, solution: nil, points: [], diagnostic: try recoverable(error))) }
        }
        let conditions = rational?.domainConditions ?? domain.conditions.map { item in item.when.map { "When \($0): \(item.condition)" } ?? item.condition }
        notes += ["Numerical searches use the displayed interval and do not prove global completeness.",
            "isProven describes the stated local point rule, not exhaustive enumeration of all critical points or intersections."]
        if rational == nil && elementary == nil { notes.append("Real-elementary conditions retain branch guards; complex intermediates may extend the final real-valued domain. No complete domain proof is claimed.") }
        let freeSymbols = domain.freeSymbols ?? expression.symbols.sorted()
        let known = MathEngine.builtinConstantNames.union(engine.constants.keys.map(MathEngine.canonicalIdentifier))
        let missing = freeSymbols.filter { $0 != variable && !known.contains($0) }
        let classification = domain.freeSymbols != nil && missing.isEmpty
            ? (freeSymbols.contains(variable) ? "function" : "constant") : "unresolved"
        var report = FunctionFeatureAnalysis(expression: body, variable: variable, classification: classification,
            freeSymbols: freeSymbols, searchInterval: [interval.lowerBound, interval.upperBound], domainConditions: conditions,
            domainConditionsComplete: rational != nil || elementary != nil, domain: domain, rational: rational, zeros: zeros, zerosDiagnostic: zerosDiagnostic,
            derivative: derivative?.description, derivativeDiagnostic: derivativeDiagnostic, stationaryCandidates: stationary,
            keyPoints: points.sorted { $0.x == $1.x ? $0.kind.rawValue < $1.kind.rawValue : $0.x < $1.x },
            excludedCandidates: rational?.excludedPoints?.roots ?? elementary?.verticalAsymptotes.map(\.x) ?? [], comparisons: intersections, notes: Array(Set(notes)).sorted())
        report.elementary = elementary
        report.unboundSymbols = domain.freeSymbols == nil ? nil : missing
        return report
    }

    private static func exactRootValues(_ solution: EquationSolution, engine: MathEngine) throws -> [Rational] {
        var result: [Rational] = []
        for source in solution.exactRoots {
            try Task.checkCancellation()
            if case .exact(let root) = try engine.evaluate(source) { result.append(root) }
        }
        return result
    }

    private static func exactPoint(_ x: Rational, value y: Rational, kind: FunctionFeaturePoint.Kind, method: String) throws -> FunctionFeaturePoint? {
        let px = try x.binary64(), py = try y.binary64()
        guard px.isFinite, py.isFinite, px != 0 || x.isZero, py != 0 || y.isZero else { return nil }
        let projectedX = try Rational(exactBinary64: px), projectedY = try Rational(exactBinary64: py)
        return .init(x: px, y: py, kind: kind, isProven: true, method: method, exactX: x.description, exactY: y.description,
            locationIsApproximate: projectedX != x || projectedY != y)
    }

    /// A structural branch boundary is relevant only in the branch's local
    /// closure. Sampling this guard is evidence, not a proof of a singularity.
    private static func branchMayBeActive(_ source: String?, at x: Double, variable: String,
        interval: ClosedRange<Double>, engine: MathEngine) throws -> Bool {
        guard let source else { return true }
        let expression = try engine.parse(source)
        let h = min((interval.upperBound - interval.lowerBound) * 1e-7, max(1, abs(x)) * 1e-7)
        let probes = [x, x.nextDown, x.nextUp, x - h, x + h].filter { interval.contains($0) }
        for value in probes {
            do {
                if case .boolean(true) = try engine.evaluate(expression, bindings: [variable: .real(value)]) { return true }
            } catch is CancellationError { throw CancellationError() }
            catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
            catch { continue }
        }
        return false
    }

    static func functionBody(_ source: String, variable: String) throws -> String {
        if let relation = WorkspacePlotter.relation(source) {
            guard relation.op == "=" else { throw AutomationError.notSupported("Function key-point analysis requires a scalar function; an inequality is a region") }
            if relation.lhs == "y", variable != "y" { return relation.rhs }
            if relation.rhs == "y", variable != "y" { return relation.lhs }
            throw AutomationError.notSupported("This relation is implicit; no single dependent function has been established. Plot or solve the original relation")
        }
        return source
    }

    private static func exactZero(_ expression: MathExpression, x: Double, variable: String, engine: MathEngine) throws -> Bool {
        try Task.checkCancellation()
        let rational = try Rational(exactBinary64: x)
        do {
            let value = try engine.evaluate(expression, bindings: [variable: .exact(rational)])
            if case .exact(let result) = value { return result.isZero }
            return false
        } catch is CancellationError { throw CancellationError() }
        catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
        catch { return false }
    }

    private static func classify(x: Double, expression: MathExpression, derivative: MathExpression?, engine: MathEngine,
        variable: String, interval: ClosedRange<Double>, rational: Bool, boundary: Bool) throws -> FunctionFeaturePoint? {
        try Task.checkCancellation()
        let y: Double
        do { y = try engine.evaluateReal(expression, variables: [variable: x]) }
        catch is CancellationError { throw CancellationError() }
        catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
        catch { return nil }
        if rational, let derivative, try exactZero(derivative, x: x, variable: variable, engine: engine) {
            let point = try Rational(exactBinary64: x)
            var current = derivative
            for order in 2...8 {
                try Task.checkCancellation()
                do {
                    current = try engine.derivative(current, variable: variable)
                    let value = try engine.evaluate(current, bindings: [variable: .exact(point)])
                    guard case .exact(let coefficient) = value else { break }
                    if coefficient.isZero { continue }
                    let kind: FunctionFeaturePoint.Kind = order % 2 == 1 ? .stationaryInflection : coefficient > 0 ? .localMinimum : .localMaximum
                    return .init(x: x, y: y, kind: kind, isProven: true,
                        method: "The original rational function is defined here. Its first derivative is exactly zero and its first nonzero higher derivative has order \(order), giving the local derivative test.")
                } catch is CancellationError { throw CancellationError() }
                catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
                catch { break }
            }
        }
        let width = interval.upperBound - interval.lowerBound
        let h = min(width / 64, max(1, abs(x)) * 1e-3, max(0, x - interval.lowerBound) / 4, max(0, interval.upperBound - x) / 4)
        var minimum = h > 0, maximum = h > 0
        for factor in [1.0, 0.5, 0.25] where h > 0 {
            try Task.checkCancellation()
            let left = x - h * factor, right = x + h * factor
            guard left < x, right > x else { minimum = false; maximum = false; break }
            do {
                let a = try engine.evaluateReal(expression, variables: [variable: left]), b = try engine.evaluateReal(expression, variables: [variable: right])
                minimum = minimum && a > y && b > y; maximum = maximum && a < y && b < y
            } catch is CancellationError { throw CancellationError() }
            catch MathError.resourceLimit(let message) { throw MathError.resourceLimit(message) }
            catch { minimum = false; maximum = false; break }
        }
        let kind: FunctionFeaturePoint.Kind = minimum ? .localMinimum : maximum ? .localMaximum : boundary ? .boundaryCandidate : .stationary
        return .init(x: x, y: y, kind: kind, isProven: false,
            method: minimum || maximum ? "Three shrinking two-sided sample pairs support this local-extremum candidate; finite sampling is not a proof." : "A finite point was found at a derivative-zero or structural boundary candidate; no extremum is asserted.")
    }
}
