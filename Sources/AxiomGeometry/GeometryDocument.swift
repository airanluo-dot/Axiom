import Foundation
import AxiomMath
import AxiomNumerics

public enum GeometryConstruction: Codable, Equatable, Sendable {
    case freePoint(GeometryPoint)
    case line(through: String, and: String)
    case segment(from: String, to: String)
    case vector(from: String, to: String)
    case angle(first: String, vertex: String, second: String, directed: Bool)
    case ray(origin: String, through: String)
    case circle(center: String, through: String)
    case circleRadius(center: String, radius: Double)
    case midpoint(String, String)
    case perpendicular(line: String, through: String)
    case parallel(line: String, through: String)
    case perpendicularBisector(String, String)
    case angleBisector(first: String, vertex: String, second: String, external: Bool)
    case intersection(first: String, second: String, branch: Int)
    case polygon([String])
    case pointOnLine(line: String, parameter: Double)
    case pointOnSegment(segment: String, parameter: Double)
    case pointOnCircle(circle: String, angle: Double)
    case pointOnConic(conic: String, parameter: Double, branch: Int)
    case circumcircle(String, String, String)
    case arc(center: String, start: String, end: String, counterclockwise: Bool)
    case conic(GeometryConic)
    case translate(object: String, dx: Double, dy: Double)
    case rotate(object: String, center: String, angle: Double)
    case reflect(object: String, line: String)
    case dilate(object: String, center: String, factor: Double)
    /// A mathematical geometry expression is evaluated by the shared workspace
    /// kernel. This module never substitutes a second expression interpreter.
    case expression(String)
}

public struct GeometryNode: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var construction: GeometryConstruction
    public var symbol: String?
    public var parameterExpressions: [String: String]?
    public init(id: String = UUID().uuidString, label: String = "", construction: GeometryConstruction,
                symbol: String? = nil, parameterExpressions: [String: String]? = nil) {
        self.id = id; self.label = label; self.construction = construction
        self.symbol = symbol; self.parameterExpressions = parameterExpressions
    }
}

public enum GeometryConstraint: Codable, Equatable, Sendable {
    case fixedPoint(point: String, position: GeometryPoint)
    case coincident(String, String)
    case distance(first: String, second: String, value: Double)
    case horizontal(String, String)
    case vertical(String, String)
    case pointOnLine(point: String, line: String)
    case pointOnCircle(point: String, circle: String)
    case parallel(String, String)
    case perpendicular(String, String)
    case angle(first: String, vertex: String, second: String, radians: Double)
    case equalLength(firstStart: String, firstEnd: String, secondStart: String, secondEnd: String)
}

public struct GeometryDocument: Codable, Equatable, Sendable {
    public var nodes: [GeometryNode]
    public var constraints: [GeometryConstraint]
    /// Optional so documents written before claim support continue to decode.
    public var claims: [GeometryClaim]?
    public var claimTolerance: Double?
    public init(nodes: [GeometryNode] = [], constraints: [GeometryConstraint] = [], claims: [GeometryClaim]? = nil, claimTolerance: Double? = nil) {
        self.nodes = nodes; self.constraints = constraints; self.claims = claims; self.claimTolerance = claimTolerance
    }
    private enum CodingKeys: CodingKey { case nodes, constraints, claims, claimTolerance }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        nodes = try values.decode([GeometryNode].self, forKey: .nodes)
        constraints = try values.decode([GeometryConstraint].self, forKey: .constraints)
        claims = try values.decodeIfPresent([GeometryClaim].self, forKey: .claims)
        claimTolerance = try values.decodeIfPresent(Double.self, forKey: .claimTolerance)
        try validateClaimSettings()
    }

    func validateClaimSettings() throws {
        if let claimTolerance {
            guard claimTolerance.isFinite, claimTolerance > 0 else { throw GeometryError.invalid("Saved claim tolerance must be finite and positive.") }
        }
        if let claims {
            guard claims.count <= 1000, claims.allSatisfy({ !$0.id.isEmpty }), Set(claims.map(\.id)).count == claims.count else {
                throw GeometryError.invalid("Saved claim identifiers must be nonempty and unique, with at most 1000 claims.")
            }
        }
    }

    /// Resolves the construction DAG without relying on node ordering.
    public func evaluate() throws -> [String: GeometryValue] {
        try validateClaimSettings()
        guard !nodes.contains(where: { !($0.parameterExpressions ?? [:]).isEmpty }) else {
            throw GeometryError.unsupported("Geometry parameter expressions require the shared workspace evaluator.")
        }
        guard Set(nodes.map(\.id)).count == nodes.count, nodes.allSatisfy({ !$0.id.isEmpty }) else { throw GeometryError.invalid("Geometry node identifiers must be nonempty and unique.") }
        let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var result: [String: GeometryValue] = [:], visiting: Set<String> = []
        func point(_ id: String) throws -> GeometryPoint {
            guard case .point(let value) = try resolve(id) else { throw GeometryError.wrongType(id) }; return value
        }
        func line(_ id: String) throws -> GeometryLine {
            guard case .line(let value) = try resolve(id) else { throw GeometryError.wrongType(id) }; return value
        }
        func circle(_ id: String) throws -> GeometryCircle {
            guard case .circle(let value) = try resolve(id) else { throw GeometryError.wrongType(id) }; return value
        }
        func resolve(_ id: String) throws -> GeometryValue {
            if let cached = result[id] { return cached }
            guard let node = byID[id] else { throw GeometryError.missingObject(id) }
            guard !visiting.contains(id) else { throw GeometryError.cyclicDependency(id) }
            visiting.insert(id)
            defer { visiting.remove(id) }
            let value: GeometryValue
            switch node.construction {
            case .freePoint(let p):
                guard p.isFinite else { throw GeometryError.invalid("Point coordinates must be finite.") }; value = .point(p)
            case .line(let a, let b): value = .line(try GeometryLine(through: point(a), and: point(b)))
            case .segment(let a, let b): value = .segment(try GeometrySegment(start: point(a), end: point(b)))
            case .vector(let a, let b): value = .vector(try GeometrySegment(start: point(a), end: point(b)))
            case .angle(let a, let vertex, let b, let directed):
                value = .angle(try GeometryAngle(first: point(a), vertex: point(vertex), second: point(b), directed: directed))
            case .ray(let origin, let through):
                value = .ray(try GeometryRay(origin: point(origin), through: point(through)))
            case .circle(let center, let through):
                let c = try point(center); value = .circle(try GeometryCircle(center: c, radius: c.distance(to: point(through))))
            case .circleRadius(let center, let radius): value = .circle(try GeometryCircle(center: point(center), radius: radius))
            case .midpoint(let a, let b): value = .point(try point(a).midpoint(with: point(b)))
            case .perpendicular(let source, let through):
                let l = try line(source), p = try point(through)
                value = .line(try GeometryLine(normalX: Rational(exactBinary64: -l.b),
                                               normalY: Rational(exactBinary64: l.a), through: p))
            case .parallel(let source, let through):
                let l = try line(source), p = try point(through)
                value = .line(try GeometryLine(normalX: Rational(exactBinary64: l.a),
                                               normalY: Rational(exactBinary64: l.b), through: p))
            case .perpendicularBisector(let first, let second):
                value = .line(try GeometryLine.perpendicularBisector(point(first), point(second)))
            case .angleBisector(let first, let vertex, let second, let external):
                let v = try point(vertex)
                let angle = try MathGeometryObject(kind: .angle, points: [point(first).mathPoint,
                    v.mathPoint, point(second).mathPoint], angleUnit: .radians)
                let axis = try angle.bisectingLineDirection(external: external)
                value = .line(try GeometryLine(normalX: Rational(exactBinary64: -axis.y.requireReal()),
                    normalY: Rational(exactBinary64: axis.x.requireReal()), through: v))
            case .intersection(let first, let second, let branch):
                let intersections = try GeometryOperations.intersections(resolve(first), resolve(second))
                guard branch >= 0, branch < intersections.count else { throw GeometryError.noIntersection }
                value = .point(intersections[branch])
            case .polygon(let identifiers):
                let points = try identifiers.map(point)
                guard points.count >= 3 else { throw GeometryError.invalid("A polygon requires at least three vertices.") }; value = .polygon(points)
            case .pointOnLine(let source, let parameter):
                guard parameter.isFinite else { throw GeometryError.invalid("A glider parameter must be finite.") }
                value = .point(try line(source).point(at: parameter))
            case .pointOnSegment(let source, let parameter):
                guard case .segment(let s) = try resolve(source) else { throw GeometryError.wrongType(source) }
                guard parameter.isFinite, parameter >= 0, parameter <= 1 else { throw GeometryError.invalid("A segment glider parameter must be between zero and one.") }
                value = .point(try s.interpolated(at: parameter))
            case .pointOnCircle(let source, let angle):
                guard angle.isFinite else { throw GeometryError.invalid("A glider angle must be finite.") }; value = .point(try circle(source).point(at: angle))
            case .pointOnConic(let source, let parameter, let branch):
                guard case .conic(let c) = try resolve(source) else { throw GeometryError.wrongType(source) }; value = .point(try c.point(at: parameter, branch: branch))
            case .circumcircle(let first, let second, let third):
                value = .circle(try GeometryOperations.circumcircle(point(first), point(second), point(third)))
            case .arc(let center, let start, let end, let counterclockwise):
                func typed(_ value: GeometryPoint) throws -> MathPoint { try MathPoint([.real(value.x), .real(value.y)]) }
                value = .arc(try GeometryArc(source: .centered(center: typed(point(center)), start: typed(point(start)),
                    end: typed(point(end)), counterclockwise: counterclockwise)))
            case .conic(let conic): try conic.validate(); value = .conic(conic)
            case .translate(let object, let dx, let dy):
                value = try GeometryOperations.transform(resolve(object), by: SimilarityTransform(m11: 1, m12: 0, m21: 0, m22: 1, tx: dx, ty: dy))
            case .rotate(let object, let center, let angle):
                let c = try point(center), cosine = cos(angle), sine = sin(angle)
                let linear = SimilarityTransform(m11: cosine, m12: -sine, m21: sine, m22: cosine, tx: 0, ty: 0)
                let source = try resolve(object)
                if case .conic(.ellipse(let center, let a, let b, let angle)) = source,
                   cosine != 1 || sine != 0 {
                    // Keep the original parameter frame for a named rotation.
                    // The existing identity image and generic matrix path still
                    // expose the stored homogeneous quadratic coefficients.
                    guard case .point(let image) = try GeometryOperations.transform(
                        .point(center), linear: linear, about: c) else {
                        throw GeometryError.wrongType("An ellipse center must rotate to a point")
                    }
                    let direction = try MathGeometryObject.rotatedEllipseDirection(
                        angle, cosine: Rational(exactBinary64: cosine), sine: Rational(exactBinary64: sine))
                    value = .conic(.ellipse(center: image, semiMajor: a, semiMinor: b, rotation: direction))
                } else {
                    value = try GeometryOperations.transform(source, linear: linear, about: c)
                }
            case .reflect(let object, let source):
                let l = try line(source), original = try resolve(object)
                if case .arc(let arc) = original { value = .arc(try arc.reflected(in: l)) }
                else {
                    let linear = SimilarityTransform(m11: 1 - 2 * l.a * l.a, m12: -2 * l.a * l.b,
                        m21: -2 * l.a * l.b, m22: 1 - 2 * l.b * l.b, tx: 0, ty: 0)
                    let offset = try -2 * Rational(exactBinary64: l.c)
                    value = try GeometryOperations.transform(original, linear: linear, offset: (
                        offset * Rational(exactBinary64: l.a), offset * Rational(exactBinary64: l.b)))
                }
            case .dilate(let object, let center, let factor):
                guard factor.isFinite, factor != 0 else { throw GeometryError.invalid("A dilation factor must be finite and nonzero.") }
                let c = try point(center)
                let linear = SimilarityTransform(m11: factor, m12: 0, m21: 0, m22: factor, tx: 0, ty: 0)
                value = try GeometryOperations.transform(resolve(object), linear: linear, about: c)
            case .expression: throw GeometryError.unsupported("Geometry expressions require the shared workspace evaluator.")
            }
            result[id] = value; return value
        }
        for node in nodes { _ = try resolve(node.id) }
        return result
    }

    /// Free points move directly; gliders project to their supporting line, segment or circle.
    /// Derived constructions are never silently replaced by free points.
    public mutating func movePoint(id: String, to newPosition: GeometryPoint,
                                   evaluator: ((GeometryDocument) throws -> [String: GeometryValue])? = nil) throws {
        guard newPosition.isFinite, let index = nodes.firstIndex(where: { $0.id == id }) else { throw GeometryError.missingObject(id) }
        guard (nodes[index].parameterExpressions ?? [:]).isEmpty else {
            throw GeometryError.invalid("This point is driven by parameter expressions. Change those expressions or their variables instead of overwriting an unused literal.")
        }
        let values = try evaluator.map { try $0(self) } ?? evaluate()
        var updated = self
        switch nodes[index].construction {
        case .freePoint: updated.nodes[index].construction = .freePoint(newPosition)
        case .pointOnLine(let source, _):
            guard case .line(let line)? = values[source] else { throw GeometryError.wrongType(source) }
            updated.nodes[index].construction = .pointOnLine(line: source, parameter: try line.closestParameter(to: newPosition))
        case .pointOnSegment(let source, _):
            guard case .segment(let segment)? = values[source] else { throw GeometryError.wrongType(source) }
            let parameter = try segment.closestParameter(to: newPosition)
            updated.nodes[index].construction = .pointOnSegment(segment: source, parameter: parameter)
        case .pointOnCircle(let source, _):
            guard case .circle(let circle)? = values[source] else { throw GeometryError.wrongType(source) }
            updated.nodes[index].construction = .pointOnCircle(circle: source, angle: atan2(newPosition.y - circle.center.y, newPosition.x - circle.center.x))
        case .pointOnConic(let source, _, let previousBranch):
            guard case .conic(let conic)? = values[source] else { throw GeometryError.wrongType(source) }
            func local(_ center: GeometryPoint, _ rotation: Double) -> GeometryPoint {
                let delta = newPosition - center, c = cos(rotation), s = sin(rotation)
                return GeometryPoint(x: delta.x * c + delta.y * s, y: -delta.x * s + delta.y * c)
            }
            let parameter: Double, branch: Int
            switch conic {
            case .ellipse(let center, let a, let b, let rotation):
                let point = local(center, rotation); parameter = atan2(point.y / b, point.x / a); branch = 1
            case .hyperbola(let center, _, let b, let rotation):
                let point = local(center, rotation); parameter = asinh(point.y / b); branch = point.x < 0 ? -1 : 1
            case .parabola(let vertex, _, let rotation): parameter = local(vertex, rotation).y; branch = 1
            case .quadratic:
                parameter = newPosition.x
                let positive = try? conic.point(at: parameter, branch: 1)
                let negative = try? conic.point(at: parameter, branch: -1)
                switch (positive, negative) {
                case (let p?, let n?): branch = abs(p.y - newPosition.y) <= abs(n.y - newPosition.y) ? 1 : -1
                case (_?, nil): branch = 1
                case (nil, _?): branch = -1
                case (nil, nil): branch = previousBranch
                }
            }
            let point = try conic.point(at: parameter, branch: branch)
            guard point.isFinite else { throw GeometryError.invalid("The conic glider is outside the numerical coordinate range") }
            updated.nodes[index].construction = .pointOnConic(conic: source, parameter: parameter, branch: branch)
        default: throw GeometryError.invalid("This point is determined by a construction; move its free inputs instead.")
        }
        let updatedValues = try evaluator.map { try $0(updated) } ?? updated.evaluate()
        if !constraints.isEmpty {
            var constrained = updated
            guard case .point(let projected)? = updatedValues[id] else { throw GeometryError.wrongType(id) }
            constrained.constraints.append(.fixedPoint(point: id, position: projected))
            let solution = try constrained.solvingConstraints(evaluator: evaluator)
            guard solution.converged else { throw GeometryError.invalid("The requested drag is incompatible with the current constraints to the requested tolerance.") }
            updated.nodes = solution.document.nodes
        }
        self = updated
    }

    public func constraintResiduals(evaluator: ((GeometryDocument) throws -> [String: GeometryValue])? = nil) throws -> [Double] {
        try measureConstraints(tolerance: 0, evaluator: evaluator).values
    }

    private func measureConstraints(tolerance: Double,
                                    evaluator: ((GeometryDocument) throws -> [String: GeometryValue])?) throws
        -> (values: [Double], satisfied: Bool, scales: [String: Double]) {
        let scene = try evaluator.map { try $0(self) } ?? evaluate()
        func point(_ id: String) throws -> GeometryPoint { guard case .point(let p)? = scene[id] else { throw GeometryError.wrongType(id) }; return p }
        func line(_ id: String) throws -> GeometryLine { guard case .line(let l)? = scene[id] else { throw GeometryError.wrongType(id) }; return l }
        var residuals: [Double] = []
        var lengthsSatisfied = true
        let origin = GeometryPoint(x: 0, y: 0)
        var circles: [String: (center: String, through: String?)] = [:]
        for node in nodes {
            switch node.construction {
            case .circle(let center, let through): circles[node.id] = (center, through)
            case .circleRadius(let center, _): circles[node.id] = (center, nil)
            default: break
            }
        }
        // A unit-scale numerical derivative can move a shared endpoint
        // many orders of magnitude farther than both incident segments.
        // Keep the shortest nonzero local scale, including at the origin.
        var scales: [String: Double] = [:]
        func observe(_ a: String, _ b: String) throws {
            guard tolerance > 0 else { return }
            let delta = try point(a) - point(b)
            let size = max(abs(delta.x), abs(delta.y))
            if size > 0, size < 1 {
                scales[a] = min(scales[a] ?? 1, size)
                scales[b] = min(scales[b] ?? 1, size)
            }
        }
        func lengthDifference(_ a: GeometryPoint, _ b: GeometryPoint, _ c: GeometryPoint, _ d: GeometryPoint) throws {
            let result = try PlanarLength.difference((a.x, a.y), (b.x, b.y), (c.x, c.y), (d.x, d.y),
                                                     tolerance: tolerance)
            residuals.append(result.value)
            lengthsSatisfied = lengthsSatisfied && result.withinTolerance
        }
        for constraint in constraints {
            try Task.checkCancellation()
            switch constraint {
            case .fixedPoint(let id, let position):
                let difference = try point(id) - position; residuals += [difference.x, difference.y]
            case .coincident(let a, let b):
                let difference = try point(a) - point(b); residuals += [difference.x, difference.y]
            case .distance(let a, let b, let value):
                guard value >= 0, value.isFinite else { throw GeometryError.invalid("Distance constraints require nonnegative finite lengths.") }
                try observe(a, b)
                try lengthDifference(point(a), point(b), origin, .init(x: value, y: 0))
            case .horizontal(let a, let b): residuals.append(try point(a).y - point(b).y)
            case .vertical(let a, let b): residuals.append(try point(a).x - point(b).x)
            case .pointOnLine(let id, let source):
                let result = try line(source).distanceResidual(to: point(id), tolerance: tolerance)
                residuals.append(result.value)
                lengthsSatisfied = lengthsSatisfied && result.withinTolerance
            case .pointOnCircle(let id, let source):
                guard case .circle(let circle)? = scene[source] else { throw GeometryError.wrongType(source) }
                guard circle.radius.isFinite, circle.radius >= 0 else {
                    throw GeometryError.invalid("A circle constraint needs a nonnegative finite radius.")
                }
                if let center = circles[source]?.center { try observe(id, center) }
                if let through = circles[source]?.through {
                    // A constructed radius is the original segment. Its
                    // displayed binary64 radius may have rounded already.
                    try lengthDifference(point(id), circle.center, point(through), circle.center)
                } else {
                    try lengthDifference(point(id), circle.center, origin, .init(x: circle.radius, y: 0))
                }
            case .parallel(let a, let b):
                let first = try line(a), second = try line(b); residuals.append(first.a * second.b - first.b * second.a)
            case .perpendicular(let a, let b):
                let first = try line(a), second = try line(b); residuals.append(first.a * second.a + first.b * second.b)
            case .angle(let first, let vertex, let second, let radians):
                guard radians.isFinite else { throw GeometryError.invalid("Angle constraints must be finite.") }
                // Compare the signed principal values first. Converting a
                // negative angle to a positive turn and then taking sin(2π)
                // introduces a spurious residual even at an identical target.
                let actual = try GeometryMeasurements.signedAngle(point(first), vertex: point(vertex), point(second))
                let turn = 2 * Double.pi
                let target = abs(radians) <= turn ? radians : atan2(sin(radians), cos(radians))
                residuals.append((actual - target).remainder(dividingBy: turn))
            case .equalLength(let a, let b, let c, let d):
                try observe(a, b)
                try observe(c, d)
                try lengthDifference(point(a), point(b), point(c), point(d))
            }
        }
        guard residuals.allSatisfy(\.isFinite) else { throw GeometryError.invalid("Constraint residuals overflowed.") }
        return (residuals, lengthsSatisfied && residuals.allSatisfy { abs($0) <= tolerance }, scales)
    }

    /// Local damped least-squares solve of free point coordinates. Never reports a nonconverged iterate as satisfied.
    public func solvingConstraints(maxIterations: Int = 100, tolerance: Double = 1e-8,
                                   evaluator: ((GeometryDocument) throws -> [String: GeometryValue])? = nil) throws -> GeometryConstraintSolution {
        guard maxIterations > 0, tolerance > 0, tolerance.isFinite else { throw GeometryError.invalid("Constraint solver limits must be positive and finite.") }
        let freeIndices = nodes.indices.filter {
            if case .freePoint = nodes[$0].construction { return (nodes[$0].parameterExpressions ?? [:]).isEmpty }
            return false
        }
        var current = self, damping = 1e-5, iterations = 0
        var (residuals, satisfied, scales) = try measureConstraints(tolerance: tolerance, evaluator: evaluator)
        if residuals.isEmpty { return GeometryConstraintSolution(document: self, residuals: [], converged: true, iterations: 0) }
        let coordinateCount = freeIndices.count * 2
        if coordinateCount == 0 { return GeometryConstraintSolution(document: self, residuals: residuals, converged: satisfied, iterations: 0) }
        func changing(_ document: GeometryDocument, coordinate: Int, by amount: Double) -> GeometryDocument {
            var copy = document
            let index = freeIndices[coordinate / 2]
            if case .freePoint(var p) = copy.nodes[index].construction {
                if coordinate.isMultiple(of: 2) { p.x += amount }
                else { p.y += amount }
                copy.nodes[index].construction = .freePoint(p)
            }
            return copy
        }
        for iteration in 0..<maxIterations {
            try Task.checkCancellation()
            let currentMaximum = residuals.map(abs).max() ?? 0
            if satisfied { break }
            iterations = iteration + 1
            var jacobian = Array(repeating: Array(repeating: 0.0, count: coordinateCount), count: residuals.count)
            for column in 0..<coordinateCount {
                let index = freeIndices[column / 2]
                guard case .freePoint(let p) = current.nodes[index].construction else { continue }
                try Task.checkCancellation()
                let coordinate = column % 2 == 0 ? p.x : p.y
                let scale = scales[current.nodes[index].id] ?? max(1, abs(coordinate))
                let h = max(coordinate.ulp, 1e-6 * scale)
                // At the largest finite coordinate only the inward sample
                // exists. Measure the actual representable step in both cases.
                let high = (coordinate + h).isFinite ? coordinate + h : coordinate
                let low = (coordinate - h).isFinite ? coordinate - h : coordinate
                let plus = try high == coordinate ? residuals : changing(current, coordinate: column, by: h).constraintResiduals(evaluator: evaluator)
                let minus = try low == coordinate ? residuals : changing(current, coordinate: column, by: -h).constraintResiduals(evaluator: evaluator)
                for row in residuals.indices { jacobian[row][column] = (plus[row] - minus[row]) / (high - low) }
            }
            let j = try Matrix(jacobian), jt = try j.transposed(), normal = try jt.multiplied(by: j)
            // Solve for delta / unit. A power-of-two change of units
            // avoids underflow in Jᵀr for subnormal residuals. Apply the
            // inverse scale in the coordinate update with one rounding.
            let leastExponent = residuals.lazy.filter { $0 != 0 }.map { abs($0).exponent }.min() ?? 0
            // Do not push any smaller nonzero residual into the subnormal
            // range by scaling down a large member of the same system.
            let exponent = min(currentMaximum.exponent, max(0, leastExponent - Double.leastNormalMagnitude.exponent))
            let unit = Double(sign: .plus, exponent: exponent, significand: 1)
            let gradient = try jt.multiplied(by: residuals.map { -$0 / unit })
            var regularized = normal.values
            for i in 0..<coordinateCount { regularized[i][i] += damping * max(1, abs(regularized[i][i])) }
            let step = try Matrix(regularized).solve(gradient)
            guard step.kind == .unique, let delta = step.particular else { damping *= 10; continue }
            var candidate = current
            let candidateResiduals: [Double], candidateSatisfied: Bool, candidateScales: [String: Double]
            do {
                for coordinate in 0..<coordinateCount where delta[coordinate] != 0 {
                    let index = freeIndices[coordinate / 2]
                    guard case .freePoint(var point) = candidate.nodes[index].construction else { continue }
                    let old = coordinate.isMultiple(of: 2) ? point.x : point.y
                    let value = old.addingProduct(delta[coordinate], unit)
                    guard value.isFinite else { throw MathError.resourceLimit("A trial coordinate overflowed") }
                    if value == 0 {
                        // Fused addition preserves the final rounding. A zero
                        // result must still distinguish underflow from exact
                        // cancellation before it can become a new coordinate.
                        let exact = try Rational(exactBinary64: old) +
                            Rational(exactBinary64: delta[coordinate]) * Rational(exactBinary64: unit)
                        guard exact.isZero else { throw MathError.resourceLimit("A trial coordinate underflowed") }
                    }
                    if coordinate.isMultiple(of: 2) { point.x = value } else { point.y = value }
                    candidate.nodes[index].construction = .freePoint(point)
                }
                (candidateResiduals, candidateSatisfied, candidateScales) = try candidate.measureConstraints(tolerance: tolerance, evaluator: evaluator)
            }
            catch is CancellationError { throw CancellationError() }
            catch { damping *= 10; continue }
            // Use ONE scale for the two objectives, preserving their
            // ordering without squaring the unscaled residuals. The caller's
            // absolute tolerance always applies to the original coordinates.
            let candidateMaximum = candidateResiduals.map(abs).max() ?? 0
            let scale = max(currentMaximum, candidateMaximum)
            func objective(_ values: [Double]) -> Double {
                values.reduce(0.0) { total, residual in
                    let value = residual / scale
                    return total.addingProduct(value, value)
                }
            }
            if candidateSatisfied || objective(candidateResiduals) < objective(residuals) {
                current = candidate
                residuals = candidateResiduals
                satisfied = candidateSatisfied
                scales = candidateScales
                damping = max(1e-15, damping / 3)
            } else {
                damping *= 10
            }
            if !damping.isFinite { break }
        }
        return GeometryConstraintSolution(document: current, residuals: residuals, converged: satisfied, iterations: iterations)
    }
}

public struct GeometryConstraintSolution: Codable, Sendable {
    public let document: GeometryDocument
    public let residuals: [Double]
    public let converged: Bool
    public let iterations: Int
}

public struct SimilarityTransform: Codable, Sendable {
    public let m11: Double, m12: Double, m21: Double, m22: Double, tx: Double, ty: Double
    public init(m11: Double, m12: Double, m21: Double, m22: Double, tx: Double, ty: Double) {
        self.m11 = m11; self.m12 = m12; self.m21 = m21; self.m22 = m22; self.tx = tx; self.ty = ty
    }
    public func apply(_ p: GeometryPoint) -> GeometryPoint { GeometryPoint(x: m11 * p.x + m12 * p.y + tx, y: m21 * p.x + m22 * p.y + ty) }
    public var determinant: Double { m11 * m22 - m12 * m21 }
    public var scale: Double { hypot(m11, m21) }
    private var magnitude: Double { max(abs(m11), abs(m12), abs(m21), abs(m22)) }
    var reversesOrientation: Bool {
        let m = magnitude
        return (m11 / m) * (m22 / m) < (m12 / m) * (m21 / m)
    }
    public func validate() throws {
        let m = magnitude
        guard [m11, m12, m21, m22, tx, ty].allSatisfy(\.isFinite), m > 0 else {
            throw GeometryError.invalid("This transform must be a finite nonsingular Euclidean similarity.")
        }
        // Remove one common scale so the original relative length and
        // orthogonality bounds apply even to a subnormal matrix.
        let a = m11 / m, b = m12 / m, c = m21 / m, d = m22 / m
        let first = hypot(a, c), second = hypot(b, d)
        guard first > 0, abs(first - second) <= 1e-10 * first,
              abs(a * b + c * d) <= 1e-10 * first * first else {
            throw GeometryError.invalid("This transform must be a nonsingular Euclidean similarity.")
        }
    }
}

public enum GeometryOperations {
    public static func circumcircle(_ a: GeometryPoint, _ b: GeometryPoint, _ c: GeometryPoint) throws -> GeometryCircle {
        let circle = try MathGeometryObject.circumcircle(a.mathPoint, b.mathPoint, c.mathPoint)
        return try GeometryCircle(center: GeometryPoint(projecting: circle.points[0]),
                                  radius: circle.parameters[0].requireReal())
    }

    public static func intersections(_ first: GeometryValue, _ second: GeometryValue, tolerance: Double = 1e-10) throws -> [GeometryPoint] {
        guard tolerance > 0, tolerance.isFinite else { throw GeometryError.invalid("Intersection tolerance must be positive.") }
        if let elementary = try ElementaryIntersections.evaluate(first, second) { return elementary }
        func carrier(_ value: GeometryValue) throws -> GeometryValue {
            switch value {
            case .segment(let segment): return segment.length == 0 ? .point(segment.start) : .line(try GeometryLine(through: segment.start, and: segment.end))
            case .ray(let ray):
                return .line(try GeometryLine(normalX: Rational(exactBinary64: -ray.direction.y),
                                              normalY: Rational(exactBinary64: ray.direction.x), through: ray.origin))
            default: return value
            }
        }
        func contains(_ point: GeometryPoint, in value: GeometryValue) -> Bool {
            switch value {
            case .point(let p): return point.distance(to: p) <= tolerance
            case .line(let line): return abs(line.signedDistance(to: point)) <= tolerance
            case .segment(let segment): return point.distance(to: segment.start) + point.distance(to: segment.end) <= segment.length + tolerance
            case .ray(let ray): return abs((point - ray.origin).cross(ray.direction)) <= tolerance && (point - ray.origin).dot(ray.direction) >= -tolerance
            case .circle(let circle): return abs(point.distance(to: circle.center) - circle.radius) <= tolerance
            case .conic(let conic): return abs(conic.value(at: point)) <= tolerance
            default: return false
            }
        }
        let a = try carrier(first), b = try carrier(second), candidates: [GeometryPoint]
        switch (a, b) {
        case (.point(let point), _): candidates = contains(point, in: b) ? [point] : []
        case (_, .point(let point)): candidates = contains(point, in: a) ? [point] : []
        case (.line(let line), .conic(let conic)), (.conic(let conic), .line(let line)):
            let p = line.origin, d = line.direction, c = conic.coefficients
            let aa = c[0] * d.x * d.x + c[1] * d.x * d.y + c[2] * d.y * d.y
            let bb = 2 * c[0] * p.x * d.x + c[1] * (p.x * d.y + p.y * d.x) + 2 * c[2] * p.y * d.y + c[3] * d.x + c[4] * d.y
            let cc = conic.value(at: p)
            candidates = try realQuadratic(aa, bb, cc).map { p + d * $0 }
        case (.conic(let firstConic), .conic(let secondConic)):
            return try conicIntersections(firstConic, secondConic, tolerance: tolerance).points
        case (.circle(let circle), .conic(let conic)), (.conic(let conic), .circle(let circle)):
            let center = circle.center
            let circleConic = GeometryConic.quadratic(a: 1, b: 0, c: 1, d: -2 * center.x, e: -2 * center.y, f: center.x * center.x + center.y * center.y - circle.radius * circle.radius)
            return try conicIntersections(circleConic, conic, tolerance: tolerance).points
        default: throw GeometryError.unsupported("Intersection supports points, lines, segments, rays, circles, and conics.")
        }
        return candidates.filter { $0.isFinite && contains($0, in: first) && contains($0, in: second) }.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    }

    public static func transform(_ value: GeometryValue, by transform: SimilarityTransform) throws -> GeometryValue {
        guard transform.tx.isFinite, transform.ty.isFinite else {
            throw GeometryError.invalid("A similarity translation must be finite.")
        }
        return try self.transform(value, linear: transform,
            offset: (Rational(exactBinary64: transform.tx), Rational(exactBinary64: transform.ty)),
            preservingZeroSignsOf: transform)
    }

    /// Centering is c − M c. Neither the translated origin nor M p
    /// is required to have its own binary64 representation.
    fileprivate static func transform(_ value: GeometryValue, linear m: SimilarityTransform,
                                      about center: GeometryPoint) throws -> GeometryValue {
        let x = try Rational(exactBinary64: center.x), y = try Rational(exactBinary64: center.y)
        let tx = try x - Rational(exactBinary64: m.m11) * x - Rational(exactBinary64: m.m12) * y
        let ty = try y - Rational(exactBinary64: m.m21) * x - Rational(exactBinary64: m.m22) * y
        return try transform(value, linear: m, offset: (tx, ty))
    }

    /// The explicit offset replaces tx and ty. It can contain rational
    /// components from a typed construction or exact lifts of stored doubles.
    package static func transform(_ value: GeometryValue, linear transform: SimilarityTransform,
                                  offset: (x: Rational, y: Rational),
                                  preservingZeroSignsOf storedTransform: SimilarityTransform? = nil) throws -> GeometryValue {
        switch value {
        case .arc: break  // Arc sources apply the stricter exact Gram predicates.
        default: try transform.validate()
        }
        let u = try Rational(exactBinary64: transform.m11), v = try Rational(exactBinary64: transform.m12)
        let w = try Rational(exactBinary64: transform.m21), z = try Rational(exactBinary64: transform.m22)
        func project(_ q: Rational, squareRoot: Bool = false) throws -> Double {
            let result = try q.roundedBinary64(squareRoot: squareRoot)
            guard result.isFinite, result != 0 || q.isZero else {
                throw MathError.resourceLimit("A transformed coordinate or radius is outside finite nonzero binary64 range")
            }
            return result
        }
        func image(_ point: GeometryPoint) throws -> GeometryPoint {
            let x = try Rational(exactBinary64: point.x), y = try Rational(exactBinary64: point.y)
            let xx = u*x, xy = v*y, yx = w*x, yy = z*y
            var result = try GeometryPoint(x: project(xx + xy + offset.x), y: project(yx + yy + offset.y))
            // Rational zero has no sign. Preserve the existing finite-Double
            // behavior only when every original summand is itself zero.
            // Nonzero cancellation and final range checks stay in the exact path.
            if let storedTransform {
                if xx.isZero, xy.isZero, offset.x.isZero {
                    let zero = storedTransform.m11 * point.x + storedTransform.m12 * point.y + storedTransform.tx
                    if zero == 0 { result.x = zero }
                }
                if yx.isZero, yy.isZero, offset.y.isZero {
                    let zero = storedTransform.m21 * point.x + storedTransform.m22 * point.y + storedTransform.ty
                    if zero == 0 { result.y = zero }
                }
            }
            return result
        }
        switch value {
        case .point(let p): return .point(try image(p))
        case .line(let l):
            // Transform the equation by the inverse transpose.
            let x = try Rational(exactBinary64: l.a), y = try Rational(exactBinary64: l.b)
            let a = x*z - y*w, b = y*u - x*v
            let c = try Rational(exactBinary64: l.c) * (u*z - v*w) - a * offset.x - b * offset.y
            return .line(try GeometryLine(normalX: a, normalY: b, constant: c))
        case .segment(let s): return .segment(try GeometrySegment(start: image(s.start), end: image(s.end)))
        case .vector(let s): return .vector(try GeometrySegment(start: image(s.start), end: image(s.end)))
        case .angle(let a):
            return .angle(try GeometryAngle(first: image(a.first), vertex: image(a.vertex),
                second: image(a.second), directed: a.directed,
                turns: a.directed && transform.reversesOrientation ? -a.turns : a.turns))
        case .ray(let ray):
            // Direction is independent of the translated origin.
            let x = try Rational(exactBinary64: ray.direction.x), y = try Rational(exactBinary64: ray.direction.y)
            let vector = try MathVector(displacement: MathPoint([.exact(u*x + v*y), .exact(w*x + z*y)]))
            let unit = try GeometryPoint(projecting: vector.unitDisplacement)
            return .ray(try GeometryRay(origin: image(ray.origin), direction: unit))
        case .circle(let c):
            guard c.radius.isFinite, c.radius >= 0 else {
                throw GeometryError.invalid("A circle needs a nonnegative finite radius.")
            }
            // Keep the entire squared length exact. Even hypot(u, w) alone
            // can exceed binary64 when the resulting radius is finite.
            let radius = try Rational(exactBinary64: c.radius)
            let squared = radius * radius * (u*u + w*w)
            let scaled = try c.radius == 0 ? c.radius : project(squared, squareRoot: true)
            return .circle(try GeometryCircle(center: image(c.center), radius: scaled))
        case .polygon(let points): return .polygon(try points.map(image))
        case .arc(let a):
            let base = try a.mathematicalObject()
            let matrix = try MathMatrix([[.real(transform.m11), .real(transform.m12)], [.real(transform.m21), .real(transform.m22)]])
            let translation = try MathPoint([.exact(offset.x), .exact(offset.y)])
            return .arc(try GeometryArc(source: .image(base: base, matrix: matrix, translation: translation, inputExact: false)))
        case .conic(let conic):
            return .conic(try conic.projectedImage(by: transform, offset: offset))
        }
    }
}

public extension GeometryConic {
    /// Coefficients A, B, C, D, E, F of the implicit quadratic polynomial.
    var coefficients: [Double] {
        switch self {
        case .ellipse(let center, let a, let b, let rotation): return expanded(center: center, xSquared: 1 / (a * a), ySquared: 1 / (b * b), xLinear: 0, constant: -1, rotation: rotation)
        case .hyperbola(let center, let a, let b, let rotation): return expanded(center: center, xSquared: 1 / (a * a), ySquared: -1 / (b * b), xLinear: 0, constant: -1, rotation: rotation)
        case .parabola(let vertex, let p, let rotation): return expanded(center: vertex, xSquared: 0, ySquared: 1, xLinear: -4 * p, constant: 0, rotation: rotation)
        case .quadratic(let a, let b, let c, let d, let e, let f): return [a,b,c,d,e,f]
        }
    }
    private func expanded(center: GeometryPoint, xSquared: Double, ySquared: Double, xLinear: Double, constant: Double, rotation: Double) -> [Double] {
        let cosine = cos(rotation), sine = sin(rotation)
        let a = xSquared * cosine * cosine + ySquared * sine * sine
        let b = 2 * cosine * sine * (xSquared - ySquared)
        let c = xSquared * sine * sine + ySquared * cosine * cosine
        let d = -2 * a * center.x - b * center.y + xLinear * cosine
        let e = -b * center.x - 2 * c * center.y + xLinear * sine
        let f = a * center.x * center.x + b * center.x * center.y + c * center.y * center.y - xLinear * (cosine * center.x + sine * center.y) + constant
        return [a,b,c,d,e,f]
    }
}

private extension GeometryConic {
    /// Native document coordinates remain approximate binary64 inputs.
    /// Keep their exact dyadic values through the existing GMP matrix kernel;
    /// MPFR projects only the completed homogeneous polynomial.
    func projectedImage(by transform: SimilarityTransform, offset: (x: Rational, y: Rational)) throws -> GeometryConic {
        func q(_ value: Double) throws -> Rational { try Rational(exactBinary64: value) }
        let affine = try MathMatrix([
            [q(transform.m11), q(transform.m12), offset.x],
            [q(transform.m21), q(transform.m22), offset.y],
            [0, 0, 1]
        ].map { $0.map(MathValue.exact) })
        let inverse = try affine.invertedExactly()
        let image = try inverse.transposed().multiplied(by: exactMatrix()).multiplied(by: inverse)
        let rows = try image.values.map { row in
            try row.map { value -> Rational in
                guard case .exact(let coefficient) = value else {
                    throw MathError.nonConvergence("The exact matrix kernel returned a nonrational conic coefficient.")
                }
                return coefficient
            }
        }
        let polynomial = try RationalConicPolynomial([
            rows[0][0], rows[0][1] + rows[1][0], rows[1][1],
            rows[0][2] + rows[2][0], rows[1][2] + rows[2][1], rows[2][2]
        ])
        let raw = try polynomial.coefficients.map { try $0.roundedBinary64() }
        let coefficients: [Double]
        if zip(raw, polynomial.coefficients).allSatisfy({ $0.0.isFinite && ($0.0 != 0 || $0.1.isZero) }) {
            // Preserve the usual scale if it also preserves the locus.
            // For instance, projecting x²/36 + y²/9 − 1 coefficient by
            // coefficient perturbs the area, while [1, 4, −36] is exact.
            let original = polynomial.coefficients
            let lifted = try raw.map(q)
            if let pivot = original.firstIndex(where: { !$0.isZero }),
               original.indices.contains(where: { lifted[$0] * original[pivot] != original[$0] * lifted[pivot] }) {
                do {
                    coefficients = try polynomial.binary64CoefficientsPreservingRatios()
                } catch MathError.nonConvergence {
                    // A general rounded rotation can have no exact binary64
                    // ratio representation. Keep its existing finite projection.
                    coefficients = raw
                }
            } else {
                coefficients = raw
            }
        } else {
            let magnitudes = polynomial.coefficients.filter { !$0.isZero }.map { $0 < 0 ? -$0 : $0 }
            guard let largest = magnitudes.max(), let smallest = magnitudes.min() else {
                throw GeometryError.invalid("A transformed conic has no nonzero coefficient.")
            }
            let greatest = try q(Double.greatestFiniteMagnitude)
            let least = try q(Double.leastNonzeroMagnitude)
            guard largest * least <= smallest * greatest else {
                throw MathError.resourceLimit("Transformed conic coefficient ratios exceed finite nonzero binary64 range.")
            }
            // Reuse the certified homogeneous projection. It may rescale by
            // one common power of two; it never erases a nonzero coefficient
            // or infers a changed locus from independently rounded ratios.
            coefficients = try polynomial.binary64CoefficientsPreservingRatios()
        }
        let result = GeometryConic.quadratic(a: coefficients[0], b: coefficients[1], c: coefficients[2],
                                            d: coefficients[3], e: coefficients[4], f: coefficients[5])
        try result.validate()
        return result
    }

    func exactMatrix() throws -> MathMatrix {
        func matrix(_ coefficients: [Rational]) throws -> MathMatrix {
            let xy = try coefficients[1].divided(by: 2)
            let x = try coefficients[3].divided(by: 2)
            let y = try coefficients[4].divided(by: 2)
            return try MathMatrix([
                [coefficients[0], xy, x], [xy, coefficients[2], y], [x, y, coefficients[5]]
            ].map { $0.map(MathValue.exact) })
        }
        if let polynomial = try RationalConicPolynomial(self) {
            return try matrix(polynomial.coefficients)
        }
        let local: GeometryConic, center: GeometryPoint, rotation: Double
        switch self {
        case .ellipse(let point, let a, let b, let angle):
            center = point; rotation = angle
            local = .ellipse(center: .init(x: 0, y: 0), semiMajor: a, semiMinor: b, rotation: 0)
        case .hyperbola(let point, let a, let b, let angle):
            center = point; rotation = angle
            local = .hyperbola(center: .init(x: 0, y: 0), semiTransverse: a, semiConjugate: b, rotation: 0)
        case .parabola(let point, let focal, let angle):
            center = point; rotation = angle
            local = .parabola(vertex: .init(x: 0, y: 0), focalParameter: focal, rotation: 0)
        case .quadratic:
            throw MathError.nonConvergence("The exact quadratic source was not retained.")
        }
        guard let polynomial = try RationalConicPolynomial(local) else {
            throw MathError.nonConvergence("The local conic source was not retained.")
        }
        // This is the same world-to-local rotation used by the native conic
        // definition. The stored sin/cos values stay approximate; subsequent
        // products and cancellation are exact until the final projection.
        let cosine = try Rational(exactBinary64: cos(rotation))
        let sine = try Rational(exactBinary64: sin(rotation))
        let x = try Rational(exactBinary64: center.x), y = try Rational(exactBinary64: center.y)
        let coordinates = try MathMatrix([
            [cosine, sine, -cosine*x - sine*y],
            [-sine, cosine, sine*x - cosine*y],
            [0, 0, 1]
        ].map { $0.map(MathValue.exact) })
        return try coordinates.transposed().multiplied(by: matrix(polynomial.coefficients)).multiplied(by: coordinates)
    }
}
