import Foundation
import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation
#if canImport(FoundationXML)
import FoundationXML
#endif

final class PlotSeriesIntegrationTests: XCTestCase {
    private let bounds = PlotBounds2D(xMin: -2, xMax: 2, yMin: -10, yMax: 10)

    func testBroadcastLinesRetainIndependentSlopesAndListIdentity() throws {
        let family = try WorkspacePlotter.curveSeries2D(source: "y=[1,2,3]*x+[-2,0,4]", document: .init(), bounds: bounds, samples: 16)
        XCTAssertTrue(family.isList)
        XCTAssertEqual(family.members.map(\.path), [[1], [2], [3]])
        let slopes = [1.0, 2.0, 3.0], intercepts = [-2.0, 0.0, 4.0]
        var total = 0
        for (index, member) in family.members.enumerated() {
            let curve = try XCTUnwrap(member.geometry)
            total += curve.evaluationCount
            XCTAssertNil(member.componentError)
            XCTAssertGreaterThan(curve.segments.flatMap { $0 }.count, 2)
            for p in curve.segments.flatMap({ $0 }) { XCTAssertEqual(p.y, slopes[index] * p.x + intercepts[index], accuracy: 1e-12) }
        }
        XCTAssertEqual(family.evaluationCount, total)
        let scalar = try WorkspacePlotter.curveSeries2D(source: "x", document: .init(), bounds: bounds, samples: 16)
        let singleton = try WorkspacePlotter.curveSeries2D(source: "[x]", document: .init(), bounds: bounds, samples: 16)
        let empty = try WorkspacePlotter.curveSeries2D(source: "[]", document: .init(), bounds: bounds, samples: 16)
        XCTAssertFalse(scalar.isList); XCTAssertEqual(scalar.members.map(\.path), [[]])
        XCTAssertTrue(singleton.isList); XCTAssertEqual(singleton.members.map(\.path), [[1]])
        XCTAssertTrue(empty.isList); XCTAssertTrue(empty.members.isEmpty); XCTAssertEqual(empty.evaluationCount, 0)
        XCTAssertThrowsError(try WorkspacePlotter.curveSeries2D(source: "[]", document: .init(), bounds: bounds, samples: 0))
    }

    func testIndependentDomainFailuresDoNotEraseOrRenumberOtherMembers() throws {
        let family = try WorkspacePlotter.curveSeries2D(source: "[sqrt(-1),sqrt(x),sqrt(-x),ln(x)]", document: .init(), bounds: bounds, samples: 16)
        XCTAssertEqual(family.members.map(\.path), [[1], [2], [3], [4]])
        XCTAssertNil(family.members[0].geometry)
        XCTAssertFalse(family.members[0].diagnostics.isEmpty)
        let positive = try XCTUnwrap(family.members[1].geometry).segments.flatMap { $0 }
        let negative = try XCTUnwrap(family.members[2].geometry).segments.flatMap { $0 }
        let logarithm = try XCTUnwrap(family.members[3].geometry).segments.flatMap { $0 }
        XCTAssertFalse(positive.isEmpty); XCTAssertFalse(negative.isEmpty); XCTAssertFalse(logarithm.isEmpty)
        for p in positive { XCTAssertGreaterThanOrEqual(p.x, 0); XCTAssertEqual(p.y * p.y, p.x, accuracy: 1e-11) }
        for p in negative { XCTAssertLessThanOrEqual(p.x, 0); XCTAssertEqual(p.y * p.y, -p.x, accuracy: 1e-11) }
        for p in logarithm { XCTAssertGreaterThan(p.x, 0); XCTAssertEqual(exp(p.y), p.x, accuracy: 1e-11) }
    }

    func testNestedPointListsRemainSeparateAndPolylineRemainsConnected() throws {
        let points = try WorkspacePlotter.curveSeries2D(source: "[[(1,2)],[(3,4),(5,6)]]", document: .init(), bounds: bounds, samples: 16)
        XCTAssertEqual(points.members.map(\.path), [[1, 1], [2, 1], [2, 2]])
        for (index, member) in points.members.enumerated() {
            let curve = try XCTUnwrap(member.geometry)
            XCTAssertEqual(curve.segments, [[Point2D(x: Double(index * 2 + 1), y: Double(index * 2 + 2))]])
            XCTAssertNil(curve.parameters)
        }
        let polyline = try WorkspacePlotter.curveSeries2D(source: "polyline([(1,2),(3,4),(5,6)])", document: .init(), bounds: bounds, samples: 16)
        XCTAssertFalse(polyline.isList)
        XCTAssertEqual(try XCTUnwrap(polyline.members.first?.geometry).segments, [[.init(x: 1, y: 2), .init(x: 3, y: 4), .init(x: 5, y: 6)]])
    }

    func testFunctionPointBroadcastUsesSharedDefinitionAndOriginalT() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "a=[1,3]"), MathBlock(source: "f(s)=(s,a*s)")])
        let family = try WorkspacePlotter.curveSeries2D(source: "f(t)", document: document, bounds: bounds, samples: 16)
        XCTAssertEqual(family.members.map(\.path), [[1], [2]])
        for (index, member) in family.members.enumerated() {
            let curve = try XCTUnwrap(member.geometry)
            let positions = try PlotColorResolver.coordinates(for: curve)
            XCTAssertEqual(positions.first?["t"], -2); XCTAssertEqual(positions.last?["t"], 2)
            for p in positions {
                let t = try XCTUnwrap(p["t"])
                XCTAssertEqual(try XCTUnwrap(p["x"]), t, accuracy: 1e-12)
                XCTAssertEqual(try XCTUnwrap(p["y"]), (index == 0 ? 1 : 3) * t, accuracy: 1e-12)
            }
        }
    }

    func testCoordinateRoutingDistinguishesDeclaredConstantsFromGraphAxes() throws {
        let document = WorkspaceDocument(variables: ["x": 99, "t": 2])
        let explicit = try WorkspacePlotter.curveSeries2D(source: "y=x+t", document: document, bounds: bounds, samples: 16)
        for p in try XCTUnwrap(explicit.members.first?.geometry).segments.flatMap({ $0 }) {
            XCTAssertEqual(p.y, p.x + 2, accuracy: 1e-12)
        }
        let point = try WorkspacePlotter.curveSeries2D(source: "(t,1)", document: document, bounds: bounds, samples: 16)
        XCTAssertEqual(try XCTUnwrap(point.members.first?.geometry).segments, [[.init(x: 2, y: 1)]])
        XCTAssertEqual(point.evaluationCount, 1)
        let scalar = try WorkspacePlotter.curveSeries2D(source: "x", document: document, bounds: bounds, samples: 16)
        for p in try XCTUnwrap(scalar.members.first?.geometry).segments.flatMap({ $0 }) {
            XCTAssertEqual(p.y, p.x, accuracy: 1e-12)
        }
    }

    func testImplicitCircleFamiliesAndRegionsHaveDistinctGeometry() throws {
        let viewport = PlotBounds2D(xMin: -3, xMax: 3, yMin: -3, yMax: 3)
        let family = try WorkspacePlotter.curveSeries2D(source: "x^2+y^2=[1,4]", document: .init(), bounds: viewport, samples: 96)
        XCTAssertEqual(family.members.map(\.path), [[1], [2]])
        for (index, member) in family.members.enumerated() {
            let curve = try XCTUnwrap(member.geometry)
            XCTAssertFalse(curve.segments.isEmpty)
            for p in curve.segments.flatMap({ $0 }) { XCTAssertEqual(hypot(p.x, p.y), Double(index + 1), accuracy: 0.015) }
        }
        let regions = try WorkspacePlotter.regionSeries2D(source: "x^2+y^2<[1,4]", document: .init(), bounds: viewport, resolution: 24)
        XCTAssertEqual(regions.members.map(\.path), [[1], [2]])
        let small = try XCTUnwrap(regions.members[0].geometry), large = try XCTUnwrap(regions.members[1].geometry)
        XCTAssertFalse(small.polygons.isEmpty); XCTAssertGreaterThan(large.polygons.count, small.polygons.count)
    }

    func testSpatialCurvesAndSurfacesKeepSeparateTopologiesAndParameters() throws {
        let curves = try WorkspacePlotter.curveSeries3D(source: "[(cos(t),sin(t),t),(t,t^2,t^3)]", document: .init(), range: -1...1, samples: 16)
        XCTAssertEqual(curves.members.map(\.path), [[1], [2]])
        for (index, member) in curves.members.enumerated() {
            let curve = try XCTUnwrap(member.geometry)
            for p in try PlotColorResolver.coordinates(for: curve) {
                let t = try XCTUnwrap(p["t"]), x = try XCTUnwrap(p["x"]), y = try XCTUnwrap(p["y"]), z = try XCTUnwrap(p["z"])
                if index == 0 { XCTAssertEqual(x * x + y * y, 1, accuracy: 1e-12); XCTAssertEqual(z, t, accuracy: 1e-12) }
                else { XCTAssertEqual(x, t, accuracy: 1e-12); XCTAssertEqual(y, t * t, accuracy: 1e-12); XCTAssertEqual(z, t * t * t, accuracy: 1e-12) }
            }
        }
        let viewport = PlotBounds3D(xMin: -1, xMax: 1, yMin: -1, yMax: 1, zMin: -3, zMax: 3)
        let surfaces = try WorkspacePlotter.meshSeries3D(source: "z=[x+y,x-y]", document: .init(), bounds: viewport, resolution: 4)
        XCTAssertEqual(surfaces.members.map(\.path), [[1], [2]])
        for (index, member) in surfaces.members.enumerated() {
            let mesh = try XCTUnwrap(member.geometry)
            XCTAssertFalse(mesh.triangles.isEmpty)
            XCTAssertNil(mesh.parameters)
            for p in mesh.vertices { XCTAssertEqual(p.z, index == 0 ? p.x + p.y : p.x - p.y, accuracy: 1e-12) }
            for t in mesh.triangles { XCTAssertTrue([t.a, t.b, t.c].allSatisfy { mesh.vertices.indices.contains($0) }) }
        }
        let parametric = try WorkspacePlotter.meshSeries3D(source: "[(u,v,u+v),(u,v,u-v)]", document: .init(), bounds: viewport, resolution: 4)
        for member in parametric.members { XCTAssertNotNil(try XCTUnwrap(member.geometry).parameters) }
    }

    func testSphericalAndCylindricalVariablesUseActualCartesianSamples() throws {
        let viewport = PlotBounds3D(xMin: -2.5, xMax: 2.5, yMin: -2.5, yMax: 2.5, zMin: -2.5, zMax: 2.5)
        let spheres = try WorkspacePlotter.meshSeries3D(source: "rho=[1,2]", document: .init(), bounds: viewport, resolution: 16)
        XCTAssertEqual(spheres.members.map(\.path), [[1], [2]])
        for (index, member) in spheres.members.enumerated() {
            let mesh = try XCTUnwrap(member.geometry)
            XCTAssertFalse(mesh.triangles.isEmpty)
            for p in mesh.vertices { XCTAssertEqual(hypot(hypot(p.x, p.y), p.z), Double(index + 1), accuracy: 0.065) }
        }
        let cylinders = try WorkspacePlotter.meshSeries3D(source: "r=1", document: .init(), bounds: viewport, resolution: 16)
        let cylinder = try XCTUnwrap(cylinders.members.first?.geometry)
        XCTAssertFalse(cylinder.triangles.isEmpty)
        for p in cylinder.vertices { XCTAssertEqual(hypot(p.x, p.y), 1, accuracy: 0.065) }
    }

    func testFamilyResourceLimitsFailExplicitlyInsteadOfHidingUnfinishedMembers() throws {
        XCTAssertThrowsError(try WorkspacePlotter.curveSeries2D(source: "[x,x^2]", document: .init(), bounds: bounds, samples: 16, maximumEvaluations: 10))
        XCTAssertThrowsError(try WorkspacePlotter.curveSeries2D(source: "[x,x^2]", document: .init(), bounds: bounds, samples: 16, maximumComponents: 1))
        let output = try AutomationService().execute(.init(operation: "plot2d", arguments: ["expression": .string("[x,x^2]"), "samples": .number(16)]))
        XCTAssertEqual(output["kind"].stringValue, "curveSeries")
        XCTAssertEqual(output["dimension"].numberValue, 2)
        let family = try output["series"].decode(PlotSeries<Curve2D>.self)
        XCTAssertEqual(family.members.map(\.path), [[1], [2]])
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "plot2d", arguments: ["expression": .string("[]"), "maximumComponents": .number(1.5)])))
    }

    func testObjectColorsKeepOriginalIndexWhenEarlierGeometryIsMissing() throws {
        let family = try WorkspacePlotter.curveSeries2D(source: "[sqrt(-1),x,2*x]", document: .init(), bounds: bounds, samples: 16)
        let style = BlockStyle(opacity: 0.5, colorExpression: "[rgb(255,0,0),rgb(0,255,0)]", colorScope: .objects)
        let colors = try PlotSeriesColorResolver.resolve(series: family, style: style, document: .init())
        XCTAssertEqual(colors.evaluationCount, 1)
        XCTAssertEqual(colors.members.map(\.path), [[1], [2], [3]])
        XCTAssertFalse(colors.members[0].hiddenByColor); XCTAssertTrue(colors.members[0].colors.isEmpty)
        XCTAssertTrue(colors.members[1].colors.allSatisfy { $0.hex == "#00FF00" })
        XCTAssertTrue(colors.members[1].opacities.allSatisfy { $0 == 0.5 })
        XCTAssertTrue(colors.members[2].hiddenByColor)
        XCTAssertNotNil(family.members[2].geometry)
        let scalar = try PlotSeriesColorResolver.resolve(series: family, style: .init(colorExpression: "rgb(0,0,255)", colorScope: .objects), document: .init())
        XCTAssertTrue(scalar.members.allSatisfy { !$0.hiddenByColor })
        XCTAssertTrue(scalar.members[2].colors.allSatisfy { $0.hex == "#0000FF" })
        let singleton = try PlotSeriesColorResolver.resolve(series: family, style: .init(colorExpression: "[rgb(0,0,255)]", colorScope: .objects), document: .init())
        XCTAssertTrue(singleton.members[1].hiddenByColor)
        let machine = try AutomationService().execute(.init(operation: "plot.colors", arguments: ["curveSeries2D": .from(family), "style": .from(style)]))
            .decode(ResolvedPlotSeriesColors.self)
        XCTAssertEqual(machine.members.map(\.hiddenByColor), [false, false, true])
    }

    func testFixedAndFormulaSVGRenderDifferentObjectsWithoutConnectingThem() throws {
        let viewport = PlotBounds2D(xMin: -1, xMax: 1, yMin: -2, yMax: 2)
        let svg = try PlotRendering.svg(expression: "y=[-1,1]", document: .init(), bounds: viewport, width: 400, height: 300)
        let reader = SVGPathReader(), parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = reader
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "Invalid SVG")
        XCTAssertEqual(reader.paths.count, 2)
        XCTAssertTrue(reader.paths[0].allSatisfy { abs($0.y - 225) < 1e-12 })
        XCTAssertTrue(reader.paths[1].allSatisfy { abs($0.y - 75) < 1e-12 })
        let scene = try ColorPlotRendering.scene(expression: "y=[-1,1]", document: .init(), bounds: viewport,
            style: .init(colorExpression: "[rgb(255,0,0)]", colorScope: .objects), mathModules: [])
        XCTAssertFalse(scene.lines.isEmpty)
        XCTAssertTrue(scene.lines.allSatisfy { $0.start.y == -1 && $0.end.y == -1 && $0.first.red == 1 })
        XCTAssertTrue(scene.diagnostics.contains { $0.contains("[2]") && $0.contains("hidden") })
    }
}

private final class SVGPathReader: NSObject, XMLParserDelegate {
    var paths: [[Point2D]] = []
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        guard elementName == "polyline", let source = attributeDict["points"] else { return }
        paths.append(source.split(whereSeparator: \.isWhitespace).compactMap { pair in
            let values = pair.split(separator: ",").compactMap { Double($0) }
            return values.count == 2 ? .init(x: values[0], y: values[1]) : nil
        })
    }
}
