import Foundation
import XCTest
@testable import AxiomMath

final class RadianCollectionSourceTests: XCTestCase {
    func testReorderingDoesNotGuessFromIdenticalNumericValues() throws {
        var engine = MathEngine()
        engine.setVariable(name: "p", value: .real(.pi))
        let approximation = MathValue.real(sin(Double.pi)), exactTurn = MathValue.real(0)
        for (source, expected) in [
            ("sin([pi,p][1])", exactTurn), ("sin([pi,p][2])", approximation),
            ("sin(reverse([pi,p])[1])", approximation), ("sin(reverse([pi,p])[2])", exactTurn),
            ("sin(sort([p,pi],[2,1])[1])", exactTurn), ("sin(sort([p,pi],[2,1])[2])", approximation),
            ("sin(join([p],[pi])[2])", exactTurn), ("sin(slice([pi,p],1,1)[1])", exactTurn)
        ] {
            XCTAssertEqual(try engine.evaluate(source), expected, source)
            let session = try engine.componentPlan(source, independentVariables: []).makeSession()
            XCTAssertEqual(try session.evaluate(path: .init()), expected, source)
        }
        XCTAssertEqual(try engine.evaluate("sin([p,pi][[true,false]])"), .list([approximation]))
        XCTAssertEqual(try engine.evaluate("sin([p,pi][[2,1,2]])"), .list([exactTurn,approximation,exactTurn]))
        XCTAssertEqual(try engine.evaluate("sin(repeat([pi,p],[2,1]))"), .list([exactTurn,exactTurn,approximation]))
        XCTAssertEqual(try engine.evaluate("sin(unique([pi,p]))"), .list([exactTurn]))
        XCTAssertEqual(try engine.evaluate("sin(unique([p,pi]))"), .list([approximation]))
    }

    func testStandardReductionsCarryLinearTurnsOnly() throws {
        let engine = MathEngine()
        for source in ["sin(total([pi,pi]))", "sin(mean([pi,pi]))", "sin(sum(pi*k,k,1,3))",
                       "sin(sum([pi,pi]))", "sin((100*pi)%)"] {
            XCTAssertEqual(try engine.evaluateReal(source), 0, source)
        }
    }

    func testProductsRetainOnlyTheAffineSourceActuallyComputed() throws {
        let e = MathEngine()
        for input in ["sin(product([2,pi/6,3]))", "sin(product(if(k=2,pi,k),k,1,3))",
                      "sin(product(reverse([pi,2])))"] {
            XCTAssertEqual(try e.evaluateReal(input), 0, input)
            let session = try e.componentPlan(input, independentVariables: []).makeSession()
            XCTAssertEqual(try session.evaluate(path:.init()).requireReal(), 0, input)
        }
        let numeric = sin(Double.pi * Double.pi)
        for input in ["sin(product([pi,pi]))", "sin(product(pi,k,1,2))"] {
            XCTAssertEqual(try e.evaluateReal(input), numeric, accuracy: 2 * numeric.ulp)
            let session = try e.componentPlan(input, independentVariables: []).makeSession()
            XCTAssertEqual(try session.evaluate(path:.init()).requireReal(), numeric, accuracy: 2 * numeric.ulp)
        }
    }

    func testHugeConstantDoesNotFlattenPlottedSamples() throws {
        let radians = MathEngine(), degrees = MathEngine(angleMode: .degrees)
        let wave = try radians.componentPlan("sin(x+10^100)", independentVariables: ["x"]).makeSession()
        let shifted = try degrees.componentPlan("sin(360*10^80+x)", independentVariables: ["x"]).makeSession()
        for x in [-1,0,1] {
            let actual = try wave.evaluate(path: .init(), variables: ["x":Double(x)]).requireReal()
            let expected = try radians.evaluateReal("sin(10^100+(\(x)))")
            XCTAssertEqual(actual, expected)
            XCTAssertEqual(try shifted.evaluate(path: .init(), variables: ["x":Double(x*90)]), .real(Double(x)))
            XCTAssertEqual(try degrees.evaluateReal("sin(360*10^80+x)",variables:["x":Double(x*90)]), Double(x))
        }
    }
}
