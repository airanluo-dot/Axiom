import Foundation
import Testing
@testable import AxiomApp
import AxiomDocument
import AxiomAutomation
import AxiomNumerics

@Test func slopeInferenceFormRetainsPairedCoordinatesAndNullSlope() throws {
    var draft = NativeStatisticsDraft()
    draft.method = "regressionT"
    draft.first.source = "[1,2,3,4]"
    draft.second.source = "[2,4,7,8]"
    draft.nullValue = "2"
    let request = try NativeStatisticalRequest.statistics(draft).request(in: WorkspaceDocument())
    let result = try AutomationService().execute(request).decode(HypothesisTestResult.self)
    #expect(result.nullValue == 2)
    #expect(result.degreesOfFreedom == 2)
    #expect(!draft.supportsSummary)
}

@Test func statisticalFormPreservesMixedSamplesAndKnownPopulationDeviations() throws {
    var draft = NativeStatisticsDraft()
    draft.method = "twoSampleZ"
    draft.first.mode = .summary
    draft.first.count = "25"
    draft.first.mean = "12"
    draft.first.deviation = "3"
    draft.first.source = "[900]" // An inactive draft must not become a second data source.
    draft.second.source = "[6,7,8,9]"
    draft.second.deviation = "2"
    draft.nullValue = "1"
    let request = try NativeStatisticalRequest.statistics(draft).request(in: WorkspaceDocument())
    #expect(request.arguments["x"] == nil && request.arguments["sigmaX"] == nil)
    #expect(request.arguments["summaryX"]?["count"] == .number(25))
    #expect(request.arguments["summaryX"]?["sd"] == .number(3))
    #expect(request.arguments["sigmaY"] == .number(2) && request.arguments["summaryY"] == nil)
    let result = try AutomationService().execute(request)
    let actualStatistic = try #require(result["statistic"].numberValue)
    let expectedStatistic: Double = 3.5 / Foundation.hypot(0.6, 1.0)
    #expect(abs(actualStatistic - expectedStatistic) < 1e-12)
    #expect(result["nullValue"] == .number(1))
}

@Test func summaryCountsCannotAcquireAnIntegerByBinary64Rounding() throws {
    var draft = NativeStatisticsDraft()
    draft.method = "ttest"
    draft.first.mode = .summary
    draft.first.mean = "1"
    draft.first.deviation = "2"
    draft.first.count = "9007199254740991"
    #expect(try draft.arguments(in: WorkspaceDocument())["summary"]?["count"] == .number(9_007_199_254_740_991))
    for invalid in ["9007199254740993", "9007199254740990.9", "9007199254740991+1/10", "3/2"] {
        draft.first.count = invalid
        #expect(throws: (any Error).self) { try draft.arguments(in: WorkspaceDocument()) }
    }
}

@Test func pairedStatisticsUseOriginalObservationsAndIgnoreInactiveSummaries() throws {
    var draft = NativeStatisticsDraft()
    draft.method = "pairedT"
    draft.first.mode = .summary
    draft.second.mode = .summary
    draft.first.count = "2"
    draft.second.count = "2"
    #expect(throws: (any Error).self) { try draft.arguments(in: WorkspaceDocument()) }
    draft.first.source = "[4,7,9]"
    draft.second.source = "[2,3,5]"
    let arguments = try draft.arguments(in: WorkspaceDocument())
    #expect(arguments["summaryX"] == nil && arguments["summaryY"] == nil)
    #expect(arguments["x"] == .array([.number(4), .number(7), .number(9)]))
}

@Test func probabilityFormDistinguishesExactSupportFromRoundedMass() throws {
    var draft = NativeDistributionDraft()
    draft.name = "binomial"
    draft.x = "1.2"
    let exact = try NativeStatisticalRequest.distribution(draft).request(in: WorkspaceDocument())
    #expect(exact.arguments["op"] == .string("pmf"))
    #expect(try AutomationService().execute(exact) == .number(0))
    draft.query = "roundedMass"
    let rounded = try NativeStatisticalRequest.distribution(draft).request(in: WorkspaceDocument())
    let mass = try #require(AutomationService().execute(rounded).numberValue)
    #expect(abs(mass - 10.0 / 1024) < 1e-14)
    draft.name = "normal"
    #expect(throws: (any Error).self) { try draft.arguments(in: WorkspaceDocument()) }
}

@Test func probabilityFormRetainsEverySeedBitAndDocumentContext() throws {
    var workspace = WorkspaceDocument()
    workspace.settings.randomSeed = "18446744073709551615"
    var draft = NativeDistributionDraft()
    draft.query = "sample"
    draft.count = "4"
    draft.seed = "1" // Unused local draft cannot override the document seed.
    let documentRequest = try NativeStatisticalRequest.distribution(draft).request(in: workspace)
    #expect(documentRequest.arguments["seed"] == nil && documentRequest.arguments["randomSeed"] == nil)
    #expect(documentRequest.arguments["document"]?["settings"]["randomSeed"] == .string("18446744073709551615"))
    draft.usesDocumentSeed = false
    draft.seed = "18446744073709551615"
    let explicitRequest = try NativeStatisticalRequest.distribution(draft).request(in: WorkspaceDocument())
    #expect(explicitRequest.arguments["randomSeed"] == .string("18446744073709551615"))
    let documentSamples = try AutomationService().execute(documentRequest)
    let explicitSamples = try AutomationService().execute(explicitRequest)
    #expect(documentSamples == explicitSamples)
    draft.seed = "18446744073709551616"
    #expect(throws: (any Error).self) { try draft.arguments(in: workspace) }
}
