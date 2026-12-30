import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation

final class GeometryBindingTests: XCTestCase {
    private func block(_ geometry: GeometryDocument) throws -> MathBlock {
        MathBlock(kind: .geometry, title: "Construction", source: try WorkspaceGeometryBindings.encode(geometry))
    }
    private func fixture(radius: String = "r") -> GeometryDocument {
        GeometryDocument(nodes: [
            GeometryNode(id: "a", label: "A", construction: .freePoint(.init(x: 0, y: 0)), symbol: "A", parameterExpressions: ["x": "1/3", "y": "0"]),
            GeometryNode(id: "b", label: "B", construction: .freePoint(.init(x: 1, y: 0)), symbol: "B", parameterExpressions: ["x": "4/3", "y": "0"]),
            GeometryNode(id: "s", construction: .segment(from: "a", to: "b"), symbol: "S"),
            GeometryNode(id: "c", label: "Circle", construction: .circleRadius(center: "a", radius: 1), symbol: "C", parameterExpressions: ["radius": radius])
        ])
    }
    func testForwardGeometryMeasurementsUseTheDocumentResolver() throws {
        let geometry = try block(fixture())
        let document = WorkspaceDocument(blocks: [MathBlock(source: "answer=C.radius+S.length"), geometry, MathBlock(source: "r=2", isValueDefinition: true)])
        let engine = try WorkspaceEvaluator.makeEngine(document).0
        XCTAssertEqual(try engine.evaluate("answer"), .integer(3))
        XCTAssertEqual(try engine.evaluate("A.x"), try engine.evaluate("1/3"))
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: geometry.id, in: document)
        XCTAssertEqual(snapshot.bindings["C"]?.geometryValue?.radius, .integer(2))
        XCTAssertEqual(snapshot.values["s"], try engine.evaluate("segment((1/3,0),(4/3,0))"))
        XCTAssertTrue(snapshot.renderErrors.isEmpty)
        let reopened = try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(reopened).0.evaluate("answer"), .integer(3))
    }
    func testCoordinateEquationsRequireExplicitAssignmentBeforeGeometryUsesThem() throws {
        let geometry = try block(fixture())
        let relation = MathBlock(source: "r=2")
        XCTAssertNil(WorkspaceEvaluator.definition(relation))
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [geometry, relation]))) { error in
            XCTAssertTrue(error.localizedDescription.contains("r"))
        }
        var assignment = relation
        assignment.isValueDefinition = true
        XCTAssertEqual(WorkspaceEvaluator.definition(assignment)?.name, "r")
        let document = WorkspaceDocument(blocks: [geometry, assignment])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(document).0.evaluate("C.radius"), .integer(2))
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        XCTAssertEqual(reopened.blocks[1].isValueDefinition, true)
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(reopened).0.evaluate("C.radius"), .integer(2))
        for name in ["x", "y", "z", "r", "rho"] {
            let equation = MathBlock(source: name + "=2")
            XCTAssertNil(WorkspaceEvaluator.definition(equation))
            var explicit = equation
            explicit.isValueDefinition = true
            XCTAssertEqual(WorkspaceEvaluator.definition(explicit)?.name, name)
        }
    }
    func testQualifiedConstructorsAndFunctionParametersKeepTheirMeanings() throws {
        let geometry = try block(fixture(radius: "f(k)"))
        let document = WorkspaceDocument(blocks: [geometry, MathBlock(source: "circle(x,y)=x+y"), MathBlock(source: "f(t)=t/2"), MathBlock(source: "k=6")])
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(document).0.evaluate("C.radius"), .integer(3))
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(document).0.evaluate("circle(1,2)"), .integer(3))
    }
    func testCyclesMissingNamesAndNamespaceCollisionsFailExplicitly() throws {
        let geometry = try block(fixture())
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [geometry, MathBlock(source: "r=C.radius+1", isValueDefinition: true)]))) { error in
            XCTAssertTrue(error.localizedDescription.lowercased().contains("cyclic"))
        }
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [try block(fixture(radius: "missingRadius"))]))) { error in
            XCTAssertTrue(error.localizedDescription.contains("missingRadius"))
        }
        XCTAssertThrowsError(try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [geometry, MathBlock(source: "r=2", isValueDefinition: true)], variables: ["A": 2])))
    }
    func testAgentPropertiesAndParameterMutationUseExactValues() throws {
        let geometry = fixture(), service = AutomationService()
        let document = WorkspaceDocument(blocks: [MathBlock(source: "r=2", isValueDefinition: true)])
        let value = try service.execute(.init(operation: "geometry", arguments: ["op": .string("property"), "geometry": .from(geometry), "document": .from(document), "id": .string("c"), "property": .string("radius")]))
        XCTAssertEqual(try value["value"].decode(MathValue.self), .integer(2))
        XCTAssertEqual(value["exact"].boolValue, true)
        let changed = try service.execute(.init(operation: "geometry", arguments: ["op": .string("setParameter"), "geometry": .from(geometry), "document": .from(document), "id": .string("c"), "parameter": .string("radius"), "expression": .string("r+1/3")])).decode(GeometryDocument.self)
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(changed, in: document)
        XCTAssertEqual(snapshot.values["c"]?.geometryValue?.radius, try MathEngine().evaluate("7/3"))
        XCTAssertEqual(geometry.nodes.last?.parameterExpressions?["radius"], "r")
        XCTAssertThrowsError(try WorkspaceGeometryEvaluator.movingPoint("a", to: .init(x: 4, y: 2), in: geometry, workspace: document))
    }
    func testActionsModifyTheSharedGeometryNodeAndKeepExactCoordinates() throws {
        let geometry = try block(fixture()), document = WorkspaceDocument(blocks: [geometry, MathBlock(source: "r=2", isValueDefinition: true)])
        let changed = try WorkspaceEvaluator.performAction("A -> (2/7,3/7)", in: document)
        let updated = try WorkspaceGeometryBindings.decode(changed.blocks[0])
        XCTAssertEqual(updated.nodes[0].id, "a")
        XCTAssertEqual(updated.nodes[0].symbol, "A")
        XCTAssertNil(updated.nodes[0].parameterExpressions)
        let engine = try WorkspaceEvaluator.makeEngine(changed).0
        XCTAssertEqual(try engine.evaluate("C.center"), try engine.evaluate("(2/7,3/7)"))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("A -> 42", in: document))
        XCTAssertEqual(try WorkspaceGeometryBindings.decode(document.blocks[0]).nodes[0].parameterExpressions?["x"], "1/3")
    }
    func testTypedPlanarPlotsHonorViewportAndRetainPolygonFill() throws {
        let engine = MathEngine(), bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -1, yMax: 1)
        let line = try engine.evaluate("line((-1e308,-1e308),(1e308,1e308))")
        let geometry = try PlanarPrimitiveGeometry.render(line, bounds: bounds)
        let endpoints = try XCTUnwrap(geometry.curve2D?.segments.first)
        XCTAssertEqual(Set(endpoints.map { "\($0.x),\($0.y)" }), Set(["-1.0,-1.0", "1.0,1.0"]))
        XCTAssertNil(geometry.curve2D?.parameters)
        let empty = try PlanarPrimitiveGeometry.render(engine.evaluate("line((0,3),(1,3))"), bounds: bounds)
        XCTAssertTrue(try PrimitivePlotLayout(empty).coordinates.isEmpty)
        let polygon = try PlanarPrimitiveGeometry.render(engine.evaluate("polygon([(0,0),(2,0),(0,3)])"), bounds: bounds)
        XCTAssertEqual(polygon.region2D?.polygons.first?.count, 3)
        XCTAssertEqual(polygon.curve2D?.segments.first?.count, 4)
        let response = try AutomationService().execute(.init(operation: "plot2d", arguments: ["expression": .string("line((0,0),(1,1))"), "bounds": .from(PlotBounds2D(xMin: 2, xMax: 3, yMin: 2, yMax: 3))]))
        let result = try response["primitive"].decode(PrimitivePlotResult.self)
        XCTAssertEqual(result.series.members.first?.geometry?.curve2D?.segments.first, [Point2D(x: 2, y: 2), Point2D(x: 3, y: 3)])
    }
    func testDynamicClaimsDoNotIssueContextFreeCertificates() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "a", construction: .freePoint(.init(x: 0, y: 0)), parameterExpressions: ["x": "t"]),
            GeometryNode(id: "b", construction: .freePoint(.init(x: 2, y: 0))),
            GeometryNode(id: "m", construction: .midpoint("a", "b"))
        ])
        let claim = GeometryClaim(relation: .midpoint(point: "m", first: "a", second: "b"))
        let report = try XCTUnwrap(WorkspaceGeometryEvaluator.claims([claim], in: geometry, workspace: WorkspaceDocument(variables: ["t": 4])).first)
        XCTAssertEqual(report.status, .numericallyConsistent)
        XCTAssertNil(report.certificate)
        let literal = GeometryDocument(nodes: geometry.nodes.map { node in var copy = node; copy.parameterExpressions = nil; return copy })
        XCTAssertEqual(try GeometryProofAssistant.evaluate([claim], in: literal).first?.status, .constructionIdentity)
    }
}
