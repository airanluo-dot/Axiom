#if os(macOS)
import AppIntents
import Foundation
import Testing
import UniformTypeIdentifiers
import AxiomAutomation
import AxiomDocument
@testable import AxiomApp

@MainActor
@Test func nativeGraphAnalysisIntentReadsAnActualAxiomDocument() async throws {
    let a = MathBlock(kind: .plot2D, source: "y=(x²−4)/2")
    let b = MathBlock(kind: .plot2D, source: "y=x+2")
    let document = WorkspaceDocument(blocks: [a, b], settings: .init(xMin: -3, xMax: 5))
    var intent = AnalyzeAxiomGraphIntent()
    intent.input = IntentFile(data: try DocumentCodec.encode(document), filename: "student.axiom", type: .json)
    intent.graphNumber = 1
    let response = try await intent.perform()
    let json = try #require(response.value)
    let report = try JSONDecoder().decode(FunctionFeatureAnalysis.self, from: Data(json.utf8))
    #expect(report.selection?.blockID == a.id)
    #expect(report.selection?.comparisonIDs == [b.id])
    let comparison = try #require(report.comparisons.first)
    #expect(comparison.points.map(\.exactX) == ["-2", "4"])
    #expect(comparison.points.map(\.exactY) == ["0", "6"])
    // Compute outside the macro so the SDK does not erase the key path's
    // nonthrowing conversion in the expansion of the rethrows function.
    let allPointsProven = comparison.points.allSatisfy { $0.isProven }
    #expect(allPointsProven)
}
#endif
