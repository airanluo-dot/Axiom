import Foundation
import XCTest
@testable import AxiomNumerics

final class SmallEigenTests: XCTestCase {
    private struct Root: Decodable { let real: String; let imaginary: String }
    private struct Arguments: Decodable { let values: [[Double]] }
    private struct Request: Decodable { let arguments: Arguments }
    private struct Case: Decodable {
        let id: String
        let request: Request
        let expectedEigenvalues: [Root]?
        let expectedError: String?
    }
    private struct Fixture: Decodable { let cases: [Case] }

    func testIndependentClosedFormEigenvaluesAndNormalizedVectors() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try JSONDecoder().decode(Fixture.self,
            from: Data(contentsOf: root.appendingPathComponent("Docs/ValidationCases/SmallEigen.json")))
        func ordered(_ roots: [ComplexScalar]) -> [ComplexScalar] {
            roots.sorted { $0.real == $1.real ? $0.imaginary < $1.imaginary : $0.real < $1.real }
        }
        for item in fixture.cases {
            let matrix = try Matrix(item.request.arguments.values)
            if item.expectedError != nil {
                XCTAssertThrowsError(try matrix.eigendecomposition(), item.id)
                continue
            }
            let result = try matrix.eigendecomposition()
            let reference = try XCTUnwrap(item.expectedEigenvalues).map {
                ComplexScalar(real: try XCTUnwrap(Double($0.real)), imaginary: try XCTUnwrap(Double($0.imaginary)))
            }
            XCTAssertEqual(ordered(result.eigenvalues), ordered(reference), item.id)
            XCTAssertTrue(result.method.contains("GMP/MPFR"), item.id)
            XCTAssertTrue(result.maximumResidual.isFinite && result.maximumResidual >= 0, item.id)
            for column in 0..<2 {
                let norm = hypot(result.eigenvectors[0][column].magnitude, result.eigenvectors[1][column].magnitude)
                XCTAssertEqual(norm, 1, accuracy: 2e-15, item.id)
            }
        }
    }

    func testOriginalNonzeroDiagonalRootsAndStructuredCancellation() async throws {
        let result = try Matrix([[1e300,0],[0,1e-100]]).eigendecomposition()
        XCTAssertEqual(result.eigenvalues.map(\.real), [1e300,1e-100])
        XCTAssertEqual(result.maximumResidual, 0)
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try Matrix([[1,1],[1,1.0000000000000002]]).eigendecomposition(); return false }
            catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(cancelled)
    }
}
