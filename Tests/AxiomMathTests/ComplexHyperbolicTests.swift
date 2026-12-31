import Foundation
import XCTest
@testable import AxiomMath

final class ComplexHyperbolicTests: XCTestCase {
    private struct Components: Decodable {
        let real: String
        let imaginary: String
    }
    private struct Case: Decodable {
        let id: String
        let category: String
        let function: String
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
            from: Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/ComplexHyperbolic.json")))
        XCTAssertEqual(fixture.schemaVersion, 1, file: file, line: line)
        let cases = fixture.cases.filter { categories.contains($0.category) }
        XCTAssertFalse(cases.isEmpty, file: file, line: line)
        let engine = MathEngine()
        for item in cases {
            let input = ComplexNumber(real: try XCTUnwrap(Double(item.input.real)),
                                      imaginary: try XCTUnwrap(Double(item.input.imaginary)))
            do {
                let evaluated = try engine.evaluate("\(item.function)(z)", bindings: ["z": .complex(input)])
                let actual = try XCTUnwrap(evaluated.complexValue)
                guard let expected = item.expected else {
                    XCTFail("\(item.id): expected \(item.expectedError ?? "an error"), received \(actual)", file: file, line: line)
                    continue
                }
                for (value, text) in [(actual.real, expected.real), (actual.imaginary, expected.imaginary)] {
                    let reference = try XCTUnwrap(Double(text))
                    XCTAssertTrue(value.isFinite, item.id, file: file, line: line)
                    if reference == 0 {
                        XCTAssertEqual(value, 0, item.id, file: file, line: line)
                    } else {
                        // A nonzero tiny component cannot pass via a fixed
                        // absolute tolerance that also accepts zero.
                        XCTAssertNotEqual(value, 0, item.id, file: file, line: line)
                        XCTAssertEqual(value, reference, accuracy: reference.ulp * Double(item.ulpTolerance),
                                       item.id, file: file, line: line)
                    }
                }
            } catch let error as MathError {
                XCTAssertEqual(error.code, item.expectedError, "\(item.id): \(error)", file: file, line: line)
            }
        }
    }

    func testAllTwelveOperationsAndIndependentIdentities() throws {
        try assertCases(["ordinary", "identity"])
        XCTAssertTrue(NativeComplexHyperbolic.backendDescription.contains("C99 complex"))
        XCTAssertEqual(try MathEngine().evaluate("cosh(i*pi)").complexValue, .init(real: -1))
    }

    func testPrincipalBranchesOnBothSidesAndSignedZeroCuts() throws {
        try assertCases(["branch"])
        for name in ["sinh", "tanh", "asinh", "atanh"] {
            let result = try XCTUnwrap(NativeComplexHyperbolic.applyIfSupported(name,
                to: ComplexNumber(real: -0.0, imaginary: -0.0)))
            XCTAssertEqual(result.real, 0)
            XCTAssertEqual(result.imaginary, 0)
            XCTAssertEqual(result.real.sign, .minus, name)
            XCTAssertEqual(result.imaginary.sign, .minus, name)
        }
    }

    func testLargeFiniteAndSubnormalOutputsAvoidIntermediateRangeLoss() throws {
        try assertCases(["range"])
    }

    func testTinyComponentsAndSignedZeroSurviveSwiftAndCodable() throws {
        for (name, input) in [
            ("tanh", ComplexNumber(real: 350, imaginary: 1)),
            ("tanh", ComplexNumber(real: -350, imaginary: -1)),
            ("atanh", ComplexNumber(real: 1e308, imaginary: 1e308)),
            ("atanh", ComplexNumber(real: -1e308, imaginary: -1e308)),
            ("atanh", ComplexNumber(real: 1e308, imaginary: -0.0)),
            ("tanh", ComplexNumber(real: 350, imaginary: -0.0)),
            ("tanh", ComplexNumber(real: -0.0, imaginary: -0.0))
        ] {
            let native = try XCTUnwrap(NativeComplexHyperbolic.applyIfSupported(name, to: input))
            let evaluated = try MathEngine().evaluate("\(name)(z)", bindings: ["z": .complex(input)])
            let engine = try XCTUnwrap(evaluated.complexValue)
            let restored = try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(evaluated))
            let decoded = try XCTUnwrap(restored.complexValue)
            for actual in [engine, decoded] {
                XCTAssertEqual(actual.real.bitPattern, native.real.bitPattern, name)
                XCTAssertEqual(actual.imaginary.bitPattern, native.imaginary.bitPattern, name)
            }
            if input.imaginary != 0 {
                XCTAssertNotEqual(engine.real, 0, name)
                XCTAssertNotEqual(engine.imaginary, 0, name)
            } else if name == "tanh" {
                XCTAssertEqual(native.imaginary.sign, input.imaginary.sign)
                if input.real == 0 { XCTAssertEqual(native.real.sign, input.real.sign) }
            }
        }
    }

    func testPolesAndUnrepresentableNonzeroValuesHaveExplicitDiagnostics() throws {
        try assertCases(["diagnostic"])
        for value in [ComplexNumber(real: .infinity, imaginary: 1),
                      ComplexNumber(real: 1, imaginary: .nan)] {
            XCTAssertThrowsError(try NativeComplexHyperbolic.applyIfSupported("cosh", to: value)) { error in
                guard case MathError.domain = error else { return XCTFail("Expected finite-input diagnostic") }
            }
        }
    }

    func testAliasesAngleModesUserOverridesAndBroadcastUseOneEngine() throws {
        let radians = MathEngine(), degrees = MathEngine(angleMode: .degrees)
        for name in ["sinh", "cosh", "tanh", "sech", "csch", "coth", "asinh", "acosh", "atanh", "asech", "acsch", "acoth"] {
            XCTAssertEqual(try degrees.evaluate("\(name)(1+i)"), try radians.evaluate("\(name)(1+i)"), name)
        }
        for (alias, name) in [("arcsinh", "asinh"), ("arccosh", "acosh"), ("arctanh", "atanh")] {
            XCTAssertEqual(try radians.evaluate("\(alias)(1+i)"), try radians.evaluate("\(name)(1+i)"))
        }
        XCTAssertEqual(try radians.evaluate("cosh([i*pi,0])").listValue,
                       [.complex(.init(real: -1)), .real(1)])
        var overridden = MathEngine()
        try overridden.define(name: "cosh", parameters: ["z"], expression: "z+10")
        XCTAssertEqual(try overridden.evaluate("cosh(i)"), .complex(.init(real: 10, imaginary: 1)))
        XCTAssertEqual(try overridden.evaluate("builtin(cosh,i)"), try radians.evaluate("cosh(i)"))
    }

    func testOrdinaryRealDomainsAndHighPrecisionContractRemainUnchanged() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("cosh(0)"), .real(1))
        XCTAssertEqual(try engine.evaluate("asinh(0)"), .real(0))
        for source in ["acosh(0)", "atanh(1)", "atanh(2)", "asech(-1)", "acoth(0)"] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                guard case MathError.domain = error else { return XCTFail("The real-domain rule must remain explicit") }
            }
        }
        XCTAssertEqual(try engine.highPrecision("cosh(0)", digits: 30).decimal, "1.000000000000000000000000000000")
        XCTAssertThrowsError(try engine.highPrecision("cosh(i)", digits: 30))
        // Existing complex functions retain their established paths.
        XCTAssertEqual(try engine.evaluate("sqrt(-4)").complexValue, .init(real: 0, imaginary: 2))
        XCTAssertEqual(try engine.evaluate("ln(-1)").complexValue, .init(real: 0, imaginary: .pi))
    }

    func testCancelledComplexRuntimeCallPropagatesCancellation() async {
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try NativeComplexHyperbolic.applyIfSupported("cosh", to: .init(real: 1, imaginary: 1))
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
