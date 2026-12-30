import Foundation
import XCTest
import AxiomDocument
@testable import AxiomAutomation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if os(macOS)
import CoreGraphics
import ImageIO
import PDFKit
#endif

private final class ChartSVGReader: NSObject, XMLParserDelegate {
    struct Element { let name: String; let attributes: [String: String] }
    var elements: [Element] = []
    var text = ""
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        elements.append(Element(name: elementName, attributes: attributeDict))
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
}

final class StatisticalChartRenderingTests: XCTestCase {
    private func table(_ values: [Double], configuration: StatisticalChartConfiguration, column: String = "sample") -> TableData {
        TableData(columns: [column], rows: values.map { [String($0)] }, chart: configuration)
    }
    private func read(_ source: String) throws -> ChartSVGReader {
        let parser = XMLParser(data: Data(source.utf8)), reader = ChartSVGReader()
        parser.delegate = reader
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "Malformed SVG")
        return reader
    }
    private func number(_ attribute: String, in element: ChartSVGReader.Element) throws -> Double {
        let text = try XCTUnwrap(element.attributes[attribute])
        return try XCTUnwrap(Double(text))
    }

    func testHistogramSVGBarsRepresentContiguousIntervalsAndDensity() throws {
        let data = table([0, 1, 2, 4], configuration: .init(kind: .histogram, binWidth: 2, alignment: "left", scale: "density"))
        let reader = try read(PlotRendering.svg(table: data))
        let bars = reader.elements.filter { $0.name == "rect" && $0.attributes["x"] != nil }
        XCTAssertEqual(bars.count, 3)
        guard bars.count == 3 else { return }
        let heights = try bars.map { try number("height", in: $0) }
        XCTAssertEqual(heights[0], 2 * heights[1], accuracy: 1e-10)
        XCTAssertEqual(heights[1], heights[2], accuracy: 1e-10)
        for index in 1..<bars.count {
            let end = try number("x", in: bars[index - 1]) + number("width", in: bars[index - 1])
            XCTAssertEqual(try number("x", in: bars[index]), end, accuracy: 1e-10)
        }
        XCTAssertTrue(reader.text.contains("[0.0, 2.0): count=2, relative=0.5, density=0.25, height=0.25"))
        XCTAssertTrue(reader.text.contains("Density; bin width 2; left alignment; n=4"))

        let gaps = table([0, 3], configuration: .init(kind: .histogram, alignment: "left"))
        let gapBars = try read(PlotRendering.svg(table: gaps)).elements.filter { $0.name == "rect" && $0.attributes["x"] != nil }
        XCTAssertEqual(gapBars.count, 4)
        XCTAssertEqual(try gapBars.map { try number("height", in: $0) }.filter { $0 == 0 }.count, 2)
    }

    func testDotSVGPreservesEachObservationAndSwitchesOnlyDisplayedPositions() throws {
        var data = table([1.1, 1.2, 2.1], configuration: .init(kind: .dotplot, position: "exact"))
        let exactReader = try read(PlotRendering.svg(table: data))
        let exact = exactReader.elements.filter { $0.name == "circle" }
        XCTAssertEqual(exact.count, 3)
        guard exact.count == 3 else { return }
        XCTAssertLessThan(try number("cx", in: exact[0]), try number("cx", in: exact[1]))
        XCTAssertGreaterThan(try number("cy", in: exact[0]), try number("cy", in: exact[1]))
        XCTAssertTrue(exactReader.text.contains("observation 2: value=1.2, plotted x=1.2, stack=2"))
        data.chart?.position = "binned"
        let binnedReader = try read(PlotRendering.svg(table: data))
        let binned = binnedReader.elements.filter { $0.name == "circle" }
        XCTAssertEqual(binned.count, 3)
        guard binned.count == 3 else { return }
        XCTAssertEqual(try number("cx", in: binned[0]), try number("cx", in: binned[1]), accuracy: 1e-12)
        XCTAssertTrue(binnedReader.text.contains("observation 2: value=1.2, plotted x=1.0, stack=2"))
    }

    func testBoxSVGUsesMooreMcCabeQuartilesAndExplicitOutlierMode() throws {
        var data = table([1, 2, 3, 4, 5, 6, 100], configuration: .init(kind: .boxplot))
        let reader = try read(PlotRendering.svg(table: data))
        let box = try XCTUnwrap(reader.elements.first { $0.name == "rect" && $0.attributes["x"] != nil })
        // The data axis is [1,100]. The box must span Q1=2 through Q3=6,
        // a width of 4/99 of the 1088-point plot, independently of its whiskers.
        XCTAssertEqual(try number("width", in: box), 1088 * 4 / 99, accuracy: 1e-10)
        XCTAssertTrue(reader.text.contains("Q1=2.0, median=4.0, Q3=6.0"))
        XCTAssertEqual(reader.elements.filter { $0.name == "circle" }.count, 1)
        XCTAssertTrue(reader.text.contains("outlier=100.0"))
        data.chart?.excludeOutliers = false
        let included = try read(PlotRendering.svg(table: data))
        XCTAssertEqual(included.elements.filter { $0.name == "circle" }.count, 0)
        XCTAssertTrue(included.text.contains("whiskers include all data"))
    }

    func testSVGRetainsEscapedLabelsAndRejectsInvalidDataOrStyle() throws {
        let label = "x & <measurement> " + String(repeating: "名称", count: 30)
        let data = table([2, 2, 2], configuration: .init(kind: .boxplot), column: label)
        let reader = try read(PlotRendering.svg(table: data, title: "<Title> & \"caption\"", style: .init(color: "#FF000088", opacity: 0.5)))
        XCTAssertTrue(reader.text.contains(label))
        XCTAssertTrue(reader.text.contains("<Title> & \"caption\""))
        XCTAssertTrue(reader.elements.contains { $0.name == "text" && $0.attributes["lengthAdjust"] == "spacingAndGlyphs" })
        let rectangle = try XCTUnwrap(reader.elements.first { $0.name == "rect" && $0.attributes["x"] != nil })
        XCTAssertEqual(rectangle.attributes["stroke"], "#FF0000")
        XCTAssertEqual(try number("stroke-opacity", in: rectangle), 0.5 * 136 / 255, accuracy: 1e-12)
        XCTAssertThrowsError(try PlotRendering.svg(table: data, style: .init(color: "url(malicious)")))
        XCTAssertThrowsError(try PlotRendering.svg(table: data, width: 99))
        let bad = TableData(columns: ["x"], rows: [["unknown"]], chart: .init())
        XCTAssertThrowsError(try PlotRendering.svg(table: bad))
        XCTAssertThrowsError(try PlotRendering.svg(table: TableData(columns: ["x"], rows: [["1"]])))
    }

    func testSelectedChartExportReportsRenderedScopeAndWritesActualSVG() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let block = MathBlock(kind: .table, table: table([0.1, 0.2], configuration: .init(kind: .dotplot)))
        let document = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "Other content"), block])
        let output = try AutomationService(rootURL: root).execute(.init(operation: "export", arguments: [
            "document": .from(document), "format": .string("svg"), "destination": .string("chart.svg"), "blockID": .string(block.id.uuidString)
        ]))
        XCTAssertEqual(output["scope"], .string("chart"))
        XCTAssertEqual(output["editableMathematicalSource"], .bool(false))
        XCTAssertEqual(output["completeDocument"], .bool(false))
        XCTAssertEqual(output["includedBlockIDs"], .array([.string(block.id.uuidString)]))
        let source = try String(contentsOf: root.appendingPathComponent("chart.svg"), encoding: .utf8)
        XCTAssertEqual(try read(source).elements.filter { $0.name == "circle" }.count, 2)
    }

    #if os(macOS)
    func testPDFKeepsEveryTableRowBeforeDrawingSavedChartAcrossPages() throws {
        let data = table((0..<50).map { Double($0) }, configuration: .init(kind: .histogram, binWidth: 10, alignment: "left"))
        let block = MathBlock(kind: .table, title: "All observations", table: data)
        let document = WorkspaceDocument(title: "Statistical rendering", blocks: [block])
        let bytes = try PlotRendering.rasterOrPDF(format: "pdf", document: document, expression: nil, bounds: .init())
        let pdf = try XCTUnwrap(PDFDocument(data: bytes))
        XCTAssertGreaterThan(pdf.pageCount, 1)
        XCTAssertTrue(pdf.string?.contains("sample: 49.0") ?? false)
        XCTAssertTrue(pdf.string?.contains("Histogram") ?? false)
        XCTAssertTrue(pdf.string?.contains("Count; bin width 10; left alignment; n=50") ?? false)
        XCTAssertThrowsError(try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil, bounds: .init()))
    }

    func testPNGContainsRealColoredHistogramBarsAlongsideTableText() throws {
        let data = table([0, 1, 2], configuration: .init(kind: .histogram, alignment: "left"))
        let block = MathBlock(kind: .table, style: .init(color: "#FF0000"), table: data)
        let document = WorkspaceDocument(blocks: [block])
        let bytes = try PlotRendering.rasterOrPDF(format: "png", document: document, expression: nil, bounds: .init())
        let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 1200); XCTAssertEqual(image.height, 900)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo))
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height)))
        let pixels = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        var redPixels = 0
        for offset in stride(from: 0, to: image.width * image.height * 4, by: 4) {
            if pixels[offset] > 245 && pixels[offset + 1] < 220 && pixels[offset + 2] < 220 { redPixels += 1 }
        }
        XCTAssertGreaterThan(redPixels, 10_000, "Table text and gray axes alone cannot satisfy the colored-bar rendering check")
    }
    #endif
}
