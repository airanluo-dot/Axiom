import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if os(macOS)
import CoreGraphics
#endif

private final class FenceSVGReader: NSObject, XMLParserDelegate {
    var circles = [[String: String]]()
    var lines = [[String: String]]()
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String]) {
        if name == "circle" { circles.append(attributes) }
        if name == "polyline", attributes["stroke"] == "#FF0000" { lines.append(attributes) }
    }
}

final class StatisticalFenceRenderingTests: XCTestCase {
    private func table(excludeOutliers: Bool) -> TableData {
        let q = Double(1).nextUp, outside = Double(2.5).nextUp.nextUp
        return TableData(columns: ["sample"], rows: [0,0,0,0,q,q,outside].map { [String($0)] },
                         chart: .init(kind: .boxplot, excludeOutliers: excludeOutliers))
    }
    private func read(excludeOutliers: Bool) throws -> FenceSVGReader {
        let source = try PlotRendering.svg(table: table(excludeOutliers: excludeOutliers),
                                          style: .init(color: "#FF0000"))
        let parser = XMLParser(data: Data(source.utf8)), reader = FenceSVGReader()
        parser.delegate = reader
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "Malformed chart SVG")
        return reader
    }
    private func rightWhisker(_ reader: FenceSVGReader) throws -> Double {
        XCTAssertEqual(reader.lines.count, 5)
        guard reader.lines.count == 5 else { throw NSError(domain: "MissingWhiskers", code: 1) }
        let source = try XCTUnwrap(reader.lines[1]["points"])
        let point = try XCTUnwrap(source.split(separator: " ").last)
        let x = try XCTUnwrap(point.split(separator: ",").first)
        return try XCTUnwrap(Double(x))
    }

    func testSVGKeepsTheActualOutsideObservationAsOneDetachedMark() throws {
        let excluded = try read(excludeOutliers: true)
        XCTAssertEqual(excluded.circles.count, 1)
        let included = try read(excludeOutliers: false)
        XCTAssertTrue(included.circles.isEmpty)
    }

    func testSVGWhiskerEndsAtTheActualInlier() throws {
        let q = Double(1).nextUp, outside = Double(2.5).nextUp.nextUp
        let excluded = try read(excludeOutliers: true)
        let actualExcluded = try rightWhisker(excluded)
        XCTAssertEqual(actualExcluded, 82 + 1088 * q / outside, accuracy: 1e-10)
        let included = try read(excludeOutliers: false)
        let actualIncluded = try rightWhisker(included)
        XCTAssertEqual(actualIncluded, 1170, accuracy: 1e-10)
    }

    #if os(macOS)
    func testNativeCoreGraphicsSeparatesTheOutlierFromTheWhisker() throws {
        func render(excluded: Bool) throws -> CGContext {
            let result = try TableChartEvaluator.evaluate(table(excludeOutliers: excluded))
            let scene = try StatisticalChartScene(result: result, title: "Fence", width: 1200, height: 900)
            let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            let context = try XCTUnwrap(CGContext(data: nil, width: 1200, height: 900, bitsPerComponent: 8,
                bytesPerRow: 1200 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap))
            let color = try PlotRendering.RenderColor(BlockStyle(color: "#FF0000"))
            try scene.draw(in: context, frame: CGRect(x: 0, y: 0, width: 1200, height: 900),
                           color: color, lineWidth: 2)
            return context
        }
        func redPixels(_ context: CGContext, x: ClosedRange<Int>) throws -> Int {
            let data = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: 1200 * 900 * 4)
            var count = 0
            // The band covers the chart's middle, away from text/axes and
            // both box edges. Inspect actual native bitmap data.
            for y in 430...470 {
                for column in x {
                    let i = 4 * (y * 1200 + column)
                    if data[i] > 220 && data[i + 1] < 80 && data[i + 2] < 80 { count += 1 }
                }
            }
            return count
        }
        let excluded = try render(excluded: true), included = try render(excluded: false)
        let gap = try redPixels(excluded, x: 790...810)
        let whisker = try redPixels(included, x: 790...810)
        let outlier = try redPixels(excluded, x: 1167...1173)
        XCTAssertEqual(gap, 0, "The excluded outlier must not extend the whisker across the gap")
        XCTAssertGreaterThan(whisker, 10, "Including the observation must draw the actual extended whisker")
        XCTAssertGreaterThan(outlier, 10, "The detached observation must remain visible in native pixels")
    }
    #endif
}
