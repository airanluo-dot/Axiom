import Testing
import AxiomDocument
import AxiomAutomation
@testable import AxiomApp

@Test func nativeCoordinateDefinitionSwitchOnlyTargetsValidCoordinateAssignments() {
    for (source, name) in [("x=2", "x"), (" y = a+1 ", "y"), ("z=1/3", "z"), ("r=2", "r"), ("ρ=4", "rho")] {
        #expect(NativeExpressionRole.coordinateAssignmentName(in: MathBlock(source: source)) == name)
    }
    for source in ["r == 2", "r = =2", "x<=2", "y>=3", "x!=4", "r+1=2", "f(x)=2", "radius=2", "r"] {
        #expect(NativeExpressionRole.coordinateAssignmentName(in: MathBlock(source: source)) == nil)
    }
    #expect(NativeExpressionRole.coordinateAssignmentName(in: MathBlock(kind: .plot2D, source: "r=2")) == nil)
}

@Test func nativeCoordinateRoleFlagPublishesExactValueWithoutRewritingTheEquation() throws {
    var block = MathBlock(source: "r=2/3")
    let original = block.source
    let unassigned = try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [block])).0
    #expect(throws: (any Error).self) { try unassigned.evaluate("r") }
    block.isValueDefinition = true
    let assigned = try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [block])).0
    #expect(try assigned.evaluate("r").description == "2/3")
    #expect(block.source == original)
    block.isValueDefinition = nil
    let restored = try WorkspaceEvaluator.makeEngine(WorkspaceDocument(blocks: [block])).0
    #expect(throws: (any Error).self) { try restored.evaluate("r") }
    #expect(block.source == original)
}
