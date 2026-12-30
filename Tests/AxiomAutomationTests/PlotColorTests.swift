import Foundation
import XCTest
import AxiomMath
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation
#if canImport(FoundationXML)
import FoundationXML
#endif

final class PlotColorTests: XCTestCase {
    func testFixedHexAlphaAndCoordinateFreeFormulaResolveOnce() throws {
        let fixed = try PlotColorResolver.resolve(style: .init(color: "#FF000080", opacity: 0.5), document: .init(), coordinates: [["x": 0], ["x": 1]])
        XCTAssertEqual(fixed.colors.map(\.hex), ["#FF0000", "#FF0000"])
        XCTAssertEqual(fixed.opacities[0], 0.5 * 128 / 255, accuracy: 1e-15)
        XCTAssertEqual(fixed.evaluationCount, 0)
        let document = WorkspaceDocument(variables: ["a": 120])
        let formula = try PlotColorResolver.resolve(style: .init(opacity: 0.4, colorExpression: "hsv(a,1,1)"), document: document, coordinates: [["x": 0], ["x": 100]])
        XCTAssertEqual(formula.colors.map(\.hex), ["#00FF00", "#00FF00"])
        XCTAssertEqual(formula.opacities, [0.4, 0.4])
        XCTAssertEqual(formula.evaluationCount, 1)
    }

    func testActualCoordinatesAndUserFunctionGlobalDependenciesAreReevaluated() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "shade(t)=hsv(x+120,1,1)")])
        let colors = try PlotColorResolver.resolve(style: .init(colorExpression: "shade(0)"), document: document, coordinates: [["x": 0], ["x": 120]])
        XCTAssertEqual(colors.colors.map(\.hex), ["#00FF00", "#0000FF"])
        XCTAssertEqual(colors.evaluationCount, 2)
        let spatial = try PlotColorResolver.resolve(style: .init(colorExpression: "hsv(z,1,1)"), document: .init(), coordinates: [["x": 0, "y": 0, "z": 0], ["x": 0, "y": 0, "z": 120]])
        XCTAssertEqual(spatial.colors.map(\.hex), ["#FF0000", "#00FF00"])
    }

    func testListsHaveExplicitSampleMappingAndClippingIsReported() throws {
        let style = BlockStyle(colorExpression: "[rgb(255,0,0),rgb(0,0,255)]")
        let result = try PlotColorResolver.resolve(style: style, document: .init(), coordinates: [[:], [:]])
        XCTAssertEqual(result.colors.map(\.hex), ["#FF0000", "#0000FF"])
        XCTAssertThrowsError(try PlotColorResolver.resolve(style: style, document: .init(), coordinates: [[:], [:], [:]]))
        XCTAssertThrowsError(try PlotColorResolver.resolve(style: .init(colorExpression: "[rgb(0,0,0),2]"), document: .init(), coordinates: [[:], [:]]))
        XCTAssertThrowsError(try PlotColorResolver.resolve(style: .init(colorExpression: "x+1"), document: .init(), coordinates: [["x": 0]]))
        let clipped = try PlotColorResolver.resolve(style: .init(colorExpression: "hsv(-120,2,1)"), document: .init(), coordinates: [[:]])
        XCTAssertEqual(clipped.colors[0].hex, "#0000FF")
        XCTAssertTrue(clipped.colors[0].wasHueWrapped)
        XCTAssertTrue(clipped.colors[0].wasInputClamped)
        XCTAssertEqual(clipped.diagnostics.count, 2)
    }

    func testDocumentAndMachineToolPreserveSourceAndUseTheSameResolver() throws {
        let block = MathBlock(kind: .plot2D, source: "y=x", style: .init(opacity: 0.25, colorExpression: "rgb(255,0,0)"))
        let document = WorkspaceDocument(blocks: [block])
        let decoded = try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(document)).validated()
        XCTAssertEqual(decoded.blocks[0].style.colorExpression, block.style.colorExpression)
        let service = AutomationService()
        let response = try service.execute(.init(operation: "plot.colors", arguments: ["document": .from(decoded), "blockID": .string(block.id.uuidString), "coordinates": .array([.object(["x": .number(3), "y": .number(3)])])])).decode(ResolvedPlotColors.self)
        XCTAssertEqual(response.colors[0].hex, "#FF0000")
        XCTAssertEqual(response.opacities, [0.25])
        let legacy = Data("{\"color\":\"#0A84FF\",\"lineWidth\":2,\"opacity\":1}".utf8)
        XCTAssertNil(try JSONDecoder().decode(BlockStyle.self, from: legacy).colorExpression)
        let notices = try service.execute(.init(operation: "licenses"))
        XCTAssertTrue(try XCTUnwrap(notices.objectValue?["text"]?.stringValue).contains("Björn Ottosson"))
        XCTAssertTrue(try XCTUnwrap(notices.objectValue?["text"]?.stringValue).contains("Permission is hereby granted"))
    }

    func testColoredSVGUsesSharedVertexColorsAndValidGradientGeometry() throws {
        let bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -1, yMax: 1)
        let style = BlockStyle(colorExpression: "hsv(120*(x+1),1,1)")
        let scene = try ColorPlotRendering.scene(expression: "y=x", document: .init(), bounds: bounds, style: style, mathModules: [])
        XCTAssertGreaterThan(scene.lines.count, 2)
        let first = try XCTUnwrap(scene.lines.first), last = try XCTUnwrap(scene.lines.last)
        XCTAssertEqual(first.first.red, 1, accuracy: 1e-14)
        XCTAssertEqual(first.first.green, 0, accuracy: 1e-14)
        XCTAssertEqual(last.second.blue, 1, accuracy: 1e-14)
        XCTAssertTrue(scene.lines.allSatisfy { abs($0.start.x - $0.start.y) < 1e-12 && abs($0.end.x - $0.end.y) < 1e-12 })
        let source = try PlotRendering.svg(expression: "y=x", document: .init(), bounds: bounds, width: 400, height: 400, style: style)
        let parser = XMLParser(data: Data(source.utf8))
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "Invalid SVG")
        XCTAssertTrue(source.contains("linearGradient"))
        XCTAssertTrue(source.contains("color-interpolation=\"sRGB\""))
        XCTAssertFalse(source.contains("NaN")); XCTAssertFalse(source.contains("Infinity"))
    }

    func testPointTupleSemanticsPreserveExistingParametricGraphPaths() throws {
        let document = WorkspaceDocument()
        let curve = try WorkspacePlotter.curve2D(source: "(cos(t),sin(t))", document: document,
            bounds: .init(xMin: 0, xMax: 6.283185307179586, yMin: -2, yMax: 2), samples: 64)
        XCTAssertFalse(curve.segments.isEmpty)
        for point in curve.segments.joined() { XCTAssertEqual(point.x * point.x + point.y * point.y, 1, accuracy: 2e-13) }
        let mesh = try WorkspacePlotter.mesh3D(source: "(u*cos(v),u*sin(v),u^2)", document: document,
            bounds: .init(xMin: 0.1, xMax: 1, yMin: 0, yMax: 3, zMin: 0, zMax: 2), resolution: 8)
        XCTAssertFalse(mesh.vertices.isEmpty)
        for vertex in mesh.vertices { XCTAssertEqual(vertex.x * vertex.x + vertex.y * vertex.y, vertex.z, accuracy: 3e-13) }
    }
}
