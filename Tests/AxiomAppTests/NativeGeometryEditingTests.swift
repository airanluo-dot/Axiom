import Foundation
import XCTest
@testable import AxiomApp
import AxiomAutomation
import AxiomDocument
import AxiomGeometry
import AxiomMath

final class NativeGeometryEditingTests: XCTestCase {
    private func inputs(_ construction: GeometryConstruction, values: [String: GeometryValue] = [:],
                        degrees: Bool = false) -> [String: NativeGeometryInput] {
        NativeGeometryEditing.inputs(for: NativeGeometryEditing.parameters(for: construction, values: values), degrees: degrees)
    }
    private func point(_ snapshot: WorkspaceGeometryEvaluation, _ id: String,
                       file: StaticString = #filePath, line: UInt = #line) throws -> GeometryPoint {
        guard case .point(let value)? = snapshot.renderValues[id] else {
            XCTFail("Expected a rendered point for \(id)", file: file, line: line)
            throw GeometryError.missingObject(id)
        }
        return value
    }
    private func assertPoint(_ point: GeometryPoint, x: Double, y: Double,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(point.x, x, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(point.y, y, accuracy: 1e-12, file: file, line: line)
    }
    private func baseScene() -> GeometryDocument {
        GeometryDocument(nodes: [
            GeometryNode(id: "origin", construction: .freePoint(.init(x: 0, y: 0))),
            GeometryNode(id: "end", construction: .freePoint(.init(x: 4, y: 0))),
            GeometryNode(id: "circle", construction: .circleRadius(center: "origin", radius: 2), symbol: "C"),
            GeometryNode(id: "line", construction: .line(through: "origin", and: "end")),
            GeometryNode(id: "segment", construction: .segment(from: "origin", to: "end"))
        ])
    }

    func testLinkedConicUsesExactDefinitionsWhileFixedInputKeepsCreationValue() throws {
        let block = MathBlock(kind: .geometry)
        let workspace = WorkspaceDocument(blocks: [block, MathBlock(source: "radius=2"), MathBlock(source: "theta=90")],
                                          settings: .init(angleMode: "degrees"))
        var fields = inputs(NativeConicKind.ellipse.construction, degrees: true)
        fields["centerX"] = .init(text: "1/3", linked: true)
        fields["a"] = .init(text: "radius+1/3", linked: true)
        fields["b"] = .init(text: "radius")
        fields["rotation"] = .init(text: "theta", linked: true)
        let node = try NativeGeometryEditing.conicNode(kind: .ellipse, inputs: fields, label: "E", symbol: "E", workspace: workspace)
        let geometry = try NativeGeometryEditing.appending(node, to: .init(), workspace: workspace, blockID: block.id)
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(geometry, in: workspace, blockID: block.id)
        let ellipse = try XCTUnwrap(snapshot.values[node.id]?.geometryValue)
        XCTAssertEqual(ellipse.center?.x, try MathEngine().evaluate("1/3"))
        XCTAssertEqual(ellipse.parameters[0], try MathEngine().evaluate("7/3"))
        XCTAssertEqual(try ellipse.parameters[1].requireReal(), 2)
        XCTAssertEqual(try ellipse.parameters[2].requireReal(), .pi / 2, accuracy: 1e-15)
        XCTAssertEqual(workspace.blocks[0].source, "", "Preparing an edit must not mutate the caller's document")

        var changed = workspace
        changed.blocks[1].source = "radius=5"
        changed.blocks[2].source = "theta=180"
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(geometry))
        let updated = try XCTUnwrap(WorkspaceGeometryEvaluator.evaluate(reopened, in: changed, blockID: block.id).values[node.id]?.geometryValue)
        XCTAssertEqual(updated.parameters[0], try MathEngine().evaluate("16/3"))
        XCTAssertEqual(try updated.parameters[1].requireReal(), 2, "A fixed input is evaluated only when created")
        XCTAssertEqual(try updated.parameters[2].requireReal(), .pi, accuracy: 1e-15)
        XCTAssertEqual(updated.center?.x, try MathEngine().evaluate("1/3"))
    }

    func testCircleGliderDegreeInputAndLinkedAngleUseTheSharedUnitContract() throws {
        let geometry = baseScene(), blockID = UUID()
        var workspace = WorkspaceDocument(variables: ["theta": 90], settings: .init(angleMode: "degrees"))
        let values = try WorkspaceGeometryEvaluator.evaluate(geometry, in: workspace, blockID: blockID).renderValues
        let circle = try XCTUnwrap(values["circle"])
        let construction = try NativeGeometryEditing.gliderConstruction(hostID: "circle", value: circle)
        var fields = inputs(construction, values: values, degrees: true)
        fields["angle"] = .init(text: "90")
        let fixed = try NativeGeometryEditing.gliderNode(hostID: "circle", value: circle, inputs: fields, label: "", symbol: "", workspace: workspace)
        guard case .pointOnCircle(_, let storedAngle) = fixed.construction else { return XCTFail("A circle needs its native glider construction") }
        XCTAssertEqual(storedAngle, .pi / 2, accuracy: 1e-15)
        var edited = try NativeGeometryEditing.appending(fixed, to: geometry, workspace: workspace, blockID: blockID)
        assertPoint(try point(WorkspaceGeometryEvaluator.evaluate(edited, in: workspace, blockID: blockID), fixed.id), x: 0, y: 2)

        fields["angle"] = .init(text: "theta", linked: true)
        let linked = try NativeGeometryEditing.gliderNode(hostID: "circle", value: circle, inputs: fields, label: "", symbol: "", workspace: workspace)
        edited = try NativeGeometryEditing.appending(linked, to: edited, workspace: workspace, blockID: blockID)
        workspace.variables["theta"] = 180
        var snapshot = try WorkspaceGeometryEvaluator.evaluate(edited, in: workspace, blockID: blockID)
        assertPoint(try point(snapshot, fixed.id), x: 0, y: 2)
        assertPoint(try point(snapshot, linked.id), x: -2, y: 0)
        edited = try NativeGeometryEditing.settingParameter("theta/2", key: "angle", nodeID: linked.id,
            in: edited, workspace: workspace, blockID: blockID)
        snapshot = try WorkspaceGeometryEvaluator.evaluate(edited, in: workspace, blockID: blockID)
        assertPoint(try point(snapshot, linked.id), x: 0, y: 2)
        let moved = try WorkspaceGeometryEvaluator.movingPoint(fixed.id, to: .init(x: 2, y: 0), in: edited,
            workspace: workspace, blockID: blockID)
        assertPoint(try point(WorkspaceGeometryEvaluator.evaluate(moved, in: workspace, blockID: blockID), fixed.id), x: 2, y: 0)
        XCTAssertThrowsError(try WorkspaceGeometryEvaluator.movingPoint(linked.id, to: .init(x: 2, y: 0),
            in: edited, workspace: workspace, blockID: blockID))
        XCTAssertEqual(edited.nodes.first { $0.id == linked.id }?.parameterExpressions?["angle"], "theta/2")
    }

    func testEachConicComposerAndGliderUseTheirActualParameterization() throws {
        // These points follow x²/4+y²=1, x²/4−y²=1, y²=4x,
        // and x²+y²=1, respectively. Ellipse t remains radians in degree mode.
        let examples: [(NativeConicKind, String, String, Double, Double)] = [
            (.ellipse, "pi/2", "1", 0, 1),
            (.hyperbola, "0", "-1", -2, 0),
            (.parabola, "2", "1", 1, 2),
            (.quadratic, "0", "-1", 0, -1)
        ]
        for (kind, parameter, branch, x, y) in examples {
            let workspace = WorkspaceDocument(settings: .init(angleMode: "degrees")), blockID = UUID()
            let conic = try NativeGeometryEditing.conicNode(kind: kind, inputs: inputs(kind.construction, degrees: true),
                label: kind.title, symbol: "", workspace: workspace)
            let geometry = try NativeGeometryEditing.appending(conic, to: .init(), workspace: workspace, blockID: blockID)
            let values = try WorkspaceGeometryEvaluator.evaluate(geometry, in: workspace, blockID: blockID).renderValues
            let host = try XCTUnwrap(values[conic.id])
            let construction = try NativeGeometryEditing.gliderConstruction(hostID: conic.id, value: host)
            for linked in [false, true] {
                var fields = inputs(construction, values: values, degrees: true)
                fields["parameter"] = .init(text: parameter, linked: linked)
                fields["branch"] = .init(text: branch, linked: linked)
                let glider = try NativeGeometryEditing.gliderNode(hostID: conic.id, value: host, inputs: fields,
                    label: "", symbol: "", workspace: workspace)
                let result = try NativeGeometryEditing.appending(glider, to: geometry, workspace: workspace, blockID: blockID)
                assertPoint(try point(WorkspaceGeometryEvaluator.evaluate(result, in: workspace, blockID: blockID), glider.id), x: x, y: y)
            }
        }
    }

    func testLineAndSegmentGlidersPreserveDistanceAndFractionContracts() throws {
        let geometry = baseScene(), workspace = WorkspaceDocument(), blockID = UUID()
        let values = try WorkspaceGeometryEvaluator.evaluate(geometry, in: workspace, blockID: blockID).renderValues
        for (hostID, parameter, x) in [("line", "3", -3.0), ("segment", "1/4", 1.0)] {
            let host = try XCTUnwrap(values[hostID])
            let construction = try NativeGeometryEditing.gliderConstruction(hostID: hostID, value: host)
            var fields = inputs(construction, values: values)
            fields["parameter"] = .init(text: parameter, linked: true)
            let node = try NativeGeometryEditing.gliderNode(hostID: hostID, value: host, inputs: fields,
                label: "", symbol: "", workspace: workspace)
            let result = try NativeGeometryEditing.appending(node, to: geometry, workspace: workspace, blockID: blockID)
            assertPoint(try point(WorkspaceGeometryEvaluator.evaluate(result, in: workspace, blockID: blockID), node.id), x: x, y: 0)
        }
        let segment = try XCTUnwrap(values["segment"])
        for parameter in ["-1/4", "5/4"] {
            let node = try NativeGeometryEditing.gliderNode(hostID: "segment", value: segment,
                inputs: ["parameter": .init(text: parameter, linked: true)], label: "", symbol: "", workspace: workspace)
            XCTAssertThrowsError(try NativeGeometryEditing.appending(node, to: geometry, workspace: workspace, blockID: blockID))
        }
        XCTAssertEqual(geometry, baseScene())
    }

    func testParameterInspectorKeepsExactValuesAndRejectsInvalidBindingsAtomically() throws {
        let original = baseScene(), workspace = WorkspaceDocument(blocks: [MathBlock(source: "radius=3")]), blockID = UUID()
        let changed = try NativeGeometryEditing.settingParameter("radius+1/3", key: "radius", nodeID: "circle",
            in: original, workspace: workspace, blockID: blockID)
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(changed, in: workspace, blockID: blockID)
        XCTAssertEqual(snapshot.values["circle"]?.geometryValue?.radius, try MathEngine().evaluate("10/3"))
        for (key, expression) in [("radius", "-1"), ("radius", "missingRadius"), ("radius", "C.radius+1"), ("radus", "3")] {
            XCTAssertThrowsError(try NativeGeometryEditing.settingParameter(expression, key: key, nodeID: "circle",
                in: changed, workspace: workspace, blockID: blockID), expression)
        }
        XCTAssertEqual(changed.nodes.first { $0.id == "circle" }?.parameterExpressions?["radius"], "radius+1/3")
        let restored = try NativeGeometryEditing.settingParameter(nil, key: "radius", nodeID: "circle",
            in: changed, workspace: workspace, blockID: blockID)
        XCTAssertEqual(restored, original)
        XCTAssertEqual(try WorkspaceGeometryEvaluator.evaluate(restored, in: workspace, blockID: blockID)
            .values["circle"]?.geometryValue?.radius?.requireReal(), 2)
    }

    func testPublishedNamesUseDocumentNamespaceAndRetainConstructionIdentity() throws {
        let original = baseScene(), workspace = WorkspaceDocument(blocks: [MathBlock(source: "radius=3")]), blockID = UUID()
        let changed = try NativeGeometryEditing.settingSymbol("D", nodeID: "circle", in: original, workspace: workspace, blockID: blockID)
        let bindings = try WorkspaceGeometryEvaluator.evaluate(changed, in: workspace, blockID: blockID).bindings
        XCTAssertNil(bindings["C"])
        XCTAssertEqual(try bindings["D"]?.geometryValue?.radius?.requireReal(), 2)
        XCTAssertEqual(changed.nodes.first { $0.id == "circle" }?.construction, original.nodes.first { $0.id == "circle" }?.construction)
        XCTAssertThrowsError(try NativeGeometryEditing.settingSymbol("radius", nodeID: "circle",
            in: changed, workspace: workspace, blockID: blockID))
        XCTAssertThrowsError(try NativeGeometryEditing.settingSymbol("not a name", nodeID: "circle",
            in: changed, workspace: workspace, blockID: blockID))
        let cleared = try NativeGeometryEditing.settingSymbol(nil, nodeID: "circle", in: changed, workspace: workspace, blockID: blockID)
        XCTAssertNil(cleared.nodes.first { $0.id == "circle" }?.symbol)
    }

    func testComposerRejectsInvalidAxesBranchesAndNonGliderHosts() throws {
        let workspace = WorkspaceDocument(), blockID = UUID()
        var fields = inputs(NativeConicKind.ellipse.construction)
        fields["a"] = .init(text: "-1", linked: true)
        let invalid = try NativeGeometryEditing.conicNode(kind: .ellipse, inputs: fields, label: "", symbol: "", workspace: workspace)
        XCTAssertThrowsError(try NativeGeometryEditing.appending(invalid, to: .init(), workspace: workspace, blockID: blockID))
        fields["a"] = .init(text: "1/0")
        XCTAssertThrowsError(try NativeGeometryEditing.conicNode(kind: .ellipse, inputs: fields, label: "", symbol: "", workspace: workspace))
        fields.removeValue(forKey: "rotation")
        XCTAssertThrowsError(try NativeGeometryEditing.conicNode(kind: .ellipse, inputs: fields, label: "", symbol: "", workspace: workspace))
        XCTAssertThrowsError(try NativeGeometryEditing.gliderConstruction(hostID: "point", value: .point(.init(x: 0, y: 0))))
        let host = GeometryValue.conic(.hyperbola(center: .init(x: 0, y: 0), semiTransverse: 2, semiConjugate: 1, rotation: 0))
        XCTAssertThrowsError(try NativeGeometryEditing.gliderNode(hostID: "h", value: host,
            inputs: ["parameter": .init(text: "0"), "branch": .init(text: "0")], label: "", symbol: "", workspace: workspace))
        let geometry = GeometryDocument(nodes: [GeometryNode(id: "h", construction: .conic(.hyperbola(center: .init(x: 0, y: 0),
            semiTransverse: 2, semiConjugate: 1, rotation: 0)))])
        let linked = try NativeGeometryEditing.gliderNode(hostID: "h", value: host,
            inputs: ["parameter": .init(text: "0"), "branch": .init(text: "0", linked: true)], label: "", symbol: "", workspace: workspace)
        XCTAssertThrowsError(try NativeGeometryEditing.appending(linked, to: geometry, workspace: workspace, blockID: blockID))
    }

    func testDraftConflictsPreserveInputUntilExplicitRebase() throws {
        var draft = NativeGeometryDraft(text: "theta/2", originalSource: "original geometry", angleUnit: "degrees")
        XCTAssertNoThrow(try draft.check(currentSource: "original geometry", currentAngleUnit: "degrees"))
        XCTAssertThrowsError(try draft.check(currentSource: "external edit", currentAngleUnit: "degrees"))
        XCTAssertThrowsError(try draft.check(currentSource: "original geometry", currentAngleUnit: "radians"))
        XCTAssertEqual(draft.text, "theta/2")
        XCTAssertEqual(draft.originalSource, "original geometry")
        draft.originalSource = "external edit"; draft.angleUnit = "radians"
        XCTAssertNoThrow(try draft.check(currentSource: "external edit", currentAngleUnit: "radians"))
        XCTAssertEqual(draft.text, "theta/2")
    }
}
