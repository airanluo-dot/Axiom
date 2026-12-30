import Foundation

public enum GeometryProofAssistant {
    /// Each report checks only the claim's dependency subgraph; an unrelated
    /// undefined object cannot turn a valid claim into an apparent failure.
    public static func evaluate(_ claims: [GeometryClaim], in document: GeometryDocument, tolerance: Double = 1e-9,
                                evaluator: ((GeometryDocument) throws -> [String: GeometryValue])? = nil) throws -> [GeometryClaimReport] {
        try document.validateClaimSettings()
        guard tolerance.isFinite, tolerance > 0 else { throw GeometryError.invalid("Claim tolerance must be finite and positive.") }
        guard claims.count <= 1000, document.nodes.count <= 10000 else { throw GeometryError.invalid("At most 1000 claims and 10000 construction nodes are supported per evaluation.") }
        guard claims.allSatisfy({ !$0.id.isEmpty }), Set(claims.map(\.id)).count == claims.count else { throw GeometryError.invalid("Claim identifiers must be nonempty and unique.") }
        let nodes = try indexed(document)
        let checker = GeometryConstructionProof(nodes: nodes)
        var reports: [GeometryClaimReport] = []
        for claim in claims {
            try Task.checkCancellation()
            var witness: [String: GeometryValue] = [:]
            do {
                let dependencies = try geometryDependencyNodes(claim.relation.objectIDs, byID: nodes)
                for node in dependencies {
                    if case .freePoint(let point) = node.construction, point.isFinite { witness[node.id] = .point(point) }
                }
                let dependencyDocument = GeometryDocument(nodes: dependencies)
                let evaluated = try evaluator?(dependencyDocument) ?? dependencyDocument.evaluate()
                witness = evaluated.filter { finite($0.value) }
                guard witness.count == evaluated.count else { throw GeometryProofIssue.undefined("A construction overflowed binary64; nonfinite objects are omitted from the witness.") }
                let context = GeometryClaimEvaluation(values: evaluated, nodes: nodes)
                let measurement = try context.measure(claim.relation, tolerance: tolerance)
                var certificate: GeometryConstructionCertificate?
                var notes = measurement.notes
                let hasExpressionParameters = dependencies.contains { node in
                    if !(node.parameterExpressions ?? [:]).isEmpty { return true }
                    if case .expression = node.construction { return true }
                    return false
                }
                if hasExpressionParameters {
                    notes.append("This dependency graph contains workspace expressions. Its current values are checked, but no context-free construction certificate is issued.")
                }
                if !hasExpressionParameters, let steps = try checker.derive(claim.relation) {
                    do {
                        let roots = claim.relation.objectIDs + steps.flatMap(\.inputs)
                        let certifiedNodes = try geometryDependencyNodes(roots, byID: nodes)
                        guard !certifiedNodes.contains(where: { node in
                            if !(node.parameterExpressions ?? [:]).isEmpty { return true }
                            if case .expression = node.construction { return true }
                            return false
                        }) else { throw GeometryProofIssue.undefined("A derivation dependency contains a workspace expression.") }
                        let certificateDocument = GeometryDocument(nodes: certifiedNodes)
                        let extra = try evaluator?(certificateDocument) ?? certificateDocument.evaluate()
                        guard extra.values.allSatisfy(finite) else { throw GeometryProofIssue.undefined("A derivation dependency is nonfinite.") }
                        witness.merge(extra) { first, _ in first }
                        certificate = GeometryConstructionCertificate(conclusion: claim.relation, steps: steps, dependencies: certifiedNodes)
                    } catch is CancellationError { throw CancellationError() }
                    catch { notes.append("An auxiliary construction required by the structural derivation is undefined; no certificate is issued: \(error.localizedDescription)") }
                }
                let matches = measurement.residual <= tolerance
                let status: GeometryClaimStatus = certificate == nil ? (matches ? .numericallyConsistent : .counterexample)
                    : (matches ? .constructionIdentity : .numericalMismatch)
                notes.append("The residual is a binary64 check of the recorded configuration; numerical agreement alone is not a universal proof.")
                if status == .numericalMismatch {
                    notes.append("The evaluated coordinates disagree with a construction identity at this tolerance. This is a numerical/implementation diagnostic, not a mathematical disproof of that identity.")
                }
                reports.append(GeometryClaimReport(claim: claim, status: status, residual: measurement.residual, tolerance: tolerance,
                    metric: measurement.metric, rawResidual: measurement.rawResidual, normalizationScale: measurement.scale,
                    witness: witness, certificate: certificate, notes: notes))
            } catch is CancellationError { throw CancellationError() }
            catch {
                let status: GeometryClaimStatus
                if case GeometryProofIssue.degenerate = error { status = .degenerate }
                else if case GeometryError.nonUniqueIntersection = error { status = .degenerate }
                else { status = .undefined }
                reports.append(GeometryClaimReport(claim: claim, status: status, residual: nil, tolerance: tolerance, metric: "undefined",
                    rawResidual: nil, normalizationScale: nil, witness: witness, certificate: nil, notes: [error.localizedDescription]))
            }
        }
        return reports
    }

    /// Replays the explicit rule matcher and compares the exact dependency
    /// snapshot. This does not use approximate numerical agreement as a rule.
    public static func verify(_ certificate: GeometryConstructionCertificate, in document: GeometryDocument) throws -> Bool {
        guard certificate.version == "construction-dag-1" else { return false }
        let nodes = try indexed(document)
        guard let steps = try GeometryConstructionProof(nodes: nodes).derive(certificate.conclusion) else { return false }
        let dependencies = try geometryDependencyNodes(certificate.conclusion.objectIDs + steps.flatMap(\.inputs), byID: nodes)
        guard !dependencies.contains(where: { node in
            if !(node.parameterExpressions ?? [:]).isEmpty { return true }
            if case .expression = node.construction { return true }
            return false
        }) else { return false }
        guard GeometryConstructionCertificate(conclusion: certificate.conclusion, steps: steps, dependencies: dependencies) == certificate else { return false }
        return try GeometryDocument(nodes: dependencies).evaluate().values.allSatisfy(finite)
    }

    private static func indexed(_ document: GeometryDocument) throws -> [String: GeometryNode] {
        guard document.nodes.allSatisfy({ !$0.id.isEmpty }), Set(document.nodes.map(\.id)).count == document.nodes.count else {
            throw GeometryError.invalid("Geometry node identifiers must be nonempty and unique.")
        }
        return Dictionary(uniqueKeysWithValues: document.nodes.map { ($0.id, $0) })
    }
    private static func finite(_ value: GeometryValue) -> Bool {
        switch value {
        case .point(let p): return p.isFinite
        case .line(let l): return [l.a, l.b, l.c].allSatisfy(\.isFinite)
        case .segment(let s): return s.start.isFinite && s.end.isFinite
        case .vector(let s): return s.start.isFinite && s.end.isFinite
        case .angle(let a): return a.first.isFinite && a.vertex.isFinite && a.second.isFinite && a.radians.isFinite
        case .ray(let r): return r.origin.isFinite && r.direction.isFinite
        case .circle(let c): return c.center.isFinite && c.radius.isFinite
        case .polygon(let points): return points.allSatisfy(\.isFinite)
        case .arc(let a): return a.center.isFinite && [a.radius, a.startAngle, a.sweepAngle].allSatisfy(\.isFinite)
        case .conic(let c): return (try? c.validate()) != nil
        }
    }
}

private enum GeometryProofIssue: Error, LocalizedError {
    case degenerate(String), undefined(String)
    var errorDescription: String? { switch self { case .degenerate(let message), .undefined(let message): message } }
}

private struct GeometryClaimMeasurement {
    var residual: Double
    var metric: String
    var rawResidual: Double?
    var scale: Double?
    var notes: [String] = []
    init(_ residual: Double, metric: String, scale: Double?, rawResidual: Double? = nil, notes: [String] = []) throws {
        guard residual.isFinite, residual >= 0 else { throw GeometryProofIssue.undefined("The claim residual is outside finite binary64 range.") }
        self.residual = residual; self.metric = metric
        self.scale = scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let physical = rawResidual ?? self.scale.map { residual * $0 }
        self.rawResidual = physical.flatMap { $0.isFinite ? $0 : nil }
        self.notes = notes
        if self.scale == nil { self.notes.append("The coordinate normalization scale is outside binary64 range; the dimensionless residual remains available.") }
    }
}

private struct GeometryClaimEvaluation {
    let values: [String: GeometryValue]
    let nodes: [String: GeometryNode]

    func measure(_ relation: GeometryClaimRelation, tolerance: Double) throws -> GeometryClaimMeasurement {
        switch relation {
        case .parallelDirections(let a, let b):
            let u = try direction(a), v = try direction(b)
            return try GeometryClaimMeasurement(abs(u.cross(v)), metric: "abs(cross(unitDirection(first), unitDirection(second)))", scale: 1,
                notes: ["Parallel directions include coincident supporting lines and opposite orientations."])
        case .perpendicular(let a, let b):
            let u = try direction(a), v = try direction(b)
            return try GeometryClaimMeasurement(abs(u.dot(v)), metric: "abs(dot(unitDirection(first), unitDirection(second)))", scale: 1)
        case .collinear(let a, let b, let c):
            let first = try point(a), second = try point(b), third = try point(c)
            guard first != second, first != third, second != third else { throw GeometryProofIssue.degenerate("Collinearity checking requires three distinct current points.") }
            let frame = try GeometryClaimScale(pairs: [(second, first), (third, first)])
            let u = frame.vectors[0], v = frame.vectors[1]
            let sine = abs(try unit(u).cross(unit(v)))
            let distance = abs(u.cross(v)) / u.length
            return try GeometryClaimMeasurement(sine, metric: "abs(cross(unit(B-A), unit(C-A)))", scale: frame.physicalScale.map { $0 * v.length },
                rawResidual: frame.physicalScale.map { distance * $0 }, notes: ["rawResidual is C's perpendicular distance to line AB when representable; the tested residual is the angle sine."])
        case .equalLength(let a, let b, let c, let d):
            let frame = try GeometryClaimScale(pairs: [(point(b), point(a)), (point(d), point(c))])
            let first = frame.vectors[0].length, second = frame.vectors[1].length
            guard first > 0, second > 0 else { throw GeometryProofIssue.degenerate("At least one segment has zero length at working precision.") }
            let scale = max(first, second)
            return try GeometryClaimMeasurement(abs(first - second) / scale, metric: "abs(length(AB)-length(CD)) / max(length(AB),length(CD))",
                scale: frame.physicalScale.map { $0 * scale })
        case .midpoint(let m, let a, let b):
            let first = try point(a), second = try point(b), middle = try point(m)
            guard first != second else { throw GeometryProofIssue.degenerate("The midpoint claim has coincident endpoints.") }
            let frame = try GeometryClaimScale(pairs: [(second, first), (middle, first)])
            let base = frame.vectors[0], offset = frame.vectors[1] - base * 0.5
            guard base.length > 0 else { throw GeometryProofIssue.degenerate("The endpoint separation is unresolved at working precision.") }
            return try GeometryClaimMeasurement(offset.length / base.length, metric: "distance(M,(A+B)/2) / length(AB)",
                scale: frame.physicalScale.map { $0 * base.length })
        case .pointOnLine(let p, let l):
            guard case .line(let line)? = values[l] else { throw GeometryError.wrongType(l) }
            let raw = abs(line.signedDistance(to: try point(p)))
            let scale = referenceLength(l, visited: []) ?? 1
            return try GeometryClaimMeasurement(raw / scale, metric: "abs(a*x+b*y+c) / definingReferenceLength(line)", scale: scale,
                notes: ["The line normal has unit length. A transformed or otherwise unavailable defining reference length defaults to one coordinate unit."])
        case .pointOnCircle(let p, let c):
            guard case .circle(let circle)? = values[c] else { throw GeometryError.wrongType(c) }
            guard circle.radius > 0 else { throw GeometryProofIssue.degenerate("A zero-radius circle is degenerate for circle incidence.") }
            let frame = try GeometryClaimScale(pairs: [(point(p), circle.center)], additionalLength: circle.radius)
            let radius = frame.additionalLength, distance = frame.vectors[0].length
            let scale = max(radius, distance)
            guard radius > 0, scale > 0 else { throw GeometryProofIssue.undefined("The circle radius is unresolved at working precision.") }
            return try GeometryClaimMeasurement(abs(distance - radius) / scale, metric: "abs(distance(P,O)-r) / max(distance(P,O),r)",
                scale: frame.physicalScale.map { $0 * scale })
        case .concyclic(let identifiers):
            guard identifiers.count >= 3, identifiers.count <= 64, Set(identifiers).count == identifiers.count else {
                throw GeometryProofIssue.undefined("Concyclicity requires 3...64 distinct point identifiers.")
            }
            let points = try identifiers.map(point)
            for i in points.indices { for j in points.indices where j < i {
                guard points[i] != points[j] else { throw GeometryProofIssue.degenerate("Concyclicity checking requires distinct current points.") }
            } }
            let frame = try GeometryClaimScale(pairs: points.map { ($0, points[0]) })
            let normalized = frame.vectors
            guard let second = normalized.indices.dropFirst().max(by: { normalized[$0].length < normalized[$1].length }) else { throw GeometryProofIssue.degenerate("No circle-defining baseline exists.") }
            guard let third = normalized.indices.filter({ $0 != 0 && $0 != second }).max(by: {
                abs(normalized[second].cross(normalized[$0])) < abs(normalized[second].cross(normalized[$1]))
            }) else { throw GeometryProofIssue.degenerate("No third circle-defining point exists.") }
            let area = abs(normalized[second].cross(normalized[third]))
            guard area > 0 else { throw GeometryProofIssue.degenerate("The points are collinear at working precision and do not define a finite circle.") }
            let circle: GeometryCircle
            do { circle = try GeometryOperations.circumcircle(normalized[0], normalized[second], normalized[third]) }
            catch { throw GeometryProofIssue.undefined("The circumcircle is too ill-conditioned for this numerical check: \(error.localizedDescription)") }
            let roundoffScale = max(1, max(abs(circle.center.x), max(abs(circle.center.y), circle.radius)))
            guard 64 * Double.ulpOfOne * roundoffScale <= tolerance else {
                throw GeometryProofIssue.undefined("The circle is ill-conditioned at the requested tolerance; no numerical verdict is issued.")
            }
            let residual = normalized.map { abs($0.distance(to: circle.center) - circle.radius) }.max() ?? 0
            return try GeometryClaimMeasurement(residual, metric: "maximum radial deviation / maximum coordinate extent from the first point", scale: frame.physicalScale,
                notes: ["The farthest baseline and largest-area third point define the numerical reference circle; all supplied points are checked against it."])
        }
    }

    private func point(_ id: String) throws -> GeometryPoint {
        guard case .point(let point)? = values[id] else { throw GeometryError.wrongType(id) }
        return point
    }
    private func direction(_ id: String) throws -> GeometryPoint {
        switch values[id] {
        case .line(let line): return try unit(line.direction)
        case .segment(let segment): return try unit(GeometryClaimScale(pairs: [(segment.end, segment.start)]).vectors[0])
        case .ray(let ray): return try unit(ray.direction)
        default: throw GeometryError.wrongType(id)
        }
    }
    private func unit(_ vector: GeometryPoint) throws -> GeometryPoint {
        let length = vector.length
        guard length.isFinite, length > 0 else { throw GeometryProofIssue.degenerate("A direction is zero or unresolved at working precision.") }
        return GeometryPoint(x: vector.x / length, y: vector.y / length)
    }
    private func referenceLength(_ id: String, visited: Set<String>) -> Double? {
        guard visited.count < 64, !visited.contains(id), let construction = nodes[id]?.construction else { return nil }
        var next = visited; next.insert(id)
        var result: Double?
        switch construction {
        case .line(let a, let b), .perpendicularBisector(let a, let b): result = try? point(a).distance(to: point(b))
        case .parallel(let base, _), .perpendicular(let base, _), .translate(let base, _, _), .rotate(let base, _, _), .reflect(let base, _):
            result = referenceLength(base, visited: next)
        case .dilate(let base, _, let factor): result = referenceLength(base, visited: next).map { $0 * abs(factor) }
        case .angleBisector(let a, let vertex, let b, _): result = try? max(point(a).distance(to: point(vertex)), point(b).distance(to: point(vertex)))
        default: break
        }
        return result.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}

/// Subtract before scaling whenever possible, preserving small local geometry
/// after a large translation. Opposite huge coordinates use a scaled fallback.
private struct GeometryClaimScale {
    let vectors: [GeometryPoint]
    let physicalScale: Double?
    let additionalLength: Double
    init(pairs: [(GeometryPoint, GeometryPoint)], additionalLength: Double = 0) throws {
        guard additionalLength.isFinite, additionalLength >= 0,
              pairs.allSatisfy({ $0.0.isFinite && $0.1.isFinite }) else { throw GeometryProofIssue.undefined("Nonfinite geometry cannot be normalized.") }
        let direct = pairs.map { $0.0 - $0.1 }
        if direct.allSatisfy(\.isFinite) {
            let extent = max(additionalLength, direct.reduce(0) { max($0, max(abs($1.x), abs($1.y))) })
            let scale = extent > 0 ? extent : 1
            vectors = direct.map { GeometryPoint(x: $0.x / scale, y: $0.y / scale) }
            physicalScale = scale
            self.additionalLength = additionalLength / scale
        } else {
            let base = max(additionalLength, pairs.reduce(0) { max($0, max(max(abs($1.0.x), abs($1.0.y)), max(abs($1.1.x), abs($1.1.y)))) })
            guard base > 0, base.isFinite else { throw GeometryProofIssue.undefined("Geometry normalization failed.") }
            let scaled = pairs.map { GeometryPoint(x: $0.0.x / base - $0.1.x / base, y: $0.0.y / base - $0.1.y / base) }
            let extent = max(additionalLength / base, scaled.reduce(0) { max($0, max(abs($1.x), abs($1.y))) })
            guard extent > 0, extent.isFinite else { throw GeometryProofIssue.undefined("The geometry extent is unresolved.") }
            vectors = scaled.map { GeometryPoint(x: $0.x / extent, y: $0.y / extent) }
            let product = base * extent
            physicalScale = product.isFinite ? product : nil
            self.additionalLength = additionalLength / base / extent
        }
    }
}
