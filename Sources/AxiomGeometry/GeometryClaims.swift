import Foundation

/// Assertions refer to construction identifiers, not display labels.
/// parallelDirections permits coincident lines and opposite orientations.
public enum GeometryClaimRelation: Codable, Equatable, Sendable {
    case collinear(first: String, second: String, third: String)
    case parallelDirections(first: String, second: String)
    case perpendicular(first: String, second: String)
    case equalLength(firstStart: String, firstEnd: String, secondStart: String, secondEnd: String)
    case pointOnLine(point: String, line: String)
    case pointOnCircle(point: String, circle: String)
    case midpoint(point: String, first: String, second: String)
    case concyclic(points: [String])

    public var objectIDs: [String] {
        switch self {
        case .collinear(let a, let b, let c): return [a, b, c]
        case .parallelDirections(let a, let b), .perpendicular(let a, let b): return [a, b]
        case .equalLength(let a, let b, let c, let d): return [a, b, c, d]
        case .pointOnLine(let point, let line), .pointOnCircle(let point, let line): return [point, line]
        case .midpoint(let point, let a, let b): return [point, a, b]
        case .concyclic(let points): return points
        }
    }
}

public struct GeometryClaim: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var relation: GeometryClaimRelation
    public init(id: String = UUID().uuidString, label: String = "", relation: GeometryClaimRelation) {
        self.id = id; self.label = label; self.relation = relation
    }
    private enum CodingKeys: CodingKey { case id, label, relation }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        label = try values.decodeIfPresent(String.self, forKey: .label) ?? ""
        relation = try values.decode(GeometryClaimRelation.self, forKey: .relation)
    }
}

public enum GeometryClaimStatus: String, Codable, Sendable {
    /// A symbolic rule matched the actual construction DAG. This is conditional
    /// on the recorded inputs continuing to define nondegenerate objects.
    case constructionIdentity
    /// Only the current binary64 configuration has been checked.
    case numericallyConsistent
    /// Current coordinates exceed the numerical tolerance; not an exact proof.
    case counterexample
    case degenerate
    case undefined
    /// A construction identity exists, but its evaluated coordinates disagree.
    case numericalMismatch
}

public struct GeometryDerivationStep: Codable, Equatable, Sendable {
    public var rule: String
    public var inputs: [String]
    public var statement: String
    public var explanationChinese: String
    public var explanationEnglish: String
    public init(rule: String, inputs: [String], statement: String, explanationChinese: String, explanationEnglish: String) {
        self.rule = rule; self.inputs = inputs; self.statement = statement
        self.explanationChinese = explanationChinese; self.explanationEnglish = explanationEnglish
    }
}

/// An auditable construction derivation, not a general-purpose theorem-prover
/// proof format. No rule is inferred from a small numerical residual.
public struct GeometryConstructionCertificate: Codable, Equatable, Sendable {
    public let version: String
    public let conclusion: GeometryClaimRelation
    public let steps: [GeometryDerivationStep]
    public let dependencies: [GeometryNode]
    public let conditions: [String]
    init(conclusion: GeometryClaimRelation, steps: [GeometryDerivationStep], dependencies: [GeometryNode]) {
        version = "construction-dag-1"
        self.conclusion = conclusion; self.steps = steps; self.dependencies = dependencies
        conditions = [
            "All referenced constructions must remain defined and nondegenerate in the Euclidean plane.",
            "The certificate concerns ideal Euclidean construction semantics; it does not certify floating-point coordinate accuracy or existence for every free-input configuration.",
            "This certificate follows construction definitions and listed identities; numerical constraints are not axioms.",
            "A changed dependency invalidates this certificate; evaluate the claim again after editing the document."
        ]
    }
}

public struct GeometryClaimReport: Codable, Sendable, Identifiable {
    public var id: String { claim.id }
    public let claim: GeometryClaim
    public let status: GeometryClaimStatus
    /// Dimensionless residual compared directly with tolerance; metric explains
    /// its normalization. nil denotes an undefined or degenerate evaluation.
    public let residual: Double?
    public let tolerance: Double
    public let metric: String
    /// Coordinate-length residual when representable. For direction predicates,
    /// this equals the dimensionless residual and normalizationScale is one.
    public let rawResidual: Double?
    public let normalizationScale: Double?
    public let witness: [String: GeometryValue]
    public let certificate: GeometryConstructionCertificate?
    public let notes: [String]
}

extension GeometryConstruction {
    var dependencyIDs: [String] {
        switch self {
        case .freePoint, .conic, .expression: return []
        case .line(let a, let b), .segment(let a, let b), .vector(let a, let b), .ray(let a, let b), .circle(let a, let b),
             .midpoint(let a, let b), .perpendicular(let a, let b), .parallel(let a, let b), .perpendicularBisector(let a, let b): return [a, b]
        case .circleRadius(let center, _), .pointOnLine(let center, _), .pointOnSegment(let center, _), .pointOnCircle(let center, _),
             .pointOnConic(let center, _, _): return [center]
        case .angleBisector(let a, let b, let c, _), .angle(let a, let b, let c, _), .circumcircle(let a, let b, let c), .arc(let a, let b, let c, _): return [a, b, c]
        case .intersection(let a, let b, _): return [a, b]
        case .polygon(let points): return points
        case .translate(let object, _, _): return [object]
        case .rotate(let object, let center, _), .reflect(let object, let center), .dilate(let object, let center, _): return [object, center]
        }
    }
}

func geometryDependencyNodes(_ roots: [String], byID: [String: GeometryNode]) throws -> [GeometryNode] {
    var visited: Set<String> = [], visiting: Set<String> = [], ordered: [GeometryNode] = []
    func visit(_ id: String) throws {
        try Task.checkCancellation()
        if visited.contains(id) { return }
        guard !visiting.contains(id) else { throw GeometryError.cyclicDependency(id) }
        guard let node = byID[id] else { throw GeometryError.missingObject(id) }
        guard visiting.count < 512 else { throw GeometryError.invalid("The geometry dependency depth exceeds 512.") }
        visiting.insert(id)
        for dependency in node.construction.dependencyIDs { try visit(dependency) }
        visiting.remove(id); visited.insert(id); ordered.append(node)
    }
    for root in roots { try visit(root) }
    return ordered
}
