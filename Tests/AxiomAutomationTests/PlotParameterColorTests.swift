import Foundation
import XCTest
import AxiomMath
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation
#if canImport(FoundationXML)
import FoundationXML
#endif

final class PlotParameterColorTests: XCTestCase {
    func testCoincidentCoordinatesUseDifferentActualTIncludingFunctionGlobals() throws {
        let curve = try PlotSampler2D.parametric(range: -1...1, samples: 16) { t in Point2D(x: t * t, y: 0) }
        let positions = try PlotColorResolver.coordinates(for: curve)
        let first = try XCTUnwrap(positions.first), last = try XCTUnwrap(positions.last)
        XCTAssertEqual(first["x"], last["x"]); XCTAssertEqual(first["y"], last["y"])
        XCTAssertEqual(first["t"], -1); XCTAssertEqual(last["t"], 1)
        let document = WorkspaceDocument(blocks: [MathBlock(source: "shade(s)=hsv(120*(t+1),1,1)")])
        let colors = try PlotColorResolver.resolve(style: .init(colorExpression: "shade(0)"), document: document, coordinates: positions)
        XCTAssertEqual(colors.colors.first?.hex, "#FF0000")
        XCTAssertEqual(colors.colors.last?.hex, "#0000FF")
        XCTAssertEqual(colors.evaluationCount, positions.count)
    }

    func testDegreePolarUsesActualThetaAndOriginalNegativeRadius() throws {
        var document = WorkspaceDocument()
        document.settings.angleMode = "degrees"
        let curve = try WorkspacePlotter.curve2D(source: "r=-2", document: document, bounds: .init(), samples: 12)
        let positions = try PlotColorResolver.coordinates(for: curve)
        let point = try XCTUnwrap(positions.first { $0["theta"] == 120 })
        XCTAssertEqual(try XCTUnwrap(point["x"]), 1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(point["y"]), -sqrt(3), accuracy: 1e-12)
        XCTAssertEqual(point["r"], -2); XCTAssertNil(point["t"])
        XCTAssertEqual(positions.last?["theta"], 360)
        let hues = try PlotColorResolver.resolve(style: .init(colorExpression: "hsv(theta,1,1)"), document: document, coordinates: positions)
        let index = try XCTUnwrap(positions.firstIndex { $0["theta"] == 120 })
        XCTAssertEqual(hues.colors[index].hex, "#00FF00")
        let radii = try PlotColorResolver.resolve(style: .init(colorExpression: "rgb(-127.5*r,0,0)"), document: document, coordinates: positions)
        XCTAssertTrue(radii.colors.allSatisfy { $0.hex == "#FF0000" })
        let radians = try PlotSampler2D.polar(range: 0...(2 * Double.pi), samples: 12) { _ in -2 }
        let radiansPositions = try PlotColorResolver.coordinates(for: radians)
        XCTAssertEqual(radiansPositions.last?["theta"], 2 * .pi)
    }

    func testSurfaceColorsRetainIndependentUVAtOverlappingPositions() throws {
        let mesh = try MeshSampler3D.parametric(uRange: -1...1, vRange: 0...1, resolution: 8) { u, v in
            Point3D(x: u * u, y: v, z: 0)
        }
        let positions = try PlotColorResolver.coordinates(for: mesh)
        let a = try XCTUnwrap(positions.firstIndex { $0["u"] == -1 && $0["v"] == 0 })
        let b = try XCTUnwrap(positions.firstIndex { $0["u"] == 1 && $0["v"] == 0 })
        XCTAssertEqual(mesh.vertices[a], mesh.vertices[b])
        let result = try PlotColorResolver.resolve(style: .init(colorExpression: "hsv(120*(u+1),1,1)"), document: .init(), coordinates: positions)
        XCTAssertEqual(result.colors[a].hex, "#FF0000"); XCTAssertEqual(result.colors[b].hex, "#0000FF")
        XCTAssertNil(positions[a]["t"])
        let curve = try MeshSampler3D.curve(range: -1...1, samples: 4) { t in Point3D(x: 0, y: 0, z: t * t) }
        let spatial = try PlotColorResolver.coordinates(for: curve)
        XCTAssertEqual(spatial.first?["t"], -1); XCTAssertEqual(spatial.last?["t"], 1)
        XCTAssertEqual(spatial.first?["z"], spatial.last?["z"])
    }

    func testMetadataAbsenceAndMismatchNeverBecomeZeroValuedParameters() throws {
        let data = Curve2D(segments: [[.init(x: 0, y: 0)]])
        let positions = try PlotColorResolver.coordinates(for: data)
        XCTAssertEqual(positions, [["x": 0, "y": 0]])
        XCTAssertThrowsError(try PlotColorResolver.resolve(style: .init(colorExpression: "hsv(t,1,1)"), document: .init(), coordinates: positions)) { error in
            XCTAssertEqual(error as? MathError, .undefinedSymbol("t"))
        }
        let wrong = Curve2D(segments: [[.init(x: 0, y: 0)]], parameters: [[]])
        XCTAssertThrowsError(try PlotColorResolver.coordinates(for: wrong))
        let nonfinite = Curve2D(segments: [[.init(x: 0, y: 0)]], parameters: [[.curve(t: .nan)]])
        XCTAssertThrowsError(try PlotColorResolver.coordinates(for: nonfinite))
        let explicit = try MeshSampler3D.explicit(xRange: 0...1, yRange: 0...1, resolution: 4) { x, y in x + y }
        let surfacePositions = try PlotColorResolver.coordinates(for: explicit)
        XCTAssertTrue(surfacePositions.allSatisfy { $0["u"] == nil && $0["v"] == nil })
        XCTAssertThrowsError(try PlotColorResolver.resolve(style: .init(colorExpression: "hsv(u,1,1)"), document: .init(), coordinates: surfacePositions))
    }

    func testMachineColorsConsumeStructuredPlotResultWithoutLosingProvenance() throws {
        let service = AutomationService()
        let plot = try service.execute(.init(operation: "plot.2d", arguments: [
            "expression": .string("(t^2,0)"), "samples": .number(16),
            "bounds": .object(["xMin": .number(-1), "xMax": .number(1), "yMin": .number(-1), "yMax": .number(1)])
        ]))
        let curve = plot["curve"]
        let style = try JSONValue.from(BlockStyle(colorExpression: "hsv(120*(t+1),1,1)"))
        let output = try service.execute(.init(operation: "plot.colors", arguments: ["style": style, "curve2D": curve])).decode(ResolvedPlotColors.self)
        XCTAssertEqual(output.colors.first?.hex, "#FF0000"); XCTAssertEqual(output.colors.last?.hex, "#0000FF")
        let decoded = try curve.decode(Curve2D.self)
        XCTAssertEqual(output.colors.count, decoded.segments.reduce(0) { $0 + $1.count })
        XCTAssertNotNil(decoded.parameters)
        XCTAssertThrowsError(try service.execute(.init(operation: "plot.colors", arguments: [
            "style": style, "curve2D": curve, "coordinates": .array([])
        ])))
        let spatial = try MeshSampler3D.curve(range: 0...1, samples: 4) { t in Point3D(x: t, y: 0, z: 0) }
        let spatialColors = try service.execute(.init(operation: "plot.colors", arguments: [
            "style": .from(BlockStyle(colorExpression: "hsv(120*t,1,1)")), "curve3D": .from(spatial)
        ])).decode(ResolvedPlotColors.self)
        XCTAssertEqual(spatialColors.colors.first?.hex, "#FF0000"); XCTAssertEqual(spatialColors.colors.last?.hex, "#00FF00")
        let mesh = try MeshSampler3D.parametric(uRange: 0...1, vRange: 0...1, resolution: 4) { u, v in Point3D(x: u, y: v, z: 0) }
        let surfaceColors = try service.execute(.init(operation: "plot.colors", arguments: [
            "style": .from(BlockStyle(colorExpression: "hsv(120*u,1,1)")), "mesh3D": .from(mesh)
        ])).decode(ResolvedPlotColors.self)
        XCTAssertEqual(surfaceColors.colors.first?.hex, "#FF0000"); XCTAssertEqual(surfaceColors.colors.last?.hex, "#00FF00")
    }

    func testClippedDisplayVerticesKeepSourceEdgesWithoutInventingFunctionSamples() throws {
        let curve = Curve2D(segments: [
            [.init(x: -2, y: 0), .init(x: 2, y: 0)], [], [.init(x: 0, y: 0)]
        ], parameters: [[.curve(t: 10), .curve(t: 20)], [], [.curve(t: 99)]])
        let display = try PlotRendering.clipped(curve, bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1))
        XCTAssertEqual(display.segments, [[.init(x: -1, y: 0), .init(x: 1, y: 0)], [.init(x: 0, y: 0)]])
        let expected: [[ClippedPlotVertexOrigin]] = [
            [.edge(segment: 0, from: 0, to: 1, fraction: 0.25), .edge(segment: 0, from: 0, to: 1, fraction: 0.75)],
            [.sample(segment: 2, vertex: 0)]
        ]
        XCTAssertEqual(display.origins, expected)
        XCTAssertEqual(display.source.parameters, curve.parameters)
        XCTAssertEqual(display.origins.map(\.count), display.segments.map(\.count))
        let coincident = Curve2D(segments: [[.init(x: 0, y: 0), .init(x: 0, y: 0)]], parameters: [[.curve(t: 4), .curve(t: 5)]])
        let stationary = try PlotRendering.clipped(coincident, bounds: .init())
        XCTAssertEqual(stationary.origins, [[.sample(segment: 0, vertex: 0), .sample(segment: 0, vertex: 1)]])
    }

    func testSVGUsesParameterColorsBeforeClippingAndKeepsStationarySampleOrder() throws {
        let bounds = PlotBounds2D(xMin: -1, xMax: 1, yMin: -0.23, yMax: 0.37)
        let style = BlockStyle(colorExpression: "hsv(120*(t+1),1,1)")
        let scene = try ColorPlotRendering.scene(expression: "(t,2*t)", document: .init(), bounds: bounds, style: style, mathModules: [])
        let first = try XCTUnwrap(scene.lines.first), last = try XCTUnwrap(scene.lines.last)
        XCTAssertEqual(first.start.x, -0.115, accuracy: 2e-15); XCTAssertEqual(first.start.y, -0.23, accuracy: 2e-15)
        XCTAssertEqual(last.end.x, 0.185, accuracy: 2e-15); XCTAssertEqual(last.end.y, 0.37, accuracy: 2e-15)
        // HSV stays within a linear encoded-sRGB sector at each clipped edge.
        // These analytical channel values do not call the color converter.
        XCTAssertEqual(first.first.red, 0.23, accuracy: 2e-13); XCTAssertEqual(first.first.green, 1, accuracy: 2e-13)
        XCTAssertEqual(last.second.blue, 0.37, accuracy: 2e-13); XCTAssertEqual(last.second.green, 1, accuracy: 2e-13)
        let svg = try PlotRendering.svg(expression: "(t,2*t)", document: .init(), bounds: bounds, width: 400, height: 300, style: style)
        let parser = XMLParser(data: Data(svg.utf8))
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "Invalid SVG")
        XCTAssertTrue(svg.contains("linearGradient"))
        let stationary = try ColorPlotRendering.scene(expression: "(0*t,0*t)", document: .init(), bounds: .init(xMin: -1, xMax: 1, yMin: -1, yMax: 1), style: style, mathModules: [])
        XCTAssertGreaterThan(stationary.dots.count, 1)
        XCTAssertEqual(stationary.dots.first?.color.red, 1)
        XCTAssertEqual(stationary.dots.last?.color.blue, 1)
        XCTAssertTrue(stationary.dots.allSatisfy { $0.point == Point2D(x: 0, y: 0) })
    }
}
