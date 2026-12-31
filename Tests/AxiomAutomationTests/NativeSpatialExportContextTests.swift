#if os(macOS)
import Foundation
import Synchronization
import XCTest
import CoreGraphics
import ImageIO
import AxiomMath
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation

private final class NativeExportObservations: Sendable {
    private let definitions = Mutex(0)
    private let colors = Mutex([Double]())
    func next() -> Int64 { definitions.withLock { $0 += 1; return Int64($0) } }
    func painted(_ value: Double) { colors.withLock { $0.append(value) } }
    var definitionCount: Int { definitions.withLock { $0 } }
    var colorArguments: [Double] { colors.withLock { $0 } }
}

private struct NativeExportObservationModule: MathFunctionModule {
    let observations: NativeExportObservations
    var failDefinition = false
    let identifier = "spatial-export-capture"
    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "exportHeight") { [observations, failDefinition] _ in
            let value = observations.next()
            if failDefinition { throw MathError.resourceLimit("Export capture budget exhausted") }
            return .exact(Rational(value))
        }
        engine.registerFunction(name: "exportColor") { [observations] values in
            guard values.count == 1 else { throw MathError.domain("One color argument is required") }
            let value = try values[0].requireReal()
            observations.painted(value)
            return .color(try MathColor(space: .rgb, components: [30 * value, 0, 0]))
        }
    }
}

/// Actual Core Graphics/PNG/PDF entry points. The portable preparation tests
/// cannot substitute for these native calls or for independent pixel inspection.
final class NativeSpatialExportContextTests: XCTestCase {
    private func assertPNG(_ data: Data, file: StaticString = #filePath, line: UInt = #line) throws {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil), file: file, line: line)
        XCTAssertEqual(CGImageSourceGetCount(source), 1, file: file, line: line)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), file: file, line: line)
        XCTAssertEqual(image.width, 1200, file: file, line: line)
        XCTAssertEqual(image.height, 900, file: file, line: line)
    }

    func testNativePNGUsesOneCaptureAndNextExportReadsFreshDefinitions() throws {
        for scope in PlotColorScope.allCases {
            let observations = NativeExportObservations()
            let module = NativeExportObservationModule(observations: observations)
            let block = MathBlock(kind: .plot3D, source: "triangle((0,0,h),(1,0,h),(0,1,h))",
                style: .init(colorExpression: "exportColor(h)", colorScope: scope), plotKind: "primitive")
            let document = WorkspaceDocument(title: "Native spatial capture", blocks: [
                MathBlock(source: "h=exportHeight()"), block
            ])
            var outputs: [Data] = []
            for expected in 1...2 {
                let data = try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil,
                    bounds: .init(), mathModules: [module])
                try assertPNG(data)
                outputs.append(data)
                XCTAssertEqual(observations.definitionCount, expected)
                XCTAssertEqual(observations.colorArguments, (1...expected).map { Double($0) })
            }
            XCTAssertNotEqual(outputs[0], outputs[1], "A new export must not retain the previous numeric/colour capture")
        }
    }

    func testNativePDFSharesOneCaptureAcrossTwoAndThreeDimensionalBlocks() throws {
        let observations = NativeExportObservations()
        let module = NativeExportObservationModule(observations: observations)
        let style = BlockStyle(colorExpression: "exportColor(h)", colorScope: .objects)
        let document = WorkspaceDocument(title: "One native document pass", blocks: [
            MathBlock(source: "h=exportHeight()"),
            MathBlock(kind: .plot3D, source: "triangle((0,0,h),(1,0,h),(0,1,h))", style: style, plotKind: "primitive"),
            MathBlock(kind: .plot2D, source: "y=h", style: style)
        ])
        for expected in 1...2 {
            let data = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil,
                bounds: .init(), mathModules: [module])
            let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
            let pdf = try XCTUnwrap(CGPDFDocument(provider))
            XCTAssertGreaterThanOrEqual(pdf.numberOfPages, 2)
            XCTAssertEqual(observations.definitionCount, expected)
            XCTAssertEqual(observations.colorArguments, (1...expected).flatMap { [Double($0), Double($0)] })
        }
    }

    func testTextOnlyNativeExportDoesNotCaptureUnusedGraphDefinitions() throws {
        let observations = NativeExportObservations()
        let module = NativeExportObservationModule(observations: observations)
        let document = WorkspaceDocument(title: "No graph evaluation", blocks: [
            MathBlock(source: "h=exportHeight()"),
            MathBlock(kind: .note, source: "This page contains source text and no graph.")
        ])
        let data = try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil,
            bounds: .init(), mathModules: [module])
        try assertPNG(data)
        XCTAssertEqual(observations.definitionCount, 0)
        XCTAssertTrue(observations.colorArguments.isEmpty)
    }

    func testInvalidSpatialSpanStopsBeforeCapturingDefinitions() throws {
        let observations = NativeExportObservations()
        let module = NativeExportObservationModule(observations: observations)
        let document = WorkspaceDocument(title: "Invalid spatial span", blocks: [
            MathBlock(source: "h=exportHeight()"),
            MathBlock(kind: .plot3D, source: "z=h")
        ], settings: .init(zMin: -Double.greatestFiniteMagnitude, zMax: Double.greatestFiniteMagnitude))
        // The document admits finite ordered bounds; the spatial sampler also
        // requires a representable span. Keep that validation before callbacks.
        _ = try document.validated()
        XCTAssertThrowsError(try PlotRendering.rasterOrPDF(format: "png", document: document,
            expression: nil, bounds: .init(), mathModules: [module])) { error in
            guard case PlotError.invalidArgument = error else {
                return XCTFail("Expected the original invalid spatial bounds error, got \(error)")
            }
        }
        XCTAssertEqual(observations.definitionCount, 0)
        XCTAssertTrue(observations.colorArguments.isEmpty)
    }
}
#endif
