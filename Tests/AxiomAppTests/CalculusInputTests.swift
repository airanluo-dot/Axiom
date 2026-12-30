import Foundation
import Testing
@testable import AxiomApp
import AxiomDocument
import AxiomAutomation

@Test func nativeCalculusEndpointsKeepInfinityDistinctFromFiniteDocumentExpressions() throws {
    let workspace = WorkspaceDocument(blocks: [MathBlock(source: "a=7")])
    for source in ["∞", "+∞", "inf", "Infinity", "\\infty"] {
        let endpoint = try NativeMathToolRequests.calculusEndpoint(source, workspace: workspace)
        #expect(endpoint == .object(["kind": .string("positiveInfinity")]))
    }
    for source in ["−∞", "-inf", "-\\infty"] {
        let endpoint = try NativeMathToolRequests.calculusEndpoint(source, workspace: workspace)
        #expect(endpoint == .object(["kind": .string("negativeInfinity")]))
    }
    let finite = try NativeMathToolRequests.calculusEndpoint("a/2", workspace: workspace)
    #expect(finite == .number(3.5))
    #expect(throws: (any Error).self) { try NativeMathToolRequests.calculusEndpoint("1/0", workspace: workspace) }
    #expect(throws: (any Error).self) { try NativeMathToolRequests.calculusEndpoint("unknown", workspace: workspace) }
}
