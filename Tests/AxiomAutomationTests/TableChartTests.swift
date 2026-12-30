import XCTest
import AxiomDocument
import AxiomNumerics
@testable import AxiomAutomation

final class TableChartTests: XCTestCase {
    func testSavedChartRoundtripAndAgentResultUseTheSameActualColumn() throws {
        let table = TableData(columns: ["sample", "label"], rows: ["1", "2", "3", "4", "5"].map { [$0, "observation"] }, chart: .init(kind: .boxplot))
        let block = MathBlock(kind: .table, table: table)
        let document = WorkspaceDocument(blocks: [block])
        let restored = try DocumentCodec.decode(DocumentCodec.encode(document))
        XCTAssertEqual(restored.blocks.first?.table?.chart, table.chart)
        let output = try AutomationService().execute(.init(operation: "statistics.chart", arguments: ["document": .from(restored), "blockID": .string(block.id.uuidString)]))
        let result = try output.decode(TableChartResult.self)
        XCTAssertEqual(result.columnName, "sample")
        XCTAssertEqual(result.boxplot?.firstQuartile, 1.5)
        XCTAssertEqual(result.boxplot?.thirdQuartile, 4.5)
        var edited = table; edited.rows[4][0] = "7"
        XCTAssertEqual(try TableChartEvaluator.evaluate(edited).boxplot?.thirdQuartile, 5.5)
    }
    func testHistogramModesRemainConsistentAcrossDirectAndPersistedCalls() throws {
        let config = StatisticalChartConfiguration(kind: .histogram, binWidth: 2, alignment: "left", scale: "density")
        let table = TableData(columns: ["x"], rows: ["0", "1", "2", "4"].map { [$0] }, chart: config)
        let persisted = try TableChartEvaluator.evaluate(table).histogram
        let direct = try AutomationService().execute(.init(operation: "statistics", arguments: ["op": .string("histogram"), "data": .from([0, 1, 2, 4]), "binWidth": .number(2), "alignment": .string("left"), "scale": .string("density")])).decode(HistogramPlot.self)
        XCTAssertEqual(persisted, direct)
        XCTAssertEqual(direct.bins.reduce(0) { $0 + $1.height * 2 }, 1, accuracy: 1e-14)
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "statistics", arguments: ["op": .string("histogram"), "data": .from([1, 2]), "bins": .number(2), "binWidth": .number(1)])))
    }
    func testMissingColumnsAndTextCellsDoNotFabricateChartPoints() throws {
        let bad = TableData(columns: ["x"], rows: [["not numeric"]], chart: .init(kind: .dotplot))
        XCTAssertThrowsError(try TableChartEvaluator.evaluate(bad))
        var document = WorkspaceDocument(blocks: [MathBlock(kind: .table, table: bad)])
        document.blocks[0].table?.chart?.column = 3
        XCTAssertThrowsError(try document.validated())
        let oldJSON = Data(#"{"columns":["x"],"rows":[["1"]]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(TableData.self, from: oldJSON).chart)
    }
}
