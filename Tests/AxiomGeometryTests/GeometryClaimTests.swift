import XCTest
@testable import AxiomGeometry

final class GeometryClaimTests: XCTestCase {
    private func point(_ id: String, _ x: Double, _ y: Double) -> GeometryNode {
        GeometryNode(id: id, construction: .freePoint(GeometryPoint(x: x, y: y)))
    }
    private func claim(_ relation: GeometryClaimRelation) -> GeometryClaim { GeometryClaim(relation: relation) }

    func testMidpointCertificatesFollowTheActualDAGAndInvalidateOldSnapshots() throws {
        let claims = [claim(.midpoint(point: "M", first: "A", second: "B")),
                      claim(.collinear(first: "A", second: "M", third: "B")),
                      claim(.equalLength(firstStart: "A", firstEnd: "M", secondStart: "M", secondEnd: "B"))]
        var document = GeometryDocument(nodes: [GeometryNode(id: "M", construction: .midpoint("A", "B")), point("B", 4, 2), point("A", 0, 0)], claims: claims)
        let reports = try GeometryProofAssistant.evaluate(claims, in: document)
        XCTAssertTrue(reports.allSatisfy { $0.status == .constructionIdentity && $0.certificate != nil })
        let certificate = try XCTUnwrap(reports.first?.certificate)
        XCTAssertTrue(try GeometryProofAssistant.verify(certificate, in: document))
        XCTAssertEqual(Set(certificate.dependencies.map(\.id)), Set(["A", "B", "M"]))
        try document.movePoint(id: "B", to: GeometryPoint(x: 6, y: -4))
        XCTAssertFalse(try GeometryProofAssistant.verify(certificate, in: document))
        XCTAssertTrue(try GeometryProofAssistant.evaluate(claims, in: document).allSatisfy { $0.status == .constructionIdentity })
        document.nodes[0].construction = .freePoint(GeometryPoint(x: 3, y: -2))
        let coincidentNumericalResult = try GeometryProofAssistant.evaluate(claims, in: document)
        XCTAssertTrue(coincidentNumericalResult.allSatisfy { $0.status == .numericallyConsistent && $0.certificate == nil })
    }

    func testCurrentAgreementAndConstraintMetadataNeverBecomeAUniversalProof() throws {
        var document = GeometryDocument(nodes: [point("A", 0, 0), point("B", 2, 0), point("C", 1, 0),
            point("D", 0, 1), point("E", 2, 1),
            GeometryNode(id: "l", construction: .line(through: "A", and: "B")),
            GeometryNode(id: "m", construction: .line(through: "D", and: "E"))], constraints: [.parallel("l", "m")])
        let collinear = claim(.collinear(first: "A", second: "B", third: "C"))
        let direction = claim(.parallelDirections(first: "l", second: "m"))
        let reports = try GeometryProofAssistant.evaluate([collinear, direction], in: document)
        XCTAssertTrue(reports.allSatisfy { $0.status == .numericallyConsistent && $0.certificate == nil })
        document.nodes[2].construction = .freePoint(GeometryPoint(x: 1, y: 0.5))
        let counterexample = try XCTUnwrap(GeometryProofAssistant.evaluate([collinear], in: document).first)
        XCTAssertEqual(counterexample.status, .counterexample)
        XCTAssertGreaterThan(try XCTUnwrap(counterexample.residual), counterexample.tolerance)
        XCTAssertEqual(counterexample.witness["C"], .point(GeometryPoint(x: 1, y: 0.5)))
    }

    func testDirectionChainsAndIncidenceDoNotCertifyAnUnrelatedPoint() throws {
        let document = GeometryDocument(nodes: [point("A", 0, 0), point("B", 2, 0), point("T", 0, 3), point("U", 1, 4), point("V", 0, 6), point("P", 10, 3),
            GeometryNode(id: "l", construction: .line(through: "A", and: "B")),
            GeometryNode(id: "p", construction: .parallel(line: "l", through: "T")),
            GeometryNode(id: "n", construction: .perpendicular(line: "p", through: "U")),
            GeometryNode(id: "q", construction: .perpendicular(line: "n", through: "V"))])
        let reports = try GeometryProofAssistant.evaluate([
            claim(.parallelDirections(first: "q", second: "l")), claim(.perpendicular(first: "n", second: "l")),
            claim(.pointOnLine(point: "T", line: "p")), claim(.pointOnLine(point: "P", line: "p"))
        ], in: document)
        XCTAssertTrue(reports.prefix(3).allSatisfy { $0.status == .constructionIdentity })
        XCTAssertEqual(reports[3].status, .numericallyConsistent)
        XCTAssertNil(reports[3].certificate)
    }

    func testCircleAndIntersectionIncidencesHaveTraceableRules() throws {
        let document = GeometryDocument(nodes: [point("O", 0, 0), point("A", 2, 0),
            GeometryNode(id: "c", construction: .circle(center: "O", through: "A")),
            GeometryNode(id: "l", construction: .line(through: "O", and: "A")),
            GeometryNode(id: "I", construction: .intersection(first: "c", second: "l", branch: 0)),
            GeometryNode(id: "G", construction: .pointOnCircle(circle: "c", angle: .pi / 2)),
            GeometryNode(id: "H", construction: .pointOnCircle(circle: "c", angle: .pi)),
            GeometryNode(id: "J", construction: .pointOnCircle(circle: "c", angle: 3 * .pi / 2)),
            GeometryNode(id: "circ", construction: .circumcircle("A", "G", "H"))])
        let reports = try GeometryProofAssistant.evaluate([
            claim(.pointOnCircle(point: "I", circle: "c")), claim(.pointOnLine(point: "I", line: "l")),
            claim(.concyclic(points: ["A", "G", "H", "J"])), claim(.pointOnCircle(point: "G", circle: "circ")),
            claim(.equalLength(firstStart: "O", firstEnd: "G", secondStart: "O", secondEnd: "H"))
        ], in: document)
        XCTAssertTrue(reports.allSatisfy { $0.status == .constructionIdentity })
        XCTAssertTrue(reports[0].certificate?.steps.contains(where: { $0.rule == "intersection.circle-incidence" }) == true)
        XCTAssertTrue(reports[2].certificate?.steps.contains(where: { $0.rule == "incidence.common-circle" }) == true)
        for report in reports { XCTAssertTrue(try GeometryProofAssistant.verify(XCTUnwrap(report.certificate), in: document)) }
    }

    func testConcyclicNumericsDetectCounterexamplesAndIllConditioning() throws {
        var document = GeometryDocument(nodes: [point("A", 1, 0), point("B", 0, 1), point("C", -1, 0), point("D", 0, -1)])
        let relation = claim(.concyclic(points: ["A", "B", "C", "D"]))
        XCTAssertEqual(try GeometryProofAssistant.evaluate([relation], in: document).first?.status, .numericallyConsistent)
        document.nodes[3] = point("D", 0, -1.3)
        XCTAssertEqual(try GeometryProofAssistant.evaluate([relation], in: document).first?.status, .counterexample)
        document.nodes = [point("A", 0, 0), point("B", 1, 0), point("C", 2, 0), point("D", 3, 0)]
        XCTAssertEqual(try GeometryProofAssistant.evaluate([relation], in: document).first?.status, .degenerate)
        document.nodes[2] = point("C", 2, 1e-13)
        XCTAssertEqual(try GeometryProofAssistant.evaluate([relation], in: document).first?.status, .undefined)
    }

    func testNormalizationUsesLocalGeometryAndNeverEmitsNonfiniteJSON() throws {
        let equal = claim(.equalLength(firstStart: "A", firstEnd: "B", secondStart: "C", secondEnd: "D"))
        let document = GeometryDocument(nodes: [point("A", 0, 0), point("B", 1, 0), point("C", 1e12, 0), point("D", 1e12 + 2, 0)])
        let report = try XCTUnwrap(GeometryProofAssistant.evaluate([equal], in: document).first)
        XCTAssertEqual(report.status, .counterexample)
        XCTAssertEqual(try XCTUnwrap(report.residual), 0.5, accuracy: 1e-15)
        let huge = GeometryDocument(nodes: [point("A", 1e308, 0), point("B", -1e308, 0), point("C", 0, 0)])
        let hugeReport = try GeometryProofAssistant.evaluate([claim(.collinear(first: "A", second: "B", third: "C"))], in: huge)
        XCTAssertEqual(hugeReport.first?.status, .numericallyConsistent)
        XCTAssertNoThrow(try JSONEncoder().encode(hugeReport))
    }

    func testUndefinedAndDegenerateClaimsDoNotHideOtherIndependentClaims() throws {
        let document = GeometryDocument(nodes: [point("O", 0, 0), point("A", 1, 0), point("B", 2, 0),
            GeometryNode(id: "zero", construction: .circleRadius(center: "O", radius: 0)),
            GeometryNode(id: "unrelated", construction: .midpoint("missing", "alsoMissing"))])
        let reports = try GeometryProofAssistant.evaluate([
            claim(.pointOnCircle(point: "O", circle: "zero")), claim(.pointOnLine(point: "O", line: "A")),
            claim(.collinear(first: "O", second: "A", third: "B")), claim(.pointOnLine(point: "missing", line: "A"))
        ], in: document)
        XCTAssertEqual(reports.map(\.status), [.degenerate, .undefined, .numericallyConsistent, .undefined])
        XCTAssertTrue(reports.filter { [.undefined, .degenerate].contains($0.status) }.allSatisfy { $0.residual == nil && $0.certificate == nil })
        XCTAssertThrowsError(try GeometryProofAssistant.evaluate([], in: document, tolerance: .nan))
    }

    func testClaimPersistenceIsBackwardCompatibleAndValidatesMetadata() throws {
        let original = Data(#"{"nodes":[],"constraints":[]}"#.utf8)
        let old = try JSONDecoder().decode(GeometryDocument.self, from: original)
        XCTAssertNil(old.claims); XCTAssertNil(old.claimTolerance)
        var document = GeometryDocument(nodes: [point("A", 0, 0), point("B", 1, 0), point("M", 0.5, 0)],
            claims: [claim(.midpoint(point: "M", first: "A", second: "B"))], claimTolerance: 1e-7)
        let restored = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(restored, document)
        document.claimTolerance = 0
        XCTAssertThrowsError(try document.evaluate())
        XCTAssertThrowsError(try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document)))
    }
}
