import XCTest
@testable import AxiomMath

final class ReciprocalDomainTests: XCTestCase {
    func testEveryBoundaryAndTheOpenIntervalsMatchTheRealDomain() throws {
        let engine = MathEngine()
        let laws: [(String, (Double) -> Bool)] = [
            ("asec(x)", { abs($0) >= 1 }), ("acsc(x)", { abs($0) >= 1 }),
            ("arcsec(x)", { abs($0) >= 1 }), ("arccsc(x)", { abs($0) >= 1 }),
            ("acoth(x)", { abs($0) > 1 }), ("asech(x)", { $0 > 0 && $0 <= 1 }),
            ("acsch(x)", { $0 != 0 }), ("csch(x)", { $0 != 0 }), ("coth(x)", { $0 != 0 }),
            ("root(x,4)", { $0 >= 0 }), ("root(x,-4)", { $0 > 0 }),
            ("nthroot(x,-3)", { $0 != 0 }), ("root(x,3)", { _ in true }),
            ("root(x,2*2)", { $0 >= 0 }), ("root(x,-(9/3))", { $0 != 0 })
        ]
        for (source, valid) in laws {
            let domain = try engine.inspectRealDomain(source)
            for x in [-2.0,-1.0,-0.25,-0.0,0.0,0.25,1.0,2.0,Double(1).nextUp,Double(1).nextDown] {
                var allowed = true
                for rule in domain.conditions {
                    XCTAssertNil(rule.when)
                    let condition = try engine.evaluate(rule.condition, variables: ["x": x])
                    allowed = allowed && condition == .boolean(true)
                }
                XCTAssertEqual(allowed, valid(x), "\(source) at \(x)")
                let evaluated = try? engine.evaluateReal(source, variables: ["x": x])
                XCTAssertEqual(evaluated != nil, valid(x), "Evaluation of \(source) at \(x)")
            }
        }
    }

    func testCoefficientsKeepScopeAndLazyBranchConditions() throws {
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["u"], expression: "coth(u-1)")
        let report = try engine.inspectRealDomain("if(x<0,f(x+1),asech(x+1))")
        XCTAssertEqual(report.conditions.count, 2)
        for rule in report.conditions {
            let guardExpression = try XCTUnwrap(rule.when)
            for x in [-2.0,0,0.25] {
                if try engine.evaluate(guardExpression, variables: ["x":x]) == .boolean(true) {
                    XCTAssertEqual(try engine.evaluate(rule.condition, variables: ["x":x]), .boolean(x <= 0))
                }
            }
        }
        try engine.define(name: "coth", parameters: ["v"], expression: "v+1")
        XCTAssertTrue(try engine.inspectRealDomain("coth(x)").conditions.isEmpty)
        XCTAssertEqual(try engine.inspectRealDomain("builtin(coth,x)").conditions.count, 1)
    }
}
