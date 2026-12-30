import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation

final class PrimitivePlotIntegrationTests: XCTestCase {
    func testPrimitiveAPIKeepsExactValuesAndIndependentBoundaryAndFill() throws {
        let expression = "[segment((1/3,0),(2/3,1)),triangle((0,0),(2,0),(0,3)),vector((3,4),(3,4))]"
        let result = try AutomationService().execute(.init(operation: "plot.primitives", arguments: ["expression": .string(expression), "dimension": .number(2)]))
            .decode(PrimitivePlotResult.self)
        XCTAssertTrue(result.series.isList)
        XCTAssertEqual(result.series.members.map(\.path), [[1], [2], [3]])
        XCTAssertEqual(result.values.map(\.path), [[1], [2], [3]])
        XCTAssertEqual(result.values.map(\.value), try MathEngine().evaluate(expression).listValue)
        XCTAssertTrue(result.values.allSatisfy { $0.value.isExact })
        XCTAssertEqual(result.series.evaluationCount, 3)
        let segment = try XCTUnwrap(result.series.members[0].geometry?.curve2D)
        XCTAssertEqual(segment.segments[0][0].x, 1.0 / 3)
        XCTAssertNil(segment.parameters)
        let triangle = try PrimitivePlotLayout(XCTUnwrap(result.series.members[1].geometry))
        XCTAssertEqual(triangle.curve2D?.segments.first?.count, 4)
        XCTAssertEqual(triangle.polygons2D.count, 1)
        XCTAssertEqual(triangle.coordinates.count, 5)
        XCTAssertEqual(try XCTUnwrap(triangle.coordinates.last?["x"]), 2.0 / 3, accuracy: 1e-15)
        XCTAssertEqual(triangle.coordinates.last?["y"], 1)
        let zero = try PrimitivePlotLayout(XCTUnwrap(result.series.members[2].geometry))
        XCTAssertEqual(zero.curve2D?.segments, [[Point2D(x: 3, y: 4)]])
        XCTAssertNil(zero.curve2D?.parameters)
        XCTAssertNil(zero.coordinates.first?["t"])
    }

    func testAutomaticPlotRoutingUsesTheSameGeometryAndPartialOptions() throws {
        let service = AutomationService()
        let planar = try service.execute(.init(operation: "plot2d", arguments: ["expression": .string("segment((0,0),(1,2))")]))
        XCTAssertEqual(planar["kind"].stringValue, "primitiveSeries")
        let result = try planar["primitive"].decode(PrimitivePlotResult.self)
        XCTAssertFalse(result.series.isList)
        XCTAssertEqual(result.series.members.map(\.path), [[]])
        XCTAssertEqual(result.series.members[0].geometry?.curve2D?.segments, [[Point2D(x: 0, y: 0), Point2D(x: 1, y: 2)]])
        let spatial = try service.execute(.init(operation: "plot3d", arguments: ["expression": .string("sphere((1,2,3),2)"), "options": .object(["sphereResolution": .number(8)])]))
        XCTAssertEqual(spatial["kind"].stringValue, "primitiveSeries")
        let sphere = try spatial["primitive"].decode(PrimitivePlotResult.self)
        let mesh = try XCTUnwrap(sphere.series.members.first?.geometry?.mesh3D)
        XCTAssertEqual(mesh.vertices.count, 114)
        XCTAssertEqual(mesh.triangles.count, 224)
        XCTAssertNil(mesh.parameters)
        let ordinary = try service.execute(.init(operation: "plot2d", arguments: ["expression": .string("polyline([(0,0),(1,2)])"), "samples": .number(16)]))
        XCTAssertEqual(ordinary["kind"].stringValue, "curve")
        XCTAssertFalse(try WorkspacePrimitivePlotter.matches(source: "(1,2)", document: .init()))
        XCTAssertThrowsError(try service.execute(.init(operation: "plot2d", arguments: ["expression": .string("segment((0,0),(1,2))"), "xMin": .number(2), "xMax": .number(1)])))
    }

    func testDimensionAndValueFailuresKeepOriginalObjectPathsAndColorPositions() throws {
        let result = try WorkspacePrimitivePlotter.evaluate(source: "[0,triangle((0,0),(2,0),(0,3)),segment((4,0),(5,0))]", document: .init(), dimension: 2)
        XCTAssertEqual(result.series.members.map(\.path), [[1], [2], [3]])
        XCTAssertNotNil(result.series.members[0].componentError)
        XCTAssertNil(result.series.members[0].geometry)
        XCTAssertEqual(result.values.count, 3)
        let style = BlockStyle(opacity: 0.4, colorExpression: "[rgb(255,0,0),rgb(0,0,255)]", colorScope: .objects)
        let mapping = try AutomationService().execute(.init(operation: "plot.colors", arguments: ["primitiveSeries": .from(result.series), "style": .from(style)]))
            .decode(ResolvedPlotSeriesColors.self)
        XCTAssertEqual(mapping.evaluationCount, 1)
        XCTAssertEqual(mapping.members.map(\.hiddenByColor), [false, false, true])
        XCTAssertTrue(mapping.members[0].colors.isEmpty)
        XCTAssertEqual(mapping.members[1].colors.count, 5)
        XCTAssertTrue(mapping.members[1].colors.allSatisfy { $0.hex == "#0000FF" })
        XCTAssertEqual(mapping.members[1].opacities, Array(repeating: 0.4, count: 5))
        XCTAssertNotNil(result.series.members[2].geometry)
        let mixed = try WorkspacePrimitivePlotter.evaluate(source: "[sphere((0,0,0),0),segment((0,0),(1,1))]", document: .init(), dimension: 2)
        XCTAssertNotNil(mixed.series.members[0].componentError)
        XCTAssertNotNil(mixed.series.members[1].geometry)
        XCTAssertEqual(mixed.values.count, 2)
    }

    func testSampleColorsUseCurveThenFillCoordinatesWithoutInventedParameters() throws {
        let result = try WorkspacePrimitivePlotter.evaluate(source: "triangle((0,0),(2,0),(0,3))", document: .init())
        let mapping = try PlotSeriesColorResolver.resolve(series: result.series, style: .init(colorExpression: "rgb(120*x,0,0)"), document: .init())
        let colors = try XCTUnwrap(mapping.members.first).colors
        XCTAssertEqual(colors.count, 5)
        let expected = [0.0, 240.0, 0.0, 0.0, 80.0]
        for (color, red) in zip(colors, expected) { XCTAssertEqual(color.red * 255, red, accuracy: 1e-12) }
        let zero = try WorkspacePrimitivePlotter.evaluate(source: "sphere((1,2,3),0)", document: .init())
        let point = try PrimitivePlotLayout(XCTUnwrap(zero.series.members.first?.geometry))
        XCTAssertEqual(point.curve3D?.segments, [[Point3D(x: 1, y: 2, z: 3)]])
        XCTAssertNil(point.mesh3D)
        XCTAssertEqual(point.coordinates, [["x": 1, "y": 2, "z": 3]])
    }

    func testPrimitiveResourceBudgetIsAnExplicitFailure() throws {
        XCTAssertThrowsError(try WorkspacePrimitivePlotter.evaluate(source: "sphere((0,0,0),1)", document: .init(), options: .init(sphereResolution: 8), maximumVertices: 10)) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Expected an explicit resource limit, got \(error)") }
        }
        XCTAssertThrowsError(try WorkspacePrimitivePlotter.evaluate(source: "[segment((0,0),(1,1)),segment((2,2),(3,3))]", document: .init(), maximumComponents: 1))
        let empty = try WorkspacePrimitivePlotter.evaluate(source: "[]", document: .init())
        XCTAssertTrue(empty.series.isList)
        XCTAssertTrue(empty.series.members.isEmpty)
        XCTAssertEqual(empty.series.evaluationCount, 0)
    }

    func testHugePolygonIsClippedBeforeProjectionWithAreaAndOrientationPreserved() throws {
        let bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -1, yMax: 1)
        let points = [Point2D(x: -1e308, y: -1e308), Point2D(x: 1e308, y: -1e308), Point2D(x: 0, y: 1e308)]
        for (polygon, sign) in [(points, 1.0), (Array(points.reversed()), -1.0)] {
            let clipped = try PlotRendering.clipPolygon(polygon, bounds: bounds)
            XCTAssertEqual(clipped.count, 4)
            var twiceArea = 0.0
            for i in clipped.indices {
                let p = clipped[i], q = clipped[(i + 1) % clipped.count]
                XCTAssertTrue(p.x.isFinite && p.y.isFinite)
                XCTAssertTrue((-1.0...1.0).contains(p.x) && (-1.0...1.0).contains(p.y))
                twiceArea += p.x * q.y - q.x * p.y
            }
            XCTAssertEqual(twiceArea, sign * 8, accuracy: 1e-12)
        }
        XCTAssertTrue(try PlotRendering.clipPolygon([.init(x: 2, y: 0), .init(x: 3, y: 0), .init(x: 2, y: 1)], bounds: bounds).isEmpty)
    }

    func testTriangleFillAndArrowSegmentsReachTheSharedExportScene() throws {
        let bounds = PlotBounds2D(xMin: -1, xMax: 6, yMin: -1, yMax: 6)
        let source = "[triangle((0,0),(2,0),(0,3)),vector((3,4),(5,4))]"
        let style = BlockStyle(opacity: 0.4, colorExpression: "[rgb(0,0,255),rgb(255,0,0)]", colorScope: .objects)
        let scene = try ColorPlotRendering.scene(expression: source, document: .init(), bounds: bounds, style: style, mathModules: [])
        XCTAssertEqual(scene.polygons.count, 1)
        XCTAssertEqual(scene.polygons[0].opacityScale, 1)
        XCTAssertEqual(scene.polygons[0].color.alpha, 0.4)
        XCTAssertEqual(scene.polygons[0].color.blue, 1)
        let red = scene.lines.filter { $0.first.red == 1 }
        XCTAssertEqual(red.count, 3)
        XCTAssertEqual(Set(red.map(\.pathID)).count, 3)
        XCTAssertTrue(red.allSatisfy { $0.start.x >= 3 && $0.end.x >= 3 })
        let svg = try PlotRendering.svg(expression: source, document: .init(), bounds: bounds, width: 400, height: 400, style: style)
        XCTAssertTrue(svg.contains("<polygon"))
        XCTAssertTrue(svg.contains("fill-opacity=\"0.4\""))
        let huge = try ColorPlotRendering.scene(expression: "triangle((-1e308,-1e308),(1e308,-1e308),(0,1e308))", document: .init(), bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1), style: .init(), mathModules: [])
        XCTAssertEqual(huge.polygons.first?.points.count, 4)
    }
}
