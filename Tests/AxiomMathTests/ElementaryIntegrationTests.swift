import XCTest
@testable import AxiomMath

final class ElementaryIntegrationTests: XCTestCase {
    private func assertAntiderivative(_ source: String, points: [Double], mode: AngleMode = .radians, file: StaticString = #filePath, line: UInt = #line) throws {
        let engine = MathEngine(angleMode: mode)
        let primitive = try engine.integrateSymbolically(source)
        let derivative = try engine.derivative(primitive)
        for x in points {
            let expected = try engine.evaluateReal(source, variables: ["x": x])
            let recovered = try engine.evaluateReal(derivative, variables: ["x": x])
            XCTAssertEqual(recovered, expected, accuracy: 1e-9 * max(1, abs(expected)), "Derivative of primitive for \(source) at \(x)", file: file, line: line)
            let h = 1e-6
            let high = try engine.evaluateReal(primitive, variables: ["x": x + h])
            let low = try engine.evaluateReal(primitive, variables: ["x": x - h])
            XCTAssertEqual((high - low) / (2 * h), expected, accuracy: 3e-6 * max(1, abs(expected)), "Independent central difference for \(source) at \(x)", file: file, line: line)
        }
    }

    func testExactRationalPrimitivesForEveryQuadraticDiscriminantSign() throws {
        for mode in [AngleMode.radians, .degrees] {
            try assertAntiderivative("1/(1+x^2)", points: [-2, 0, 0.5, 2], mode: mode)
            try assertAntiderivative("(2*x+3)/(x^2+x+2)", points: [-2, 0, 0.5, 2], mode: mode)
            try assertAntiderivative("1/(x^2-1)", points: [-2, 0, 0.5, 2], mode: mode)
            try assertAntiderivative("1/(x-1)^2", points: [-2, 0, 2], mode: mode)
        }
        try assertAntiderivative("x^3/(x^2+1)", points: [-2, 0.5, 2])
        try assertAntiderivative("(x^2+1)/(2*x+3)", points: [-1, 0, 2])
    }

    func testTrigAndHyperbolicPrimitivesRespectAngleMode() throws {
        for mode in [AngleMode.radians, .degrees] {
            for source in ["tan(2*x+1)", "sec(x)^2", "csc(x)^2", "1/cos(x)^2", "sec(3*x-1)", "csc(2*x+1)", "sech(2*x)^2", "csch(x)^2"] {
                try assertAntiderivative(source, points: [0.2, 0.4], mode: mode)
            }
        }
    }

    func testDirectSubstitutionUsesVerifiedConstantDerivativeRatios() throws {
        for mode in [AngleMode.radians, .degrees] {
            try assertAntiderivative("2*x*cos(x^2)", points: [-0.7, 0, 0.8], mode: mode)
            try assertAntiderivative("cos(x)*exp(sin(x))", points: [-0.7, 0, 0.8], mode: mode)
            try assertAntiderivative("cos(1/x)/x^2", points: [-2, 0.5, 2], mode: mode)
        }
        try assertAntiderivative("6*x^2*exp(2*x^3+1)", points: [-0.7, 0, 0.8])
        try assertAntiderivative("2*x/sqrt(1+x^2)", points: [-0.7, 0, 0.8])
        try assertAntiderivative("1/sqrt(1-x^2)", points: [-0.7, 0, 0.8])
        try assertAntiderivative("1/sqrt(1+x^2)", points: [-2, 0, 2])
    }

    func testFiniteIntegrationByPartsForPolynomialTimesExponential() throws {
        try assertAntiderivative("x*exp(x)", points: [-2, 0, 2])
        try assertAntiderivative("(3*x^2+2*x-7)*exp(2*x+1)", points: [-1, 0, 1])
        try assertAntiderivative("x^4*exp(-3*x)", points: [-0.5, 0.5, 1])
    }

    func testOriginalDenominatorExclusionsSurviveIntegrationAndCancellation() throws {
        let engine = MathEngine()
        for source in ["x/x", "x^2/x", "1/(1/x)", "0*(1/x)", "cos(1/x)/x^2"] {
            let primitive = try engine.integrateSymbolically(source)
            XCTAssertThrowsError(try engine.evaluate(primitive, variables: ["x": 0]), source)
            try assertAntiderivative(source, points: [-2, 2])
        }
        XCTAssertThrowsError(try engine.evaluate(engine.integrateSymbolically("1/(x-1)^2"), variables: ["x": 1]))
        XCTAssertThrowsError(try engine.integrateSymbolically("sin(x^2)"))
        XCTAssertThrowsError(try engine.integrateSymbolically("exp(x^2)"))
        XCTAssertThrowsError(try engine.integrateSymbolically("1/(x^4+1)"))
    }
}
