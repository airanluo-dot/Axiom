import XCTest
@testable import AxiomGeometry

final class ConicIntersectionTests: XCTestCase {
    private let origin = GeometryPoint(x: 0, y: 0)
    private func signedPoints(x: Double, y: Double) -> [GeometryPoint] {
        let signs: [Double] = [-1, 1]
        var points: [GeometryPoint] = []
        for xSign in signs {
            for ySign in signs {
                points.append(GeometryPoint(x: xSign * x, y: ySign * y))
            }
        }
        return points
    }
    private func assertMatches(_ actual: [GeometryPoint], _ expected: [GeometryPoint], accuracy: Double = 1e-7, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for point in expected { XCTAssertTrue(actual.contains { $0.distance(to: point) <= accuracy }, "Missing \(point), received \(actual)", file: file, line: line) }
    }
    func testCircleEllipseFourIntersectionsAndOriginalResiduals() throws {
        let circle = GeometryConic.ellipse(center: origin, semiMajor: 1, semiMinor: 1, rotation: 0)
        let ellipse = GeometryConic.ellipse(center: origin, semiMajor: 2, semiMinor: 0.5, rotation: 0)
        let result = try GeometryOperations.conicIntersections(circle, ellipse)
        let x = sqrt(0.8), y = sqrt(0.2)
        assertMatches(result.points, signedPoints(x: x, y: y))
        XCTAssertLessThan(result.maximumNormalizedResidual, 1e-9)
        for point in result.points { XCTAssertEqual(circle.value(at: point), 0, accuracy: 1e-8); XCTAssertEqual(ellipse.value(at: point), 0, accuracy: 1e-8) }
        let bridged = try GeometryOperations.intersections(.circle(GeometryCircle(center: origin, radius: 1)), .conic(ellipse))
        assertMatches(bridged, result.points)
    }
    func testTangencyDoesNotDisappearOrProduceTwoBranches() throws {
        let first = GeometryConic.ellipse(center: origin, semiMajor: 1, semiMinor: 1, rotation: 0)
        let second = GeometryConic.ellipse(center: GeometryPoint(x: 2, y: 0), semiMajor: 1, semiMinor: 1, rotation: 0)
        assertMatches(try GeometryOperations.conicIntersections(first, second).points, [GeometryPoint(x: 1, y: 0)])
    }
    func testRotatedTranslatedConicsPreserveAllFourIntersections() throws {
        let theta: Double = Double.pi / 5
        let center = GeometryPoint(x: 3, y: -2)
        let circle = GeometryConic.ellipse(center: center, semiMajor: 1, semiMinor: 1, rotation: theta)
        let ellipse = GeometryConic.ellipse(center: center, semiMajor: 2, semiMinor: 0.5, rotation: theta)
        let x: Double = sqrt(0.8)
        let y: Double = sqrt(0.2)
        let cosine: Double = cos(theta)
        let sine: Double = sin(theta)
        var expected: [GeometryPoint] = []
        for local in signedPoints(x: x, y: y) {
            let rotatedX: Double = local.x * cosine - local.y * sine
            let rotatedY: Double = local.x * sine + local.y * cosine
            expected.append(GeometryPoint(x: center.x + rotatedX, y: center.y + rotatedY))
        }
        assertMatches(try GeometryOperations.conicIntersections(circle, ellipse).points, expected)
    }
    func testNoIntersectionAndEmptyRealConicAreEmpty() throws {
        let circle = GeometryConic.ellipse(center: origin, semiMajor: 1, semiMinor: 1, rotation: 0)
        let distant = GeometryConic.ellipse(center: GeometryPoint(x: 5, y: 0), semiMajor: 1, semiMinor: 1, rotation: 0)
        XCTAssertTrue(try GeometryOperations.conicIntersections(circle, distant).points.isEmpty)
        let imaginary = GeometryConic.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: 1)
        XCTAssertTrue(try GeometryOperations.conicIntersections(imaginary, imaginary).points.isEmpty)
    }
    func testPointConicsAndSharedLineDegeneracies() throws {
        let point = GeometryConic.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: 0)
        assertMatches(try GeometryOperations.conicIntersections(point, point).points, [origin])
        let axes = GeometryConic.quadratic(a: 0, b: 1, c: 0, d: 0, e: 0, f: 0)
        let circle = GeometryConic.ellipse(center: origin, semiMajor: 1, semiMinor: 1, rotation: 0)
        assertMatches(try GeometryOperations.conicIntersections(axes, circle).points, [GeometryPoint(x: 1,y: 0),GeometryPoint(x: -1,y: 0),GeometryPoint(x: 0,y: 1),GeometryPoint(x: 0,y: -1)])
        let shared = GeometryConic.quadratic(a: 1, b: 1, c: 0, d: -1, e: 0, f: 0)
        XCTAssertThrowsError(try GeometryOperations.conicIntersections(axes, shared)) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected infinite intersection diagnostic, got \(error)") }
        }
        XCTAssertThrowsError(try GeometryOperations.conicIntersections(circle, circle))
    }
    func testVerticalLinePairsAndParabolas() throws {
        let vertical = GeometryConic.quadratic(a: 1, b: 0, c: 0, d: 0, e: 0, f: -1)
        let horizontal = GeometryConic.quadratic(a: 0, b: 0, c: 1, d: 0, e: 0, f: -1)
        assertMatches(try GeometryOperations.conicIntersections(vertical, horizontal).points, signedPoints(x: 1, y: 1))
        let parabola = GeometryConic.quadratic(a: 1, b: 0, c: 0, d: 0, e: -1, f: 0)
        let inverted = GeometryConic.quadratic(a: 1, b: 0, c: 0, d: 0, e: 1, f: -2)
        assertMatches(try GeometryOperations.conicIntersections(parabola, inverted).points, [GeometryPoint(x: -1,y: 1),GeometryPoint(x: 1,y: 1)])
    }

    func testSharedObliqueLineAndScaledCoincidentConicsAreInfinite() throws {
        // (x+y-1)(x-y+2) and (x+y-1)(2x+3y+1) share an oblique line.
        let first = GeometryConic.quadratic(a: 1,b: 0,c: -1,d: 1,e: 3,f: -2)
        let second = GeometryConic.quadratic(a: 2,b: 5,c: 3,d: -1,e: -2,f: -1)
        let circle = GeometryConic.quadratic(a: 1,b: 0,c: 1,d: 0,e: 0,f: -1)
        let scaledCircle = GeometryConic.quadratic(a: 3,b: 0,c: 3,d: 0,e: 0,f: -3)
        let pairs: [(GeometryConic, GeometryConic)] = [(first, second), (circle, scaledCircle)]
        for pair in pairs {
            XCTAssertThrowsError(try GeometryOperations.conicIntersections(pair.0, pair.1)) { error in
                guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected infinite common component, got \(error)") }
            }
        }
    }

    func testHyperbolasUseAllValidatedRealBranches() throws {
        let hyperbola = GeometryConic.quadratic(a: 1,b: 0,c: -1,d: 0,e: 0,f: -1)
        let circle = GeometryConic.ellipse(center: origin, semiMajor: 2, semiMinor: 2, rotation: 0)
        let expected = signedPoints(x: sqrt(2.5), y: sqrt(1.5))
        assertMatches(try GeometryOperations.conicIntersections(hyperbola, circle).points, expected)
        let rectangular = GeometryConic.quadratic(a: 0,b: 1,c: 0,d: 0,e: 0,f: -1)
        let x = sqrt((1 + sqrt(5)) / 2)
        assertMatches(try GeometryOperations.conicIntersections(hyperbola, rectangular).points, [GeometryPoint(x: x,y: 1/x),GeometryPoint(x: -x,y: -1/x)])
    }
}
