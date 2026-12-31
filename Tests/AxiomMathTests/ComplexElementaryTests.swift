import Foundation
import XCTest
@testable import AxiomMath

final class ComplexElementaryTests: XCTestCase {
    private struct Components: Decodable { let real: String; let imaginary: String }
    private struct Case: Decodable {
        let id: String
        let category: String
        let function: String
        let expression: String
        let input: Components
        let expected: Components?
        let expectedError: String?
        let ulpTolerance: Int
    }
    private struct Fixture: Decodable { let schemaVersion: Int; let cases: [Case] }

    private func assertCases(_ categories: Set<String>, file: StaticString = #filePath, line: UInt = #line) throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try JSONDecoder().decode(Fixture.self,
            from: Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/ComplexElementary.json")))
        XCTAssertEqual(fixture.schemaVersion, 1, file: file, line: line)
        let cases = fixture.cases.filter { categories.contains($0.category) }
        XCTAssertFalse(cases.isEmpty, file: file, line: line)
        let engine = MathEngine()
        for item in cases {
            let input = ComplexNumber(real: try XCTUnwrap(Double(item.input.real)),
                                      imaginary: try XCTUnwrap(Double(item.input.imaginary)))
            do {
                let evaluated = try engine.evaluate("\(item.function)(z)", bindings: ["z": .complex(input)])
                guard case .complex(let actual) = evaluated else {
                    XCTFail("\(item.id): an explicit complex result lost its type", file: file, line: line)
                    continue
                }
                guard let expected = item.expected else {
                    XCTFail("\(item.id): expected \(item.expectedError ?? "an error")", file: file, line: line)
                    continue
                }
                for (value, text) in [(actual.real, expected.real), (actual.imaginary, expected.imaginary)] {
                    let reference = try XCTUnwrap(Double(text))
                    XCTAssertTrue(value.isFinite, item.id, file: file, line: line)
                    if reference == 0 { XCTAssertEqual(value, 0, item.id, file: file, line: line) }
                    else {
                        XCTAssertNotEqual(value, 0, item.id, file: file, line: line)
                        XCTAssertEqual(value, reference, accuracy: reference.ulp * Double(item.ulpTolerance), item.id, file: file, line: line)
                    }
                }
                // Both literal construction and preexisting bound components
                // must choose the same principal branch, including -real(i).
                XCTAssertEqual(try engine.evaluate(item.expression), evaluated, item.id, file: file, line: line)
            } catch let error as MathError {
                XCTAssertEqual(error.code, item.expectedError, "\(item.id): \(error)", file: file, line: line)
            }
        }
    }

    func testSeventeenFunctionsAndExactIdentities() throws { try assertCases(["ordinary", "identity"]) }
    func testBranchCutsRetainSignedZeroSides() throws { try assertCases(["branch"]) }
    func testFiniteExtremesAndTinyComponents() throws { try assertCases(["range"]) }
    func testPolesAndEntireUnderflowAreExplicit() throws { try assertCases(["diagnostic"]) }

    func testNearUnitLogarithmKeepsPhaseAndSubnormalRealPart() throws {
        let small = Double(sign: .plus, exponent: -537, significand: 1)
        for name in ["ln", "log10", "log2"] {
            let zero = try XCTUnwrap(NativeComplexElementary.applyIfSupported(name,
                to: .init(real: 1, imaginary: -0.0), angleMode: .radians))
            XCTAssertEqual(zero.real, 0)
            XCTAssertEqual(zero.imaginary.sign, .minus, name)
        }
        // |1+i*2^-537|^2 = 1+2^-1074. The natural-log real
        // component rounds to zero, but division by log(2) before final
        // narrowing makes the base-two component one minimum subnormal.
        let baseTwo = try XCTUnwrap(NativeComplexElementary.applyIfSupported("log2",
            to: .init(real: 1, imaginary: small), angleMode: .radians))
        XCTAssertEqual(baseTwo.real, .leastNonzeroMagnitude)
        let justAbove = try XCTUnwrap(NativeComplexElementary.applyIfSupported("ln",
            to: .init(real: 1, imaginary: small.nextUp), angleMode: .radians))
        XCTAssertEqual(justAbove.real, .leastNonzeroMagnitude)
    }

    func testAliasesAnglesBroadcastAndFunctionOverrides() throws {
        let radians = MathEngine(), degrees = MathEngine(angleMode: .degrees)
        let input = ComplexNumber(real: 1, imaginary: 1)
        let circular = ["sin", "cos", "tan", "sec", "csc", "cot"]
        let inverse = ["asin", "acos", "atan", "asec", "acsc", "acot"]
        for name in circular {
            let adjusted = ComplexNumber(real: input.real * (.pi / 180), imaginary: input.imaginary * (.pi / 180))
            XCTAssertEqual(try degrees.evaluate("\(name)(z)", bindings: ["z": .complex(input)]),
                           try radians.evaluate("\(name)(z)", bindings: ["z": .complex(adjusted)]), name)
        }
        for name in inverse {
            let expected = try XCTUnwrap(radians.evaluate("\(name)(1+i)").complexValue)
            let actual = try XCTUnwrap(degrees.evaluate("\(name)(1+i)").complexValue)
            XCTAssertEqual(actual.real, expected.real * (180 / .pi))
            XCTAssertEqual(actual.imaginary, expected.imaginary * (180 / .pi))
        }
        for (alias, name) in [("arcsin", "asin"), ("arccos", "acos"), ("arctan", "atan"),
                              ("arcsec", "asec"), ("arccsc", "acsc"), ("arccot", "acot")] {
            XCTAssertEqual(try radians.evaluate("\(alias)(1+i)"), try radians.evaluate("\(name)(1+i)"))
        }
        XCTAssertEqual(try radians.evaluate("sqrt([complex(-4,-real(i)),complex(-4,0)])").listValue,
                       [.complex(.init(real: 0, imaginary: -2)), .complex(.init(real: 0, imaginary: 2))])
        var overridden = MathEngine()
        try overridden.define(name: "asin", parameters: ["z"], expression: "z+10")
        XCTAssertEqual(try overridden.evaluate("asin(i)"), .complex(.init(real: 10, imaginary: 1)))
        XCTAssertEqual(try overridden.evaluate("builtin(asin,i)"), try radians.evaluate("asin(i)"))
    }

    func testOrdinaryRealExactAndMPFRPathsRemainDistinct() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("sqrt(4)"), .integer(2))
        XCTAssertEqual(try engine.evaluate("sin(0)"), .real(0))
        XCTAssertEqual(try engine.evaluate("cos(0)"), .real(1))
        XCTAssertEqual(try engine.evaluate("1+2"), .integer(3))
        XCTAssertEqual(try engine.evaluate("1/3+1/6"), .exact(try Rational(1, 2)))
        XCTAssertEqual(try engine.evaluate("acot(0)").realValue, .pi / 2)
        XCTAssertEqual(try engine.evaluate("sqrt(-4)").complexValue, .init(real: 0, imaginary: 2))
        XCTAssertEqual(try engine.evaluate("ln(-1)").complexValue, .init(real: 0, imaginary: .pi))
        for expression in ["asin(2)", "acos(2)", "asec(0.5)", "acsc(0.5)"] {
            XCTAssertThrowsError(try engine.evaluate(expression)) { error in
                guard case MathError.domain = error else { return XCTFail("Real domains must remain unchanged") }
            }
        }
        XCTAssertEqual(try engine.highPrecision("exp(0)", digits: 30).decimal, "1.000000000000000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("sin(i)", digits: 30))
    }

    func testRealArithmeticDoesNotEraseComplexBranchSides() throws {
        let engine = MathEngine()
        let lower = ComplexNumber(real: -4, imaginary: -0.0)
        for source in ["z+0", "z-0", "z*1", "1*z", "z/1", "z^1"] {
            let value = try engine.evaluate(source, bindings: ["z": .complex(lower)])
            guard case .complex(let result) = value else { return XCTFail("\(source) erased complex type") }
            XCTAssertEqual(result.real, -4)
            XCTAssertEqual(result.imaginary.sign, .minus, source)
            XCTAssertEqual(try engine.evaluate("sqrt(\(source))", bindings: ["z": .complex(lower)]).complexValue,
                           .init(real: 0, imaginary: -2), source)
        }
        XCTAssertEqual(try engine.evaluate("sqrt(conj(z))", bindings: ["z": .complex(lower)]).complexValue,
                       .init(real: 0, imaginary: 2))
        for source in ["1/z", "z^(-1)"] {
            let actual = try XCTUnwrap(engine.evaluate(source, bindings: ["z": .complex(lower)]).complexValue)
            XCTAssertEqual(actual.real, -0.25)
            XCTAssertEqual(actual.imaginary.sign, .plus, source)
        }
        for (source, expected) in [("i^2", -1.0), ("i^4", 1.0), ("i^(-2)", -1.0), ("complex(2,0)^0", 1.0)] {
            XCTAssertEqual(try engine.evaluate(source), .complex(.init(real: expected)))
        }
        XCTAssertThrowsError(try engine.evaluate("complex(0,0)^0"))
    }

    func testCancelledNativeElementaryCallPropagatesCancellation() async {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try NativeComplexElementary.applyIfSupported("asin", to: .init(real: 1, imaginary: 1), angleMode: .radians)
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
