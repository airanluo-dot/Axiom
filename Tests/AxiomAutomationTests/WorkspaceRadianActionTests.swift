import Foundation
import XCTest
import AxiomDocument
import AxiomMath
@testable import AxiomAutomation

private final class AngleInvocationCounter: MathFunctionModule, @unchecked Sendable {
    let identifier = "test.angle-action-count"
    private let lock = NSLock()
    private var calls = 0
    var count: Int { lock.withLock { calls } }

    func install(into engine: inout MathEngine) throws {
        engine.registerFunction(name: "opaque") { [self] inputs in
            self.lock.withLock { self.calls += 1 }
            return inputs[0]
        }
    }
}

final class WorkspaceRadianActionTests: XCTestCase {
    private func reopen(_ document: WorkspaceDocument) throws -> MathEngine {
        let decoded = try JSONDecoder().decode(WorkspaceDocument.self, from: JSONEncoder().encode(document))
        return try WorkspaceEvaluator.makeEngine(decoded).0
    }

    func testRecordedActionDoesNotReinvokeCallbackOrRandomBranch() throws {
        let counter = AngleInvocationCounter()
        let initial = WorkspaceDocument(blocks: [MathBlock(kind: .action, source: "Write(t)=u->t,v->t+2*pi")])
        let result = try WorkspaceEvaluator.performAction(
            "Write(if(true,(pi+opaque(1e16))-1e16,opaque(random())))", in: initial, mathModules: [counter])
        XCTAssertEqual(counter.count, 1)
        let engine = try reopen(result)
        XCTAssertEqual(try engine.evaluate("u"), .real(4))
        XCTAssertEqual(try engine.evaluate("[sin(u),sin(v)]"), .list([.real(0), .real(0)]))
        for source in WorkspaceEvaluator.sourceDefinitions(result).values {
            XCTAssertFalse(source.contains("opaque"))
            XCTAssertFalse(source.contains("random"))
            XCTAssertFalse(source.contains("if("))
        }
    }

    func testRealLeafCannotBeReboundByUserConstructorsAfterAssignment() throws {
        let initial = WorkspaceDocument(variables: ["raw": 1e16])
        var result = try WorkspaceEvaluator.performAction("a->pi+raw-raw", in: initial)
        result.blocks += [MathBlock(source: "pi=0"), MathBlock(source: "real(x)=0"),
                          MathBlock(source: "complex(a,b)=0")]
        result.variables["raw"] = 0
        let engine = try reopen(result)
        XCTAssertEqual(try engine.evaluate("a"), .real(4))
        XCTAssertEqual(try engine.evaluate("sin(a)"), .real(0))
    }

    func testListReplacementKeepsSourceByPositionEvenAtIdenticalBits() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "L=[[pi,0],[0,pi]]")],
                                        variables: ["raw": Double.pi])
        let changed = try WorkspaceEvaluator.performAction("L[1][[1,2]]->[raw,pi],L[2][1]->raw", in: initial)
        let engine = try reopen(changed)
        let raw = try MathEngine().evaluate("sin(raw)", variables: ["raw": .pi])
        let expected = MathValue.list([.list([raw, .real(0)]), .list([raw, .real(0)])])
        XCTAssertEqual(try engine.evaluate("sin(L)"), expected)
        let plan = try engine.componentPlan("sin(L)", independentVariables: []).makeSession()
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [1, 1])), raw)
        XCTAssertEqual(try plan.evaluate(path: .init(indices: [2, 2])), .real(0))
    }

    func testActionReducersRetainBothTheirOrderAndTheirMathematicalMeaning() throws {
        let result = try WorkspaceEvaluator.performAction(
            "a->sum([1e16,pi,-1e16]),b->product([(pi+1e16)-1e16,2]),c->mean([pi,3*pi])", in: WorkspaceDocument())
        let engine = try reopen(result)
        XCTAssertEqual(try engine.evaluate("a"), .real(.pi))
        XCTAssertEqual(try engine.evaluate("b"), .real(8))
        XCTAssertEqual(try engine.evaluate("c"), .real(2 * .pi))
        XCTAssertEqual(try engine.evaluate("sin([a,b,c])"), .list([.real(0), .real(0), .real(0)]))
    }

    func testCoordinateAndActionScopesClearOnlyTheShadowedSource() throws {
        let document = WorkspaceDocument(blocks: [
            MathBlock(source: "a=pi"), MathBlock(source: "b=pi/2"),
            MathBlock(source: "f(x)=sin(a)+cos(b)+x")
        ])
        var engine = try reopen(document)
        engine.setVariable(name: "other", value: .real(.pi))
        XCTAssertEqual(try engine.evaluate("f(0)"), .real(0))
        XCTAssertEqual(try engine.evaluateScoped("f(0)", localBindings: ["a": .real(.pi)]), .real(0))
        let raw = try MathEngine().evaluate("sin(raw)", variables: ["raw": .pi])
        XCTAssertEqual(try engine.evaluateScoped("f(0)", contextBindings: ["a": .real(.pi)]), raw)
        XCTAssertEqual(try engine.evaluateScoped("sin(a)", localBindings: ["a": .real(.pi)]), raw)
        let integral = try engine.integrateFinite("sin(a)+f(0)", variable: "a", lower: 0, upper: .pi)
        XCTAssertEqual(try integral.resolvedValue().requireReal(), 2, accuracy: 1e-9)
    }

    func testExcessiveReplayFailsAtomicallyWithoutGrowingUnlimitedTrees() throws {
        var blocks = [MathBlock(source: "q0=(pi+1e16)-1e16")]
        for i in 1...18 {
            blocks.append(MathBlock(source: "q\(i)=q\(i-1)+q\(i-1)"))
        }
        let original = WorkspaceDocument(blocks: blocks)
        XCTAssertEqual(try reopen(original).evaluate("sin(q18)"), .real(0))
        XCTAssertThrowsError(try WorkspaceEvaluator.performAction("before->1,large->q18", in: original)) {
            XCTAssertEqual(($0 as? MathError)?.code, "resource_limit")
        }
        XCTAssertNil(original.actionState)
        XCTAssertEqual(original.blocks, blocks)
    }

    func testCompactEquivalentAngleCanBeUpdatedBeyondTheReplayDepth() throws {
        var document = WorkspaceDocument(blocks: [MathBlock(source: "a=pi/2")])
        for _ in 0..<110 {
            document = try WorkspaceEvaluator.performAction("a->-a", in: document)
        }
        let engine = try reopen(document)
        XCTAssertEqual(try engine.evaluate("a"), .real(Double.pi / 2))
        XCTAssertThrowsError(try engine.evaluate("tan(a)"))
        XCTAssertLessThan(document.blocks[0].source.utf8.count, 64)
    }

    func testMatrixCellsUseTheSameProjectionAsDirectMatrixConstruction() throws {
        let initial = WorkspaceDocument(blocks: [MathBlock(source: "M=matrix([[1,2]])")])
        let result = try WorkspaceEvaluator.performAction("M[1;1]->pi", in: initial)
        XCTAssertEqual(try reopen(result).evaluate("M"), try MathEngine().evaluate("matrix([[pi,2]])"))
    }
}
