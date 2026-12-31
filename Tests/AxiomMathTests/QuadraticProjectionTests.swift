import Foundation
import XCTest
@testable import AxiomMath

final class QuadraticProjectionTests: XCTestCase {
    private let engine = MathEngine()

    func testAnOversizedConjugateCannotInvalidateTheInRangeRoot() throws {
        for (source, interval, expected) in [
            ("x^2+1e400*x-1e400=0", 0.0...2.0, 1.0),
            ("x^2-1e400*x-1e400=0", -2.0...0.0, -1.0),
            ("-x^2-1e400*x+1e400=0", 0.0...2.0, 1.0),
            ("(x^2+1e400*x-1e400)*(x^2+1)=0", 0.0...2.0, 1.0)
        ] {
            let answer = try engine.solve(source, interval: interval)
            XCTAssertEqual(answer.status, .finite, source)
            XCTAssertTrue(answer.isComplete, source)
            XCTAssertEqual(answer.roots, [expected], source)
            let exact = try XCTUnwrap(answer.exactRoots.first)
            XCTAssertEqual(answer.exactRoots.count, 1)
            XCTAssertEqual(try engine.highPrecisionBinary64(exact), expected, source)
        }
    }

    func testExactMembershipPrecedesRoundingOntoAnEndpoint() throws {
        let below = "x^2+1e400*x-1e400=0"
        // The positive root is strictly below one. It rounds to one.
        let admitted = try engine.solve(below, interval: Double(1).nextDown...1)
        XCTAssertEqual(admitted.roots, [1])
        XCTAssertTrue(admitted.isComplete)
        for outside in [1.0...2.0, -2.0 ... -1.0] {
            let result = try engine.solve(below, interval: outside)
            XCTAssertEqual(result.status, .none)
            XCTAssertTrue(result.isComplete)
            XCTAssertTrue(result.roots.isEmpty)
        }
        let negative = "x^2+1e400*x+1e400=0"
        XCTAssertEqual(try engine.solve(negative, interval: -2 ... -1).roots, [-1])
        XCTAssertTrue(try engine.solve(negative, interval: -1...0).roots.isEmpty)
        let domain = "(x^2+1e400*x-1e400)^0=1"
        XCTAssertEqual(try engine.solve(domain, interval: 0...2).excludedPoints, admitted.roots)
        XCTAssertTrue(try engine.solve(domain, interval: 1...2).excludedPoints.isEmpty)
    }

    func testTinyConjugatesRespectBothRangeAndProjectionFailure() throws {
        let tiny = "x^2+1e-400*x-1e-800=0"
        XCTAssertEqual(try engine.solve(tiny, interval: 1...2).status, .none)
        XCTAssertEqual(try engine.solve("x^2-x+1e-400=0", interval: 0.5...1).roots, [1])
        for equation in [tiny, "x^2-x+1e-400=0"] {
            XCTAssertThrowsError(try engine.solve(equation, interval: 0...0.5)) { error in
                guard case MathError.resourceLimit = error else { return XCTFail("A nonzero in-range root underflows: \(error)") }
            }
        }
        let unit = Double.leastNonzeroMagnitude
        let small = try engine.solve("x^2-2e-646=0", interval: -1...1)
        XCTAssertEqual(small.roots, [-3 * unit, 3 * unit])
        XCTAssertTrue(small.isComplete)
    }

    func testBothRadicalSignsAndGraphHolesUseTheSameRounding() throws {
        let first = sqrt(2.0), second = sqrt(3.0)
        XCTAssertEqual(try engine.solve("x^2-2=0").roots, [-first, first])
        XCTAssertEqual(try engine.solve("x^4-5*x^2+6=0").roots, [-second, -first, first, second])
        // Independent exact rational enclosures in QuadraticProjection.json.
        let shifted = try engine.solve("x^2+2*x-1=0")
        XCTAssertEqual(shifted.roots, [-0x1.3504f333f9de6p+1, 0x1.a827999fcef32p-2])
        let graph = try XCTUnwrap(engine.analyzeRationalGraph("(x^2+2*x-1)^0"))
        XCTAssertEqual(graph.holes.map(\.x), shifted.roots)
        XCTAssertEqual(try engine.solve("(x^2+2*x-1)^0=1").excludedPoints, shifted.roots)
    }

    func testAnImprovedProjectionDoesNotBypassOriginalResidualChecks() throws {
        let ambiguous = try engine.solve("(x^2-2)/(x^2-2+1e-30)=0", interval: -2...2)
        XCTAssertEqual(ambiguous.status, .undetermined)
        XCTAssertFalse(ambiguous.isComplete)
        XCTAssertTrue(ambiguous.roots.isEmpty)
        var custom = engine
        custom.registerFunction(name: "sqrt") { _ in .integer(987) }
        let expected = try engine.solve("x^2-2=0")
        XCTAssertEqual(try custom.solve("x^2-2=0"), expected)
        for source in expected.exactRoots {
            XCTAssertTrue(source.contains("builtin(sqrt,"))
            XCTAssertEqual(abs(try custom.highPrecisionBinary64(source)), sqrt(2))
        }
    }
}
