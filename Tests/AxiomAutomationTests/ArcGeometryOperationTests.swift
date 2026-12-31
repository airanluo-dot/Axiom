import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
import AxiomDocument
@testable import AxiomAutomation

final class ArcGeometryOperationTests: XCTestCase {
    private func evaluate(_ source: String, variables: [String: Double] = [:]) throws -> MathValue {
        let result = try AutomationService().execute(.init(operation: "evaluate", arguments: [
            "expression": .string(source), "variables": .object(variables.mapValues(JSONValue.number))]))
        return try result["value"].decode(MathValue.self)
    }
    private func expected(_ source: String) throws -> MathValue { try MathEngine().evaluate(source) }

    func testTypedArcPointAndExactSquaredRadiusAuditRegressions() throws {
        XCTAssertEqual(try evaluate("intersections((1,0),arcCenter((0,0),(1,0),(0,1),true))"), try expected("[(1,0)]"))
        XCTAssertEqual(try evaluate("intersections(arcCenter((0,0),(1,0),(0,1),true),(0,1))"), try expected("[(0,1)]"))
        XCTAssertEqual(try evaluate("intersections(arcCenter((0,0),(1,1),(-1,1),true),line((0,1),(1,1)))"), try expected("[(-1,1),(1,1)]"))
        XCTAssertEqual(try evaluate("intersections(arc((1,0),(0,-1),(0,1)),line((0,0),(1,0)))"), try expected("[(-1,0),(1,0)]"))
    }

    func testTypedArcCoordinatesStayDistinctAcrossOneDisplayCoordinate() throws {
        let source = "intersections(arcCenter((1,0),(1+1e-30,0),(1-1e-30,0),true),line((0,0),(1,0)))"
        let result = try evaluate(source)
        XCTAssertEqual(result, try expected("[(1-1e-30,0),(1+1e-30,0)]"))
        XCTAssertTrue(result.isExact)
        XCTAssertNotEqual(try result.requireList()[0], try result.requireList()[1])
    }

    func testRationalUnitCircleTinyGapAndTinyOverlapAreNotAngularTolerances() throws {
        // P(t)=((1-t^2)/(1+t^2),2t/(1+t^2)) lies exactly on the unit
        // circle. Positive t orders these points counterclockwise in (0,pi).
        func p(_ t: String) -> String { "((1-(\(t))^2)/(1+(\(t))^2),2*(\(t))/(1+(\(t))^2))" }
        let a = "arcCenter((0,0),\(p("1/3")),\(p("1/2")),true)"
        let gap = "arcCenter((0,0),\(p("1/2+1e-30")),\(p("2/3")),true)"
        let overlap = "arcCenter((0,0),\(p("1/2-1e-30")),\(p("2/3")),true)"
        XCTAssertEqual(try evaluate("intersections(\(a),\(gap))"), .list([]))
        XCTAssertThrowsError(try evaluate("intersections(\(a),\(overlap))")) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected positive-length overlap, got \(error)") }
        }
    }

    func testActualBinary64TauAndNextUpHaveDifferentCoverage() throws {
        let p = "((1-1e-34)/(1+1e-34),-2e-17/(1+1e-34))"
        let expression = "intersections(\(p),arcRadians((0,0),1,0,s))"
        XCTAssertEqual(try evaluate(expression, variables: ["s": 2 * Double.pi]), .list([]))
        let included = try evaluate(expression, variables: ["s": (2 * Double.pi).nextUp]).requireList()
        XCTAssertEqual(included.count, 1)
        XCTAssertEqual(try XCTUnwrap(included.first?.pointValue).y.requireReal(), -2e-17)
    }

    func testTypedArcGliderLengthTransformsAndLiteralRoundTrip() throws {
        let quarter = "arcCenter((0,0),(1,0),(0,1),true)"
        XCTAssertEqual(try evaluate("glider(\(quarter),0)"), try expected("(1,0)"))
        XCTAssertEqual(try evaluate("glider(\(quarter),1)"), try expected("(0,1)"))
        XCTAssertEqual(try evaluate("length(\(quarter))").requireReal(), Double.pi / 2)
        let image = "translate(reflect(dilate(\(quarter),(0,0),-2),lineCoefficients(0,1,0)),(3,4))"
        let value = try evaluate(image)
        let source = try WorkspaceActions.literal(value)
        XCTAssertEqual(try evaluate(source), value)
        XCTAssertEqual(try evaluate("glider(\(source),0)"), try expected("(1,4)"))
        XCTAssertEqual(try evaluate("glider(\(source),1)"), try expected("(3,6)"))
        XCTAssertEqual(try evaluate("length(arcRadians((0,0),1,0,14))").requireReal(), 14)

        // Workspace literals preserve approximate inputs as their stored
        // binary64 values, including affine provenance and its exactness cap.
        let approximate = try evaluate("reflect(arcCenter((0,0),(r,0),(0,r),true),lineCoefficients(3,4,-5))", variables: ["r": 0.1])
        XCTAssertFalse(approximate.isExact)
        XCTAssertEqual(try evaluate(WorkspaceActions.literal(approximate)), approximate)
    }

    func testSharedWorkspaceGeometryKeepsArcEndpointsAfterReopening() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "o", construction: .freePoint(.init(x: 0, y: 0))),
            GeometryNode(id: "e", construction: .freePoint(.init(x: 1, y: 0))),
            GeometryNode(id: "n", construction: .freePoint(.init(x: 0, y: 1))),
            GeometryNode(id: "a", construction: .arc(center: "o", start: "e", end: "n", counterclockwise: true), symbol: "A"),
            GeometryNode(id: "axis", construction: .line(through: "o", and: "n")),
            GeometryNode(id: "hit", construction: .intersection(first: "a", second: "axis", branch: 0), symbol: "P")
        ])
        let block = MathBlock(kind: .geometry, source: try WorkspaceGeometryBindings.encode(geometry))
        let document = WorkspaceDocument(blocks: [block])
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        let engine = try WorkspaceEvaluator.makeEngine(reopened).0
        XCTAssertNotNil(try engine.evaluate("A").geometryValue?.arcSource)
        let north = MathValue.point(try MathPoint([.real(0), .real(1)]))
        let east = MathValue.point(try MathPoint([.real(1), .real(0)]))
        XCTAssertEqual(try engine.evaluate("P"), north)
        XCTAssertEqual(try engine.evaluate("glider(A,1)"), north)
        XCTAssertEqual(try engine.evaluate("intersections(A,line((0,0),(1,0)))"), .list([east]))
        XCTAssertFalse(try engine.evaluate("A").isExact)

        // Stored JSON doubles keep their binary64 type. Explicit mathematical
        // source remains exact and must retain the original exact assertions.
        var exactGeometry = geometry
        for index in 0..<3 {
            guard case .freePoint(let point) = exactGeometry.nodes[index].construction else { continue }
            exactGeometry.nodes[index].parameterExpressions = ["x": String(Int(point.x)), "y": String(Int(point.y))]
        }
        let exactBlock = MathBlock(kind: .geometry, source: try WorkspaceGeometryBindings.encode(exactGeometry))
        let exactDocument = try DocumentCodec.decode(DocumentCodec.encode(WorkspaceDocument(blocks: [exactBlock])))
        let exactEngine = try WorkspaceEvaluator.makeEngine(exactDocument).0
        XCTAssertTrue(try exactEngine.evaluate("A").isExact)
        XCTAssertEqual(try exactEngine.evaluate("P"), try expected("(0,1)"))
        XCTAssertEqual(try exactEngine.evaluate("glider(A,1)"), try expected("(0,1)"))
        XCTAssertEqual(try exactEngine.evaluate("intersections(A,line((0,0),(1,0)))"), try expected("[(1,0)]"))
    }

    func testSourceMidpointProvesZeroCoordinatesBeforeTrigonometricProjection() throws {
        let diagonal = try XCTUnwrap(evaluate("glider(arcCenter((0,0),(1,1),(-1,1),true),1/2)").pointValue)
        XCTAssertEqual(diagonal.x, .integer(0))
        XCTAssertEqual(try diagonal.y.requireReal(), 1.4142135623730951)
        for (source, answer) in [
            ("arcCenter((0,0),(3,4),(-3,4),true)", "(0,5)"),
            ("arcCenter((0,0),(3,4),(-3,4),false)", "(0,-5)"),
            ("arcCenter((0,0),(3,4),(-3,-4),true)", "(-4,3)"),
            ("arcCenter((-5,0),(-1,3),(-1,-3),false)", "(0,0)"),
            ("arcCenter((0,0),(3,4),(3,4),true)", "(3,4)")
        ] {
            XCTAssertEqual(try evaluate("glider(\(source),1/2)"), try expected(answer), source)
        }
    }

    func testArcLiteralAndDocumentActionRetainBuiltinConstructionUnderOverrides() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(source: "arc(a,b,c)=a"),
            MathBlock(source: "arcCenter(a,b,c,d)=a"),
            MathBlock(source: "arcAffine(a,b,c,d)=a"),
            MathBlock(source: "matrix(a)=a")
        ])
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        XCTAssertEqual(try engine.evaluate("arc((1,0),(0,1),(-1,0))"), try expected("(1,0)"))
        XCTAssertEqual(try engine.evaluate("arcCenter((0,0),(1,0),(0,1),true)"), try expected("(0,0)"))
        XCTAssertEqual(try engine.evaluate("arcAffine(1,2,3,true)"), .integer(1))
        XCTAssertEqual(try engine.evaluate("matrix([1,2])"), try expected("[1,2]"))
        for source in [
            "builtin(arc,(1,0),(3/5,4/5),(0,1))",
            "builtin(arcCenter,(0,0),(1,0),(0,1),true)",
            "translate(builtin(arcCenter,(0,0),(1,0),(0,1),true),(3,4))"
        ] {
            let value = try engine.evaluate(source)
            let literal = try WorkspaceActions.literal(value)
            XCTAssertTrue(literal.hasPrefix("builtin(arc"))
            XCTAssertEqual(try engine.evaluate(literal), value)
            let edited = try WorkspaceEvaluator.performAction("A -> " + source, in: document)
            let reopened = try DocumentCodec.decode(DocumentCodec.encode(edited))
            XCTAssertEqual(try WorkspaceEvaluator.makeEngine(reopened).0.evaluate("A"), value)
        }
    }

    func testUnequalApproximateEndpointsAndOriginalDomainFailuresAreExplicit() throws {
        XCTAssertThrowsError(try evaluate("arcCenter((0,0),(a,0),(0,2*a),true)", variables: ["a": 1e-12])) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
        XCTAssertThrowsError(try evaluate("intersections(arcCenter((0,0),(1,0),(0,1),true),line((0,0),(1/0,1)))"))
        XCTAssertThrowsError(try evaluate("intersections(arcRadians((0,0),1,0,1e-5000),line((0,0),(1,0)))")) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
