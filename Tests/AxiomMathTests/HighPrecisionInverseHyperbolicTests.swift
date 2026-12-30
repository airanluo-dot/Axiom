import XCTest
@testable import AxiomMath

final class HighPrecisionInverseHyperbolicTests: XCTestCase {
    // Independent Python Decimal ln/sqrt identities at 900 decimal digits,
    // rounded half away from zero. No Axiom value generated these references.
    private let asinhOne = "0.88137358701954302523260932497979230902816032826163541075329560865337718422202609"
    private let acoshTwo = "1.31695789692481670862504634730796844402698197146751647976847225692046018541644398"
    private let atanhHalf = "0.54930614433405484569762261846126285232374527891137472586734716681874714660930448"

    func testReferenceValuesAliasesAndAngleMode() throws {
        for engine in [MathEngine(), MathEngine(angleMode: .degrees)] {
            for source in ["asinh(1)", "arcsinh(1)"] {
                XCTAssertEqual(try engine.highPrecision(source, digits: 80).decimal, asinhOne)
            }
            for source in ["acosh(2)", "arccosh(2)"] {
                XCTAssertEqual(try engine.highPrecision(source, digits: 80).decimal, acoshTwo)
            }
            for source in ["atanh(1/2)", "arctanh(1/2)"] {
                XCTAssertEqual(try engine.highPrecision(source, digits: 80).decimal, atanhHalf)
            }
            XCTAssertEqual(try engine.highPrecision("asinh(-1)", digits: 80).decimal, "-" + asinhOne)
            XCTAssertEqual(try engine.highPrecision("atanh(-1/2)", digits: 80).decimal, "-" + atanhHalf)
        }
    }

    func testSmallArgumentsRetainStrictInequalitiesAndAmplifiedValues() throws {
        let engine = MathEngine()
        for source in ["if(asinh(1e-100)<1e-100,1,0)", "if(atanh(1e-100)>1e-100,1,0)"] {
            XCTAssertEqual(try engine.highPrecision(source, digits: 20).decimal, "1.00000000000000000000")
        }
        XCTAssertEqual(try engine.highPrecision("1e150*acosh(1+1e-300)", digits: 20).decimal,
                       "1.41421356237309504880")
        XCTAssertEqual(try engine.highPrecision("1e100*asinh(1e-100)", digits: 20).decimal,
                       "1.00000000000000000000")
    }

    func testExactAndUncertainInputsRespectRealDomainBoundaries() throws {
        let engine = MathEngine()
        for source in ["acosh(1)", "asinh(0)", "atanh(0)"] {
            XCTAssertEqual(try engine.highPrecision(source, digits: 20).decimal, "0.00000000000000000000")
        }
        for source in ["acosh(0)", "acosh(1-1e-100)", "atanh(1)", "atanh(-1)",
                       "acosh(cos(1e-100))", "atanh(1+(1-cos(1e-100)))"] {
            XCTAssertThrowsError(try engine.highPrecision(source, digits: 20), source) { error in
                XCTAssertEqual((error as? MathError)?.code, "domain_error", source)
            }
        }
        // Evaluating invalid input is required even when the enclosing AST
        // could otherwise collapse two identical calls to a constant.
        XCTAssertThrowsError(try engine.highPrecision("acosh(0)-acosh(0)", digits: 20))
        XCTAssertThrowsError(try engine.highPrecision("if(atanh(1)=atanh(1),1,0)", digits: 20))
    }

    func testUserFunctionOverridesAndExplicitBuiltinsRemainDistinct() throws {
        let names = ["asinh", "arcsinh", "acosh", "arccosh", "atanh", "arctanh"]
        var engine = MathEngine()
        try engine.defineAll(names.enumerated().map { index, name in
            UserFunctionSource(name: name, parameters: ["x"], expression: "x+\(index+10)")
        })
        for (index, name) in names.enumerated() {
            XCTAssertEqual(try engine.highPrecision("\(name)(2)", digits: 20).decimal,
                           "\(index+12).00000000000000000000")
        }
        XCTAssertEqual(try engine.highPrecision("builtin(asinh,1)", digits: 80).decimal, asinhOne)
        XCTAssertEqual(try engine.highPrecision("builtin(arcsinh,1)", digits: 80).decimal, asinhOne)
        XCTAssertEqual(try engine.highPrecision("builtin(acosh,2)", digits: 80).decimal, acoshTwo)
        XCTAssertEqual(try engine.highPrecision("builtin(atanh,1/2)", digits: 80).decimal, atanhHalf)
        XCTAssertThrowsError(try engine.highPrecision("builtin(acosh,0)", digits: 20))
    }

    func testResourceLimitsAreNotHiddenByACompressingFunction() throws {
        XCTAssertThrowsError(try MathEngine().highPrecision("asinh(10^10001)", digits: 20)) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expected the intermediate size budget, received \(error)")
            }
        }
    }
}
