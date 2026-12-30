import Foundation
import XCTest
@testable import AxiomMath

/// Independent regression values for cancellation and discontinuous decisions.
/// The same checked-in fixture is consumed by the CLI validation script. Its
/// decimal strings come from analytic identities or an independent 900-digit
/// mpmath calculation, never from the Axiom implementation under test.
final class HighPrecisionBoundaryRegressionTests: XCTestCase {
    private struct Fixture: Decodable {
        let schemaVersion: Int
        let angleMode: String
        let cases: [Case]
    }

    private struct Case: Decodable {
        let id: String
        let category: String
        let expression: String
        let digits: Int
        let expectedDecimal: String?
        let expectedError: String?
        let mathematicalBasis: String
    }

    private func assertCases(in category: String, file: StaticString = #filePath, line: UInt = #line) throws {
        // This is source-tree test data, not an application runtime dependency.
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = repository.appendingPathComponent("Docs/ValidationCases/HighPrecisionCancellation.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        XCTAssertEqual(fixture.schemaVersion, 1, file: file, line: line)
        XCTAssertEqual(fixture.angleMode, "radians", file: file, line: line)
        let cases = fixture.cases.filter { $0.category == category }
        XCTAssertFalse(cases.isEmpty, "Missing validation category \(category)", file: file, line: line)
        let engine = MathEngine()

        for item in cases {
            let message = "\(item.id): \(item.expression). \(item.mathematicalBasis)"
            guard (item.expectedDecimal == nil) != (item.expectedError == nil) else {
                XCTFail("A validation case needs exactly one expected outcome: \(item.id)", file: file, line: line)
                continue
            }
            do {
                let result = try engine.highPrecision(item.expression, digits: item.digits)
                if let expected = item.expectedDecimal {
                    // Full string equality includes all absolute fractional
                    // digits, the sign and every integer digit of large values.
                    XCTAssertEqual(result.decimal, expected, message, file: file, line: line)
                    XCTAssertEqual(result.digits, item.digits, message, file: file, line: line)
                } else {
                    XCTFail("Expected \(item.expectedError!), received \(result.decimal). \(message)", file: file, line: line)
                }
            } catch let error as MathError {
                if let expected = item.expectedError {
                    XCTAssertEqual(error.code, expected, message, file: file, line: line)
                } else {
                    XCTFail("Expected \(item.expectedDecimal!), received \(error.code): \(error.localizedDescription). \(message)", file: file, line: line)
                }
            } catch {
                XCTFail("Unexpected \(error). \(message)", file: file, line: line)
            }
        }
    }

    func testCancellationPreservesStrictInequalitiesAndBranchSelection() throws {
        try assertCases(in: "condition")
    }

    func testRoundedIntermediatesCannotBypassRealDomainRestrictions() throws {
        try assertCases(in: "domain")
    }

    func testRoundingAndIntegerFunctionsResolveTheCorrectSideOfABoundary() throws {
        try assertCases(in: "integer")
    }

    func testNonzeroCancelledBaseRetainsItsZeroPower() throws {
        try assertCases(in: "power")
    }

    func testAmplifiedSmallValuesRetainEveryRequestedAbsoluteDecimalPlace() throws {
        try assertCases(in: "magnitude")
    }

    func testFiniteValuesOnBothSidesOfPolesRemainFinite() throws {
        try assertCases(in: "pole")
    }

    func testExactBoundariesDomainFailuresAndLazyBranchesRemainCorrect() throws {
        try assertCases(in: "control")
    }

    func testNativeRootsAndReciprocalHyperbolicReferenceValuesAndDomains() throws {
        try assertCases(in: "roots-and-hyperbolic")
    }
}
