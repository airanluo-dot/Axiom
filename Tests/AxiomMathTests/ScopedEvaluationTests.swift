import XCTest
@testable import AxiomMath

final class ScopedEvaluationTests: XCTestCase {
    func testLexicalLocalsDoNotBecomeFreeVariablesOfCalledFunctions() throws {
        var engine = MathEngine(); engine.setVariable(name: "x", value: .integer(2))
        try engine.define(name: "g", parameters: [], expression: "x")
        XCTAssertEqual(try engine.evaluateScoped("x+g()", localBindings: ["x":.integer(9)]), .integer(11))
        XCTAssertEqual(try engine.evaluateScoped("x+g()", localBindings: ["x":.integer(9)], contextBindings: ["x":.integer(3)]), .integer(12))
        XCTAssertEqual(try engine.evaluate("g()"), .integer(2))
    }

    func testActionNamespacesPreserveSameArgumentFunctionRandomness() throws {
        var engine = MathEngine(randomSeed: 8128)
        try engine.define(name: "f", parameters: ["x"], expression: "random()")
        let event = engine.actionEventEngine(executionIndex: 4)
        XCTAssertEqual(try event.evaluateScoped("f(1)", randomNamespace: "first"), try event.evaluateScoped("f(1)", randomNamespace: "second"))
        XCTAssertNotEqual(try event.evaluateScoped("random()", randomNamespace: "first"), try event.evaluateScoped("random()", randomNamespace: "second"))
        XCTAssertNotEqual(try event.evaluateScoped("f(1)"), try engine.actionEventEngine(executionIndex: 5).evaluateScoped("f(1)"))
        XCTAssertEqual(try engine.evaluate("f(1)"), try engine.evaluate("f(1)"))
    }
}
