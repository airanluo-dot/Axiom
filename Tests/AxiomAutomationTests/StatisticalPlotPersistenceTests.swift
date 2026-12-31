import Foundation
import XCTest
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation

final class StatisticalPlotPersistenceTests: XCTestCase {
    func testReopenedSelectionSuppliesOnlyItsOwnSavedOptions() throws {
        let source = "dotplot([0.25,0.75],1)"
        var first = MathBlock(kind: .plot2D, source: source)
        first.statisticalPlot = .init(alignment: "left", position: "binned")
        let second = MathBlock(kind: .plot2D, source: source)
        let document = WorkspaceDocument(blocks: [first, second])
        let reopened = try DocumentCodec.decode(DocumentCodec.encode(document))
        XCTAssertEqual(reopened, document)
        func dots(_ index: Int, overrides: JSONValue? = nil) throws -> [Double] {
            var arguments: [String: JSONValue] = ["document": try .from(reopened),
                "blockID": .string(reopened.blocks[index].id.uuidString)]
            arguments["statisticalOptions"] = overrides
            let response = try AutomationService().execute(.init(operation: "plot2d", arguments: arguments))
            let item = try XCTUnwrap(response.objectValue?["statistical"]).decode(StatisticalPlotGeometry.self)
            return try XCTUnwrap(item.chart.dotplot?.points.map(\.x))
        }
        XCTAssertEqual(try dots(0), [0.5, 0.5])
        XCTAssertEqual(try dots(1), [0.25, 0.75])
        XCTAssertEqual(try dots(0, overrides: .object(["position": .string("exact")])), [0.25, 0.75])
        XCTAssertEqual(try dots(0), [0.5, 0.5])
        XCTAssertEqual(reopened.blocks.map(\.source), [source,source])
    }

    func testSelectingAPrimitiveByIdentityPassesTheOriginalSourceToTheRenderer() throws {
        let service = AutomationService()
        for input in ["polygon((0,0),(1,0),(0,1))", "line((0,0),(1,1))"] {
            let block = MathBlock(kind: .plot2D, source: input)
            let document = WorkspaceDocument(blocks: [block])
            let selected = try service.execute(.init(operation: "plot2d", arguments: [
                "document": try .from(document), "blockID": .string(block.id.uuidString)]))
            let direct = try service.execute(.init(operation: "plot2d", arguments: ["expression": .string(input)]))
            XCTAssertEqual(selected.objectValue?["kind"], .string("primitiveSeries"))
            XCTAssertEqual(selected, direct)
        }
    }

    func testMissingAndConflictingInputsReturnStructuredSelectionErrors() throws {
        let args: [[String: JSONValue]] = [[:], ["expression": .string("x"), "blockID": .string(UUID().uuidString)]]
        for input in args {
            XCTAssertThrowsError(try AutomationService().execute(.init(operation: "plot2d", arguments: input))) { error in
                let result = AutomationService.errorValue(error).objectValue
                XCTAssertEqual(result?["code"], .string("invalid_argument"))
                XCTAssertEqual(result?["arguments"], .array([.string("expression"), .string("blockID")]))
            }
        }
    }

    func testInvalidMetadataAndUnresolvableBoxNeverPersist() throws {
        let bad = [StatisticalPlotConfiguration(alignment: "right"), .init(position: "middle"),
                   .init(scale: "sum"), .init(boxHeight: 0), .init(verticalOffset: 1e300, boxHeight: 1)]
        for config in bad {
            var block = MathBlock(kind: .plot2D, source: "boxplot([1,2,4])")
            block.statisticalPlot = config
            XCTAssertThrowsError(try DocumentCodec.encode(.init(blocks: [block])))
        }
        let original = WorkspaceDocument(blocks: [MathBlock(kind: .plot2D, source: "histogram([1,2])")])
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: DocumentCodec.encode(original)) as? [String: Any])
        var blocks = try XCTUnwrap(payload["blocks"] as? [[String: Any]])
        blocks[0]["statisticalPlot"] = ["unexpected": true]
        payload["blocks"] = blocks
        XCTAssertThrowsError(try DocumentCodec.decode(JSONSerialization.data(withJSONObject: payload)))
    }
}
