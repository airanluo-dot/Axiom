import Foundation
import XCTest
@testable import AxiomDocument

final class StatisticalPlotConfigurationTests: XCTestCase {
    func testOmittedAndPartialObjectsKeepTheDocumentedDefaults() throws {
        let empty = try JSONDecoder().decode(StatisticalPlotConfiguration.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .init())
        let partial = try JSONDecoder().decode(StatisticalPlotConfiguration.self,
            from: Data(#"{"scale":"density","excludeOutliers":false}"#.utf8))
        XCTAssertEqual(partial, .init(scale: "density", excludeOutliers: false))
        let legacy = WorkspaceDocument(blocks: [MathBlock(kind: .plot2D, source: "histogram([1,2])")])
        let decoded = try DocumentCodec.decode(DocumentCodec.encode(legacy))
        XCTAssertNil(decoded.blocks[0].statisticalPlot)
        XCTAssertEqual(decoded, legacy)
    }

    func testEveryOptionAndOriginalSourceSurviveTheBundledSchemaCodec() throws {
        let options = StatisticalPlotConfiguration(alignment: "left", scale: "density", position: "binned",
            excludeOutliers: false, verticalOffset: -4, boxHeight: 2)
        let block = MathBlock(kind: .plot2D, source: "histogram([1/3,2],w)", statisticalPlot: options)
        let original = WorkspaceDocument(blocks: [block], variables: ["w": 2])
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(original))
        XCTAssertEqual(reopened, original)
        XCTAssertEqual(reopened.blocks[0].source, "histogram([1/3,2],w)")
        XCTAssertEqual(reopened.blocks[0].statisticalPlot, options)
    }

    func testUnknownNestedOptionsAreRejectedInsteadOfSilentlyDiscarded() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(kind: .plot2D, source: "dotplot([1,2])", statisticalPlot: .init())])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: DocumentCodec.encode(document)) as? [String: Any])
        var blocks = try XCTUnwrap(json["blocks"] as? [[String: Any]])
        var options = try XCTUnwrap(blocks[0]["statisticalPlot"] as? [String: Any])
        options["aligment"] = "left"
        blocks[0]["statisticalPlot"] = options; json["blocks"] = blocks
        let data = try JSONSerialization.data(withJSONObject: json)
        XCTAssertThrowsError(try DocumentCodec.decode(data)) { error in
            XCTAssertTrue(String(describing: error).contains("statisticalPlot.aligment"))
        }
    }

    func testInvalidTypesDomainsAndUnresolvableDimensionsFailExplicitly() throws {
        for source in [#"{"alignment":"middle"}"#, #"{"scale":"percent"}"#,
                       #"{"position":"jitter"}"#, #"{"boxHeight":null}"#,
                       #"{"verticalOffset":"1"}"#, #"{"excludeOutliers":0}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(StatisticalPlotConfiguration.self, from: Data(source.utf8)))
        }
        for value in [
            StatisticalPlotConfiguration(boxHeight: 0),
            .init(boxHeight: -1), .init(boxHeight: .infinity),
            .init(verticalOffset: .nan), .init(verticalOffset: 1e308, boxHeight: 1e-300)
        ] {
            XCTAssertThrowsError(try value.validated())
            let document = WorkspaceDocument(blocks: [
                MathBlock(kind: .plot2D, source: "boxplot([1])", statisticalPlot: value)])
            XCTAssertThrowsError(try DocumentCodec.encode(document))
        }
    }

    func testUndoRedoRestoresOptionsWithoutRewritingTheFormula() throws {
        let original = WorkspaceDocument(blocks: [MathBlock(kind: .plot2D, source: "boxplot([0,1,3])")])
        var changed = original
        changed.blocks[0].statisticalPlot = .init(excludeOutliers: false, verticalOffset: 4, boxHeight: 2)
        var history = DocumentHistory(original)
        history.replace(with: changed)
        XCTAssertTrue(history.canUndo)
        history.undo()
        XCTAssertEqual(history.current, original)
        history.redo()
        XCTAssertEqual(history.current, changed)
        XCTAssertEqual(history.current.blocks[0].source, original.blocks[0].source)
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(history.current)), changed)
    }

    func testInvalidSaveCannotReplaceAValidConfiguredDocument() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("statistics.axiom"), store = DocumentStore()
        let original = WorkspaceDocument(blocks: [
            MathBlock(kind: .plot2D, source: "dotplot([0.2,0.2])", statisticalPlot: .init(position: "binned"))])
        let saved = try store.save(original, to: url)
        let bytes = try Data(contentsOf: url)
        var invalid = saved
        invalid.blocks[0].statisticalPlot?.boxHeight = 0
        XCTAssertThrowsError(try store.save(invalid, to: url, expectedRevision: saved.revision))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(try store.load(from: url), saved)
    }
}
