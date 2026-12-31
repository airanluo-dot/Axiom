import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class GeneralConicIntersectionTests: XCTestCase {
    private let circle = "circle((0,0),1)"
    private let near = "conic(1,0,2,1/2,0,-3/2-1e-40)"

    private func points(_ first: String, _ second: String, count: Int,
                        file: StaticString = #filePath, line: UInt = #line) throws -> [MathPoint] {
        let engine = MathEngine()
        let result = try GeometryOperations.elementaryIntersections(engine.evaluate(first), engine.evaluate(second))
        XCTAssertEqual(result?.count, count, "The original conics need a complete coordinate result before projection",
                       file: file, line: line)
        return result ?? []
    }

    private var storedFirst: GeometryConic {
        .quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: -1)
    }
    private var storedSecond: GeometryConic {
        .quadratic(a: 1, b: 0, c: 2, d: 0.5, e: 0, f: -1.5 - 0x1p-40)
    }

    func testOriginalNonconcentricEllipsesRetainFourPointsAndTinyTransverseCoordinates() throws {
        let result = try points(circle, near, count: 4)
        guard result.count == 4 else { return }
        let small = try result.filter { abs(try $0.y.requireReal()) < 1e-10 }
        XCTAssertEqual(small.count, 2)
        guard small.count == 2 else { return }
        XCTAssertGreaterThan(abs(try small[0].y.requireReal()), 1e-21)
        XCTAssertLessThan(try small[0].y.requireReal(), 0)
        XCTAssertGreaterThan(try small[1].y.requireReal(), 0)
        XCTAssertEqual(try points(near, circle, count: 4), result)
    }

    func testTwoNoncircularCrossTermConicsRetainTheirFourOriginalIntersections() throws {
        let result = try points("conic(1,-2,2,0,0,-1)",
                                "conic(1,-2,3,1/2,-1/2,-3/2-1e-40)", count: 4)
        guard result.count == 4 else { return }
        let tiny = try result.filter { abs(try $0.y.requireReal()) < 1e-10 }
        XCTAssertEqual(tiny.count, 2)
        XCTAssertTrue(try tiny.allSatisfy { try $0.y.requireReal() != 0 })
    }

    func testCubicCoordinatesKeepTheExactRationalIntersection() throws {
        let result = try points(circle, "conic(1,1,2,1,1,-2)", count: 2)
        guard result.count == 2 else { return }
        XCTAssertEqual(result[1], try MathPoint([.integer(1), .integer(0)]))
        XCTAssertTrue(result[1].coordinates.allSatisfy(\.isExact))
        XCTAssertTrue(result[0].coordinates.allSatisfy { !$0.isExact })
    }

    func testDirectStoredBinary64CoefficientsRetainTheSameFourPoints() throws {
        let result = try GeometryOperations.conicIntersections(storedFirst, storedSecond)
        XCTAssertEqual(result.points.count, 4)
        let small = result.points.filter { abs($0.y) < 1e-5 }
        XCTAssertEqual(small.count, 2)
        XCTAssertTrue(small.allSatisfy { abs($0.y) > 1e-7 })
    }

    func testLooseDisplayToleranceCannotMergeExactAlgebraicIntersections() throws {
        let exact = try GeometryOperations.conicIntersections(storedFirst, storedSecond)
        let loose = try GeometryOperations.conicIntersections(storedFirst, storedSecond, tolerance: 0.1)
        XCTAssertEqual(loose.points.count, 4)
        XCTAssertEqual(loose.points, exact.points)
        XCTAssertEqual(loose.tolerance, 0.1)
    }

    func testStoredDocumentReopensBeforeUsingTheSharedIntersectionKernel() throws {
        let document = GeometryDocument(nodes: [
            .init(id: "a", construction: .conic(storedFirst)),
            .init(id: "b", construction: .conic(storedSecond))
        ])
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(reopened, document)
        let values = try reopened.evaluate()
        let first = try XCTUnwrap(values["a"]), second = try XCTUnwrap(values["b"])
        let result = try GeometryOperations.intersections(first, second)
        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(result, try GeometryOperations.conicIntersections(storedFirst, storedSecond).points)
    }

    func testRepeatedTangenciesAndTheEmptyLocusRemainDistinct() throws {
        XCTAssertEqual(try points(circle, "conic(1,0,2,1/2,0,-3/2)", count: 3).count, 3)
        XCTAssertEqual(try points(circle, "conic(1,0,2,1/2,0,-33/16)", count: 2).count, 2)
        XCTAssertTrue(try points(circle, "conic(1,0,2,1/2,0,-17/8)", count: 0).isEmpty)
    }

    func testDistinctIrrationalPointsCannotCollapseIntoOneProjectedPoint() throws {
        let engine = MathEngine()
        let first = try engine.evaluate(circle)
        let second = try engine.evaluate("conic(41/25,-24/25,34/25,3/10,2/5,-3/2-1e-40)")
        XCTAssertThrowsError(try GeometryOperations.elementaryIntersections(first, second)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Distinct intersections"))
        }
    }

    func testRequiredNonzeroCoordinateCannotBeSilentlyProjectedToZero() throws {
        let engine = MathEngine()
        let first = try engine.evaluate(circle)
        let second = try engine.evaluate("conic(1,0,2,1/2,0,-3/2-1e-650)")
        XCTAssertThrowsError(try GeometryOperations.elementaryIntersections(first, second)) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
            XCTAssertTrue(error.localizedDescription.contains("binary64"))
        }
    }

    func testCancellationPrecedesTheNewAlgebraicBackend() async {
        let result = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                let engine = MathEngine()
                _ = try GeometryOperations.elementaryIntersections(
                    engine.evaluate("circle((0,0),1)"),
                    engine.evaluate("conic(1,0,2,1/2,0,-3/2-1e-40)"))
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(result)
    }
}
