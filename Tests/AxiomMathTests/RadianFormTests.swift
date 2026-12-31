import Foundation
import XCTest
@testable import AxiomMath

final class RadianFormTests: XCTestCase {
    func testRoundedConstantsAreNumericInputsWithoutPiProvenance() throws {
        let engine = MathEngine()
        for x in [Double.pi, -Double.pi/2, 3537118876014220, -3537118876014220,
                  Double(sign: .plus, exponent: 997, significand: .pi)] {
            let value = try engine.evaluateReal("sin(x)", variables: ["x": x])
            XCTAssertNotEqual(value, 0)
            XCTAssertEqual(value, sin(x), accuracy: 2 * sin(x).ulp)
            XCTAssertEqual(try engine.evaluateReal("sin(pi)", variables: ["pi": x]), value)
            XCTAssertEqual(try engine.evaluateReal("sin(builtin(pi))", variables: ["pi": x]), 0)
            XCTAssertEqual(try engine.evaluateReal("cos(x)", variables: ["x": x]), cos(x), accuracy: 2 * cos(x).ulp)
        }
        XCTAssertEqual(try engine.evaluateReal("sin(x)", variables: ["x": -0.0]).sign, .minus)
        XCTAssertEqual(try engine.evaluateReal("tan(x)", variables: ["x": -0.0]).sign, .minus)
    }

    func testExactTurnReductionPreservesDisplacementsAndDomains() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluateReal("sin((10^32+1)*tau+pi/6)"), 0.5)
        XCTAssertEqual(try engine.evaluateReal("cos(pi/2+1e-30)"), -1e-30)
        XCTAssertEqual(try engine.evaluateReal("tan(pi/2-1e-30)"), 1e30)
        XCTAssertEqual(try engine.evaluateReal("sin(pi+1e-300)"), -1e-300)
        XCTAssertEqual(try engine.evaluateReal("cos(-3*pi/2)"), 0)
        XCTAssertEqual(try engine.evaluateReal("cot(pi/2)"), 0)
        XCTAssertThrowsError(try engine.evaluate("tan((10^32+1)*tau+pi/2)"))
        XCTAssertThrowsError(try engine.evaluate("csc(pi/2+pi/2)"))
        XCTAssertThrowsError(try engine.evaluate("sin(pi/(1-1))"))
        XCTAssertThrowsError(try engine.evaluate("sin(pi+1e-500)"))
        XCTAssertEqual(try engine.evaluate("sin([pi,pi/6,[pi/2,-pi/2]])"),
                       .list([.real(0),.real(0.5),.list([.real(1),.real(-1)])]))
        XCTAssertEqual(try engine.evaluate("sin([1,2]*pi)"), .list([.real(0), .real(0)]))
    }

    func testSelectedListAndPlannedComponentsUseTheirOwnInputs() throws {
        let engine = MathEngine()
        let conditional = "if([true,false],sin([pi,1/0]),cos([1/0,builtin(pi)/2]))"
        XCTAssertEqual(try engine.evaluate(conditional), .list([.real(0), .real(0)]))
        let plan = try engine.componentPlan("[sin(pi),sin(builtin(pi)),cos(pi/2+1e-30),sin(x)]",
                                            independentVariables: ["x"]).makeSession()
        func evaluate(_ i: Int, _ extra: [String: Double] = [:]) throws -> Double {
            try plan.evaluate(path: .init(indices: [i]), variables: extra).requireReal()
        }
        XCTAssertEqual(try evaluate(1), 0)
        XCTAssertEqual(try evaluate(1, ["pi": .pi]), sin(Double.pi))
        XCTAssertEqual(try evaluate(2, ["pi": 0.123]), 0)
        XCTAssertEqual(try evaluate(3), -1e-30)
        XCTAssertEqual(try evaluate(4, ["x": 3537118876014220]), -0.13744648822779856, accuracy: 1e-16)
        let lazy = try engine.componentPlan(conditional, independentVariables: []).makeSession()
        for i in 1...2 { XCTAssertEqual(try lazy.evaluate(path: .init(indices: [i])), .real(0)) }
    }

    func testTurnsRespectTheCalleeScopeAndRebinding() throws {
        var engine = MathEngine()
        try engine.define(name: "wave", parameters: ["u"], expression: "sin(u)")
        try engine.define(name: "shifted", parameters: ["t"], expression: "wave(t+1e-30)")
        XCTAssertEqual(try engine.evaluateReal("wave(pi)"), 0)
        XCTAssertEqual(try engine.evaluateReal("wave(-pi)").sign, .minus)
        XCTAssertEqual(try engine.evaluateReal("shifted(pi)"), -1e-30)
        XCTAssertEqual(try engine.evaluateReal("wave(t) with t=pi"), 0)
        XCTAssertEqual(try engine.evaluateReal("shifted(x)", variables: ["x": .pi]), sin(Double.pi))
        XCTAssertEqual(try engine.evaluateReal("wave(x)", variables: ["x": .pi]), sin(Double.pi))
        XCTAssertEqual(try engine.evaluateReal("sum(sin(x),x,1,1) with x=pi"), sin(1))
        XCTAssertEqual(try engine.evaluateReal("wave(1) with u=pi"), sin(1))
        XCTAssertEqual(try engine.evaluateReal("integral(sin(t),t,0,1) with t=pi"), 1 - cos(1), accuracy: 1e-9)
        let session = try engine.componentPlan("shifted(pi)", independentVariables: []).makeSession()
        XCTAssertEqual(try session.evaluate(path: .init()).requireReal(), -1e-30)
    }

    func testOverriddenFunctionsAndDegreeModeRetainTheirMeaning() throws {
        var engine = MathEngine()
        try engine.define(name: "sin", parameters: ["u"], expression: "u+7")
        XCTAssertEqual(try engine.evaluateReal("sin(pi)"), .pi + 7)
        XCTAssertEqual(try engine.evaluateReal("builtin(sin,pi)"), 0)
        engine.registerFunction(name: "cos") { _ in .integer(19) }
        XCTAssertEqual(try engine.evaluate("cos(pi/2)"), .integer(19))
        XCTAssertEqual(try engine.evaluateReal("builtin(cos,pi/2)"), 0)
        let degrees = MathEngine(angleMode: .degrees)
        XCTAssertEqual(try degrees.evaluateReal("sin(pi)"), sin(Double.pi * .pi / 180), accuracy: 1e-15)
        XCTAssertEqual(try degrees.evaluateReal("sin(180)"), 0)
    }
}
