import Foundation
import XCTest
import AxiomDocument
import AxiomPlot
@testable import AxiomAutomation

final class ODEDocumentOperationsTests: XCTestCase {
    func testMachineRouteComputesAndPersistsOnlyTheActualTerminalTrajectory() throws {
        let original = WorkspaceDocument(blocks: [MathBlock(kind: .note, source: "Keep this note")])
        let arguments: [String: JSONValue] = [
            "document": try .from(original),
            "calculation": .object(["expression": .string("1"), "y0": .number(0), "upper": .number(1),
                "events": .array([.object(["expression": .string("y-0.2"), "terminal": .bool(true)])])]),
            "plot": .object(["kind": .string("timeSeries"), "states": .array([.number(0)])]),
            "fitBounds": .bool(true)]
        let returned = try AutomationService().execute(.init(operation: "ode.document", arguments: arguments))
        let document = try returned["document"].decode(WorkspaceDocument.self)
        XCTAssertEqual(document.blocks.first, original.blocks.first)
        XCTAssertEqual(original.blocks.count, 1)
        XCTAssertEqual(returned["baseRevision"].stringValue, original.revision.uuidString)
        XCTAssertNotEqual(document.revision, original.revision)
        let identifiers = try XCTUnwrap(returned["generatedBlockIDs"].arrayValue).compactMap(\.stringValue)
        XCTAssertEqual(identifiers, document.blocks.dropFirst().map { $0.id.uuidString })
        XCTAssertEqual(returned["result"]["stopReason"].stringValue, "terminalEvent")
        let finalTime = try XCTUnwrap(returned["result"]["finalTime"].numberValue)
        XCTAssertEqual(finalTime, 0.2, accuracy: 2e-8)
        let graph = try XCTUnwrap(document.blocks.first { $0.kind == .plot2D })
        let curve = try WorkspacePlotter.curve2D(source: graph.source, document: document, bounds: .init())
        XCTAssertEqual(try XCTUnwrap(curve.segments.first?.last).x, finalTime)
        XCTAssertFalse(curve.segments.flatMap { $0 }.contains { $0.x == 1 })
        XCTAssertEqual(try DocumentCodec.decode(DocumentCodec.encode(document)), document)
    }

    func testMachineRouteRejectsImportedResultsAndConflictingCalculationContext() throws {
        let document = WorkspaceDocument()
        var arguments: [String: JSONValue] = ["document": try .from(document),
            "calculation": .object(["expression": .string("1"), "y0": .number(0), "upper": .number(1)])]
        arguments["result"] = .object(["finalTime": .number(1)])
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "ode.document", arguments: arguments)))
        arguments.removeValue(forKey: "result")
        arguments["calculation"] = .object(["document": try .from(document), "expression": .string("1"), "y0": .number(0), "upper": .number(1)])
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "ode.document", arguments: arguments)))
    }
}
