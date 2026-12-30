import Foundation

/// A deliberately small, explicit rule checker. It never consumes numerical
/// residuals, fitted coordinates, or constraint-solver success flags.
struct GeometryConstructionProof {
    let nodes: [String: GeometryNode]

    func derive(_ relation: GeometryClaimRelation) throws -> [GeometryDerivationStep]? {
        switch relation {
        case .midpoint(let m, let a, let b):
            guard isMidpoint(m, of: a, b) else { return nil }
            return [step("midpoint.definition", [m, a, b], "\(m) = (\(a) + \(b))/2",
                         "该点由两端点的中点构造得到。", "The construction defines this point as the average of its endpoints.")]
        case .pointOnLine(let point, let line): return onLine(point, line, visited: [])
        case .pointOnCircle(let point, let circle): return onCircle(point, circle)
        case .parallelDirections(let first, let second), .perpendicular(let first, let second):
            guard let a = direction(first, visited: []), let b = direction(second, visited: []), a.origin == b.origin else { return nil }
            let perpendicular: Bool
            if case .perpendicular = relation { perpendicular = true } else { perpendicular = false }
            guard (a.quarterTurn != b.quarterTurn) == perpendicular else { return nil }
            return unique(a.steps + b.steps + [step(perpendicular ? "direction.perpendicular-chain" : "direction.parallel-chain", [first, second],
                perpendicular ? "direction(\(first)) · direction(\(second)) = 0" : "cross(direction(\(first)), direction(\(second))) = 0",
                "沿平行、垂直或相似构造追溯到同一基准方向；每次垂线构造切换一次直角方向。",
                "Both directions trace to the same base; each perpendicular construction changes the right-angle parity.")])
        case .collinear(let a, let b, let c):
            for (m, first, second) in [(a, b, c), (b, a, c), (c, a, b)] where isMidpoint(m, of: first, second) {
                return [step("midpoint.collinearity", [m, first, second], "\(m) = (\(first) + \(second))/2",
                             "中点是两端点的仿射组合，因而三点共线。", "A midpoint is an affine combination of its endpoints, so the three points are collinear.")]
            }
            for candidate in nodes.keys.sorted() {
                try Task.checkCancellation()
                guard let first = onLine(a, candidate, visited: []), let second = onLine(b, candidate, visited: []),
                      let third = onLine(c, candidate, visited: []) else { continue }
                return unique(first + second + third + [step("incidence.common-line", [a, b, c, candidate], "\(a), \(b), \(c) ∈ \(candidate)",
                    "三点由构造关系位于同一直线上。", "Construction incidences place all three points on the same line.")])
            }
            return nil
        case .equalLength(let a, let b, let c, let d):
            if samePair(a, b, c, d) {
                return [step("length.reflexivity", [a, b, c, d], "|\(a)\(b)| = |\(c)\(d)|",
                             "两侧引用同一条无向线段。", "Both sides refer to the same undirected segment.")]
            }
            for m in Set([a, b]).intersection(Set([c, d])).sorted() {
                guard let first = [a, b].first(where: { $0 != m }), let second = [c, d].first(where: { $0 != m }),
                      isMidpoint(m, of: first, second) else { continue }
                return [step("midpoint.equal-halves", [first, m, second], "|\(first)\(m)| = |\(m)\(second)|",
                             "中点到两端点的位移互为相反数，长度相等。", "The midpoint-to-endpoint displacement vectors are negatives and have equal length.")]
            }
            for candidate in nodes.values.sorted(by: { $0.id < $1.id }) {
                try Task.checkCancellation()
                let center: String
                switch candidate.construction { case .circle(let id, _), .circleRadius(let id, _): center = id; default: continue }
                guard let first = endpoint(opposite: center, in: a, b), let second = endpoint(opposite: center, in: c, d),
                      let firstProof = onCircle(first, candidate.id), let secondProof = onCircle(second, candidate.id) else { continue }
                return unique(firstProof + secondProof + [step("circle.equal-radii", [center, first, second, candidate.id],
                    "|\(center)\(first)| = radius(\(candidate.id)) = |\(center)\(second)|",
                    "两条线段均连接同一圆的圆心与圆上点，因此长度都等于半径。",
                    "Both segments join the same circle's center to points on that circle, so both lengths equal its radius.")])
            }
            return nil
        case .concyclic(let points):
            guard points.count >= 3 else { return nil }
            for candidate in nodes.keys.sorted() {
                try Task.checkCancellation()
                var steps: [GeometryDerivationStep] = []
                var complete = true
                for point in points {
                    guard let proof = onCircle(point, candidate) else { complete = false; break }
                    steps += proof
                }
                if complete {
                    return unique(steps + [step("incidence.common-circle", points + [candidate], "\(points.joined(separator: ", ")) ∈ \(candidate)",
                        "所有点由构造关系位于同一个圆上。", "Construction incidences place every point on the same circle.")])
                }
            }
            return nil
        }
    }

    private struct IncidenceKey: Hashable { var point: String; var line: String }
    private func onLine(_ point: String, _ line: String, visited: Set<IncidenceKey>) -> [GeometryDerivationStep]? {
        let key = IncidenceKey(point: point, line: line)
        guard visited.count < 64, !visited.contains(key), isLine(line, visited: []), let p = nodes[point], let l = nodes[line] else { return nil }
        var next = visited; next.insert(key)
        switch l.construction {
        case .line(let a, let b) where point == a || point == b:
            return [step("line.defining-point", [line, a, b], "\(point) ∈ line(\(a), \(b))",
                         "直线通过构造时指定的两个点。", "A line contains each of its two defining points.")]
        case .parallel(_, let through), .perpendicular(_, let through):
            if point == through {
                return [step("line.through-point", [line, point], "\(point) ∈ \(line)",
                             "平行线或垂线构造明确指定经过该点。", "The parallel or perpendicular construction explicitly passes through this point.")]
            }
        case .angleBisector(_, let vertex, _, _) where point == vertex:
            return [step("angle-bisector.vertex", [line, point], "\(point) ∈ \(line)",
                         "角平分线通过该角的顶点。", "The angle bisector passes through its vertex.")]
        case .perpendicularBisector(let a, let b) where isMidpoint(point, of: a, b):
            return [step("perpendicular-bisector.midpoint", [line, point, a, b], "\(point) ∈ \(line)",
                         "垂直平分线经过这两个端点的中点。", "The perpendicular bisector passes through the midpoint of its defining endpoints.")]
        default: break
        }
        switch p.construction {
        case .pointOnLine(let source, _) where source == line:
            return [step("line.glider", [point, line], "\(point) ∈ \(line)",
                         "该点是此直线上的滑动点。", "This point is parameterized on the specified line.")]
        case .intersection(let first, let second, _) where first == line || second == line:
            return [step("intersection.line-incidence", [point, first, second], "\(point) ∈ \(first) ∩ \(second)",
                         "已定义的交点属于参与构造的两个对象。", "A defined intersection belongs to both of its parent objects.")]
        case .pointOnSegment(let segment, _):
            if case .segment(let a, let b)? = nodes[segment]?.construction,
               case .line(let c, let d) = l.construction, samePair(a, b, c, d) {
                return [step("segment-glider.supporting-line", [point, segment, line, a, b], "\(point) ∈ segment(\(a), \(b)) ⊂ \(line)",
                             "线段滑动点位于同一对端点确定的直线上。", "A segment glider belongs to the line determined by the same endpoint pair.")]
            }
        case .midpoint(let a, let b):
            if let first = onLine(a, line, visited: next), let second = onLine(b, line, visited: next) {
                return unique(first + second + [step("line.midpoint-closure", [point, a, b, line], "\(point) = (\(a) + \(b))/2 ∈ \(line)",
                    "同一直线上两点的中点仍在该直线上。", "The midpoint of two points on a line remains on that line.")])
            }
        default: break
        }
        return nil
    }

    private func onCircle(_ point: String, _ circle: String) -> [GeometryDerivationStep]? {
        guard isCircle(circle, visited: []), let p = nodes[point], let c = nodes[circle] else { return nil }
        switch c.construction {
        case .circle(let center, let through) where point == through:
            return [step("circle.defining-point", [circle, center, through], "|\(center)\(point)| = radius(\(circle))",
                         "圆的半径由圆心到这个经过点的距离定义。", "The circle's radius is defined by the distance from its center to this through-point.")]
        case .circumcircle(let a, let b, let d) where [a, b, d].contains(point):
            return [step("circumcircle.defining-point", [circle, a, b, d], "\(point) ∈ circumcircle(\(a), \(b), \(d))",
                         "非共线三点的外接圆经过这三个点。", "The circumcircle of three noncollinear points contains all three defining points.")]
        default: break
        }
        switch p.construction {
        case .pointOnCircle(let source, _) where source == circle:
            return [step("circle.glider", [point, circle], "\(point) ∈ \(circle)",
                         "圆周滑动点由圆心加上半径乘单位方向向量定义。", "A circle glider is its center plus the radius times a unit direction vector.")]
        case .intersection(let first, let second, _) where first == circle || second == circle:
            return [step("intersection.circle-incidence", [point, first, second], "\(point) ∈ \(first) ∩ \(second)",
                         "已定义的交点属于参与构造的两个对象。", "A defined intersection belongs to both of its parent objects.")]
        default: return nil
        }
    }

    private enum DirectionOrigin: Equatable { case endpointPair(String, String), object(String) }
    private struct DirectionDerivation { var origin: DirectionOrigin; var quarterTurn: Bool; var steps: [GeometryDerivationStep] }
    private func direction(_ id: String, visited: Set<String>) -> DirectionDerivation? {
        guard visited.count < 64, !visited.contains(id), let node = nodes[id] else { return nil }
        var next = visited; next.insert(id)
        switch node.construction {
        case .line(let a, let b), .segment(let a, let b), .ray(let a, let b):
            let pair = [a, b].sorted()
            return DirectionDerivation(origin: .endpointPair(pair[0], pair[1]), quarterTurn: false,
                steps: [step("direction.endpoint-pair", [id, a, b], "direction(\(id)) ∥ (\(b) − \(a))",
                             "直线、线段或射线的方向由同一对端点确定。", "The line, segment, or ray direction is determined by its endpoint pair.")])
        case .parallel(let base, _), .perpendicular(let base, _):
            guard var result = direction(base, visited: next) else { return nil }
            let turned: Bool
            if case .perpendicular = node.construction { turned = true } else { turned = false }
            if turned { result.quarterTurn.toggle() }
            result.steps.append(step(turned ? "direction.perpendicular-construction" : "direction.parallel-construction", [id, base],
                turned ? "direction(\(id)) ⟂ direction(\(base))" : "direction(\(id)) ∥ direction(\(base))",
                turned ? "垂线构造将法向与方向互换，形成直角。" : "平行线构造保留原直线的法向。",
                turned ? "A perpendicular construction exchanges the normal and direction, producing a right angle." : "A parallel construction preserves its parent's normal direction."))
            return result
        case .perpendicularBisector(let a, let b):
            let pair = [a, b].sorted()
            return DirectionDerivation(origin: .endpointPair(pair[0], pair[1]), quarterTurn: true,
                steps: [step("direction.perpendicular-bisector", [id, a, b], "direction(\(id)) ⟂ (\(b) − \(a))",
                             "垂直平分线的法向平行于端点间位移。", "The perpendicular bisector's normal is parallel to the endpoint displacement.")])
        case .translate(let parent, _, _), .dilate(let parent, _, _):
            guard var result = direction(parent, visited: next) else { return nil }
            result.steps.append(step("direction.translation-dilation", [id, parent], "direction(\(id)) ∥ direction(\(parent))",
                "平移或非零位似保留无向的平行方向。", "Translation and nonzero dilation preserve undirected parallel directions."))
            return result
        default:
            return DirectionDerivation(origin: .object(id), quarterTurn: false, steps: [])
        }
    }

    private func isLine(_ id: String, visited: Set<String>) -> Bool {
        guard visited.count < 64, !visited.contains(id), let construction = nodes[id]?.construction else { return false }
        var next = visited; next.insert(id)
        switch construction {
        case .line, .parallel, .perpendicular, .perpendicularBisector, .angleBisector: return true
        case .translate(let parent, _, _), .rotate(let parent, _, _), .reflect(let parent, _), .dilate(let parent, _, _): return isLine(parent, visited: next)
        default: return false
        }
    }
    private func isCircle(_ id: String, visited: Set<String>) -> Bool {
        guard visited.count < 64, !visited.contains(id), let construction = nodes[id]?.construction else { return false }
        var next = visited; next.insert(id)
        switch construction {
        case .circle, .circleRadius, .circumcircle: return true
        case .translate(let parent, _, _), .rotate(let parent, _, _), .reflect(let parent, _), .dilate(let parent, _, _): return isCircle(parent, visited: next)
        default: return false
        }
    }
    private func isMidpoint(_ m: String, of a: String, _ b: String) -> Bool {
        guard case .midpoint(let first, let second)? = nodes[m]?.construction else { return false }
        return samePair(a, b, first, second)
    }
    private func samePair(_ a: String, _ b: String, _ c: String, _ d: String) -> Bool { (a == c && b == d) || (a == d && b == c) }
    private func endpoint(opposite center: String, in a: String, _ b: String) -> String? { a == center ? b : b == center ? a : nil }
    private func unique(_ steps: [GeometryDerivationStep]) -> [GeometryDerivationStep] {
        steps.reduce(into: []) { result, step in if !result.contains(step) { result.append(step) } }
    }
    private func step(_ rule: String, _ inputs: [String], _ statement: String, _ chinese: String, _ english: String) -> GeometryDerivationStep {
        GeometryDerivationStep(rule: rule, inputs: inputs, statement: statement, explanationChinese: chinese, explanationEnglish: english)
    }
}
