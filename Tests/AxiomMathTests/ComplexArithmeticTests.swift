import Foundation
import XCTest
@testable import AxiomMath

final class ComplexArithmeticTests: XCTestCase {
    private struct Components: Decodable { let real: String; let imaginary: String }
    private struct Case: Decodable {
        let id: String
        let operation: String
        let expression: String
        let left: Components
        let right: Components
        let expected: Components?
        let expectedError: String?
    }
    private struct Fixture: Decodable { let cases: [Case] }

    func testFixedIndependentArithmeticReferences() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try JSONDecoder().decode(Fixture.self,
            from: Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/ComplexArithmetic.json")))
        let engine = MathEngine()
        for item in fixture.cases {
            do {
                let value = try engine.evaluate(item.expression)
                guard let expected = item.expected else { XCTFail("\(item.id): expected \(item.expectedError ?? "error")"); continue }
                guard case .complex(let actual) = value else { XCTFail("\(item.id): explicit complex type was lost"); continue }
                XCTAssertEqual(actual.real, try XCTUnwrap(Double(expected.real)), item.id)
                XCTAssertEqual(actual.imaginary, try XCTUnwrap(Double(expected.imaginary)), item.id)
                let left = ComplexNumber(real: try XCTUnwrap(Double(item.left.real)), imaginary: try XCTUnwrap(Double(item.left.imaginary)))
                let right = ComplexNumber(real: try XCTUnwrap(Double(item.right.real)), imaginary: try XCTUnwrap(Double(item.right.imaginary)))
                let primitive: ComplexNumber
                switch item.operation {
                case "*": primitive = try left.multiplied(by: right)
                case "/": primitive = try left.divided(by: right)
                default: primitive = try left.power(right)
                }
                XCTAssertEqual(primitive, actual, item.id)
            } catch let error as MathError {
                XCTAssertEqual(error.code, item.expectedError, "\(item.id): \(error)")
            }
        }
    }

    func testFiniteValidationAndCancellationStayStructured() async {
        XCTAssertThrowsError(try ComplexNumber(real: .infinity).multiplied(by: .init(real: 1)))
        XCTAssertThrowsError(try ComplexNumber(real: 1).divided(by: .init(real: .nan)))
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try ComplexNumber(real: 1.0000000000000002, imaginary: 1)
                    .multiplied(by: .init(real: 0.9999999999999998, imaginary: 1))
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
