import Foundation
import Synchronization
import XCTest
import AxiomMath
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation

final class SpatialExportContextTests: XCTestCase {
    private final class Observations: Sendable {
        private let definitions = Mutex(0)
        private let colors = Mutex(0)
        func next() -> Int64 { definitions.withLock { $0 += 1; return Int64($0) } }
        func painted() { colors.withLock { $0 += 1 } }
        var definitionCount: Int { definitions.withLock { $0 } }
        var colorCount: Int { colors.withLock { $0 } }
    }

    private struct Module: MathFunctionModule {
        let observations: Observations
        let identifier = "spatial-export-observation"
        func install(into engine: inout MathEngine) throws {
            engine.registerFunction(name: "observedHeight") { [observations] _ in
                .exact(Rational(observations.next()))
            }
            engine.registerFunction(name: "observedColor") { [observations] values in
                guard values.count == 1 else { throw MathError.domain("One observed color argument is required") }
                let value = try values[0].requireReal()
                observations.painted()
                return .color(try MathColor(space: .rgb, components: [30 * value, 0, 0]))
            }
        }
    }

    private func check(_ name: String, source: String, kind: String? = nil,
                       coordinate: Int = 2, file: StaticString = #filePath, line: UInt = #line) throws {
        for scope in PlotColorScope.allCases {
            let observed = Observations()
            let block = MathBlock(kind: .plot3D, source: source,
                style: .init(colorExpression: "observedColor(h)", colorScope: scope), plotKind: kind)
            let document = WorkspaceDocument(blocks: [MathBlock(source: "h=observedHeight()"), block])
            let bounds = PlotBounds3D(xMin: -2, xMax: 2, yMin: -2, yMax: 2, zMin: -2, zMax: 2)
            let result = try SpatialPlotRendering.scene(block, document: document, bounds: bounds,
                mathModules: [Module(observations: observed)], curveSamples: 8, meshResolution: 4, regionResolution: 4)
            let points = result.curves.flatMap { $0.curve.segments.flatMap { $0 } }
                + result.surfaces.flatMap { $0.mesh.vertices }
            let components = points.map { coordinate == 0 ? $0.x : coordinate == 1 ? $0.y : $0.z }
            let palettes = result.curves.map(\.palette) + result.surfaces.map(\.palette)
            let reds = palettes.flatMap { $0.colors.map(\.red) }
            let geometryError = components.map { abs($0 - 1) }.max() ?? .infinity
            let colorError = reds.map { abs($0 - 30.0 / 255) }.max() ?? .infinity
            let curves: [JSONValue] = try result.curves.map {
                .object(["curve": try .from($0.curve), "palette": try .from($0.palette)])
            }
            let surfaces: [JSONValue] = try result.surfaces.map {
                .object(["mesh": try .from($0.mesh), "interior": try .from($0.interior), "palette": try .from($0.palette)])
            }
            let record = JSONValue.object([
                "case": .string(name), "source": .string(source), "plotKind": kind.map(JSONValue.string) ?? .null,
                "scope": .string(scope.rawValue), "definitionCalls": .number(Double(observed.definitionCount)),
                "colorCalls": .number(Double(observed.colorCount)), "coordinate": .number(Double(coordinate)),
                "expectedCoordinate": .number(1), "expectedRed": .number(30.0 / 255),
                "curves": .array(curves), "surfaces": .array(surfaces),
                "nativeDrawingExecuted": .bool(false)
            ])
            let raw = try JSONEncoder().encode(record)
            print("AXIOM_SPATIAL_EXPORT_CASE " + String(decoding: raw, as: UTF8.self))
            XCTAssertFalse(points.isEmpty, "Missing actual spatial geometry", file: file, line: line)
            XCTAssertFalse(reds.isEmpty, "Missing actual original sample colors", file: file, line: line)
            XCTAssertEqual(observed.definitionCount, 1, "A single exported graph must capture its definitions once", file: file, line: line)
            XCTAssertEqual(observed.colorCount, 1, "The coordinate-independent color callback must still execute once", file: file, line: line)
            XCTAssertLessThanOrEqual(geometryError, 1e-13, "The geometry must retain the original observed height", file: file, line: line)
            XCTAssertLessThanOrEqual(colorError, 1e-14, "The palette must use the same original height as the geometry", file: file, line: line)
            if name == "strict-region" {
                let interior = result.surfaces.flatMap(\.interior)
                XCTAssertFalse(interior.isEmpty, file: file, line: line)
                XCTAssertTrue(interior.allSatisfy { $0.z < 1 }, "The strict region must keep the original threshold", file: file, line: line)
            }
        }
    }

    func testCurveExportCapturesOneDefinitionForGeometryAndColors() throws {
        try check("curve", source: "(t,0,h)", kind: "curve")
    }
    func testParametricSurfaceExportCapturesOneDefinitionForGeometryAndColors() throws {
        try check("parametric-surface", source: "(u,v,h)")
    }
    func testExplicitSurfaceExportCapturesOneDefinitionForGeometryAndColors() throws {
        try check("explicit-surface", source: "z=h")
    }
    func testImplicitSurfaceExportCapturesOneDefinitionForGeometryAndColors() throws {
        try check("implicit-surface", source: "x=h", coordinate: 0)
    }
    func testStrictRegionExportCapturesOneThresholdForGeometryAndColors() throws {
        try check("strict-region", source: "z<h")
    }
    func testRecognizedPrimitiveExportCapturesOneDefinitionForBothParts() throws {
        try check("recognized-primitive", source: "triangle((0,0,h),(1,0,h),(0,1,h))")
    }
    func testExplicitPrimitiveExportCapturesOneDefinitionForBothParts() throws {
        try check("explicit-primitive", source: "triangle((0,0,h),(1,0,h),(0,1,h))", kind: "primitive")
    }
}
