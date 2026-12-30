import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class EquationSystemTests: XCTestCase {
    private func solve(_ equations: [String], _ unknowns: [String] = ["x", "y"], initial: [Double]? = nil) throws -> JSONValue {
        var arguments: [String: JSONValue] = ["equations": try .from(equations), "unknowns": try .from(unknowns)]
        if let initial { arguments["initial"] = try .from(initial) }
        return try AutomationService().execute(.init(operation: "solve.system", arguments: arguments))
    }
    func testAffineEquationsKeepFractionsAndDistinguishSolutionSets() throws {
        let unique = try solve(["x+y=1/3", "x-y=1/5"])
        XCTAssertEqual(unique["status"], .string("unique"))
        XCTAssertEqual(try unique["solution"]["x"].decode(MathValue.self), .exact(try Rational(4, 15)))
        XCTAssertEqual(unique["isComplete"], .bool(true))
        let infinite = try solve(["x+y=1", "2*x+2*y=2"])
        XCTAssertEqual(infinite["status"], .string("infinite"))
        XCTAssertEqual(try infinite["nullspaceBasis"].decode([[MathValue]].self), [[.integer(-1), .integer(1)]])
        XCTAssertEqual(try solve(["x+y=1", "2*x+2*y=3"])["status"], .string("none"))
    }
    func testUnicodeAliasesAndSharedFunctionsUseOneEquationContext() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=2*t+1")])
        let output = try AutomationService().execute(.init(operation: "solve.system", arguments: ["document": .from(document), "equations": .from(["f(θ)+y=5", "theta-y=1"]), "unknowns": .from(["θ", "y"])]))
        XCTAssertEqual(try output["solution"]["theta"].decode(MathValue.self), .exact(try Rational(5, 3)))
        XCTAssertThrowsError(try solve(["theta=1"], ["θ", "theta"]))
    }
    func testVariableDenominatorsAndFailedSearchNeverBecomeNoSolutionProofs() throws {
        XCTAssertThrowsError(try solve(["(x^2-1)/(x-1)=2"], ["x"]))
        let notRoot = try solve(["x^2+1=0"], ["x"], initial: [0])
        XCTAssertEqual(notRoot["status"], .string("undetermined"))
        XCTAssertEqual(notRoot["verifiedWithinTolerance"], .bool(false))
        let circle = try solve(["x^2+y^2=5", "x-y=1"], initial: [1.8, 0.8])
        XCTAssertEqual(circle["status"], .string("candidate"))
        XCTAssertEqual(circle["solution"]["x"].numberValue ?? 0, 2, accuracy: 1e-7)
        XCTAssertEqual(circle["solution"]["y"].numberValue ?? 0, 1, accuracy: 1e-7)
        XCTAssertEqual(circle["isComplete"], .bool(false))
    }
}
