import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class FactoredConicIntersectionTests: XCTestCase {
    private func intersections(_ first: String, _ second: String) throws -> [MathPoint] {
        let engine = MathEngine()
        let result = try GeometryOperations.elementaryIntersections(engine.evaluate(first), engine.evaluate(second))
        return try XCTUnwrap(result)
    }

    private func assertCoordinates(_ points: [MathPoint], _ expected: [(Double, Double)], file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(points.count, expected.count, file: file, line: line)
        for (point, target) in zip(points, expected) {
            XCTAssertEqual(try point.x.requireReal(), target.0, accuracy: target.0.ulp, file: file, line: line)
            XCTAssertEqual(try point.y.requireReal(), target.1, accuracy: target.1.ulp, file: file, line: line)
        }
    }

    func testNearTangentRotatedEllipseRetainsFourSeparatePoints() throws {
        let first = "circle((0,0),1)", second = "conic(5,-6,5,0,0,-8+3e-20)"
        // Independent 150-digit Decimal values for
        // ((s*10^-10+t*sqrt(2-10^-20))/2, (s*10^-10-t*sqrt(2-10^-20))/2).
        let expected: [(Double, Double)] = [
            (-0.7071067812365476,0.7071067811365476),
            (-0.7071067811365476,0.7071067812365476),
            (0.7071067811365476,-0.7071067812365476),
            (0.7071067812365476,-0.7071067811365476)]
        let points = try intersections(first, second)
        try assertCoordinates(points, expected)
        XCTAssertEqual(try intersections(second, first), points)
        XCTAssertTrue(points.allSatisfy { !$0.coordinates.allSatisfy(\.isExact) })
    }

    func testExactHigherFactorCountCanProveEmptyIntersection() throws {
        // Circle substitution makes (x+y)^2=-10^-20. The QQ resultant is
        // irreducible quartic; exact FLINT Sturm count, not sampling, is zero.
        XCTAssertTrue(try intersections("circle((0,0),1)", "conic(5,-6,5,0,0,-8-3e-20)").isEmpty)
    }

    func testRepeatedTangentFactorsDoNotDuplicatePoints() throws {
        let h = sqrt(0.5)
        try assertCoordinates(intersections("circle((0,0),1)", "conic(5,-6,5,0,0,-8)"), [(-h,h),(h,-h)])
        try assertCoordinates(intersections("circle((0,0),1)", "conic(0,2,0,0,0,-1)"), [(-h,-h),(h,h)])
    }

    func testRationalCardinalCoordinatesRemainExact() throws {
        let points = try intersections("circle((0,0),1)", "conic(5,-6,5,0,0,-5)")
        try assertCoordinates(points, [(-1,0),(0,-1),(0,1),(1,0)])
        XCTAssertTrue(points.allSatisfy { $0.coordinates.allSatisfy(\.isExact) })
        XCTAssertEqual(points[0].y, .exact(0))
    }

    func testObliqueTranslatedConicsReuseExactCoordinateFactors() throws {
        let ellipse = "conic(10,24,17,32,54,-1)"
        let points = try intersections("circle((2,-3),5)", ellipse)
        XCTAssertEqual(points.count, 4)
        XCTAssertEqual(points, try intersections(ellipse, "conic(12,24,19,24,66,-25)"))
        try assertCoordinates(points, [(-2.519183588453085, -0.8606123086601862),
                                       (-1.319183588453085,0.7393876913398137),
                                       (5.319183588453085,-6.739387691339814),
                                       (6.519183588453085,-5.139387691339814)])
    }

    func testDifferentQuadraticFieldsRetainAllIndependentSigns() throws {
        let a = sqrt(2.0), b = sqrt(3.0)
        try assertCoordinates(intersections("conic(1,0,0,0,0,-2)", "conic(0,0,1,0,0,-3)"), [(-a,-b),(-a,b),(a,-b),(a,b)])
        // Cross-pairing a root from Q(sqrt(2)) with Q(sqrt(3)) is invalid.
        try assertCoordinates(intersections("conic(1,0,-1,0,0,0)", "conic(5,1,0,0,0,-12)"), [(-b,b),(-a,-a),(a,a),(b,-b)])
    }

    func testEquivalentRadicandsShareAnExactQuadraticField() throws {
        let a = sqrt(2.0)
        try assertCoordinates(intersections("conic(1,0,0,0,0,-2)", "conic(0,-2,1,0,0,0)"), [(-a,-2*a),(-a,0),(a,0),(a,2*a)])
    }

    func testResultantLeadingCoefficientArtifactsFailOriginalIncidence() throws {
        let points = try intersections("conic(0,1,0,0,0,-1)", "conic(0,1,0,1,0,0)")
        try assertCoordinates(points, [(-1,-1)])
        XCTAssertTrue(points.allSatisfy { $0.coordinates.allSatisfy(\.isExact) })
        let parabolas = try intersections("conic(1,0,0,0,-1,0)", "conic(0,0,1,-1,0,0)")
        try assertCoordinates(parabolas, [(0,0),(1,1)])
        XCTAssertTrue(parabolas.allSatisfy { $0.coordinates.allSatisfy(\.isExact) })
    }

    func testArcFiltersSupportingCircleAndRetainsClosedEndpoints() throws {
        let quarter = "arcCenter((0,0),(1,0),(0,1),true)"
        try assertCoordinates(intersections(quarter, "conic(5,-6,5,0,0,-5)"), [(0,1),(1,0)])
        XCTAssertTrue(try intersections(quarter, "conic(5,-6,5,0,0,-8+3e-20)").isEmpty)
        try assertCoordinates(intersections("arcCenter((0,0),(1,0),(1,0),true)", "conic(5,-6,5,0,0,-5)"), [(1,0)])
        try assertCoordinates(intersections("arcCenter((0,0),(1,1),(-1,1),true)", "conic(0,1,0,0,0,-1)"), [(1,1)])
    }

    func testCoordinateCollapseReportsFailureInsteadOfMerging() throws {
        XCTAssertThrowsError(try intersections("circle((0,0),1)", "conic(5,-6,5,0,0,-8+3e-40)")) { error in
            XCTAssertTrue(error.localizedDescription.contains("Distinct intersections"))
        }
    }

    func testRealIrreducibleQuarticStillRequiresAnotherBackend() throws {
        let engine = MathEngine()
        // Its Sturm count is positive, but constructing quartic coordinates is
        // outside this path. A nil result is not an empty or partial list.
        XCTAssertNil(try GeometryOperations.elementaryIntersections(engine.evaluate("circle((0,0),1)"), engine.evaluate("conic(5,-6,5,0,0,-8+6e-20)")))
    }

    func testDirectToleranceDoesNotMergeExactlyClassifiedTangencies() throws {
        let a = GeometryConic.quadratic(a: 1,b: 0,c: 1,d: 0,e: 0,f: -1)
        let b = GeometryConic.quadratic(a: 5,b: -6,c: 5,d: 0,e: 0,f: -8)
        let result = try GeometryOperations.conicIntersections(a,b,tolerance: 0.1)
        XCTAssertEqual(result.points.count, 2)
        XCTAssertEqual(result.points[0], GeometryPoint(x: -sqrt(0.5),y: sqrt(0.5)))
        XCTAssertTrue(result.method.contains("certified MPFR"))
        XCTAssertTrue(result.notes.contains { $0.contains("tolerance does not merge") })
    }
}
