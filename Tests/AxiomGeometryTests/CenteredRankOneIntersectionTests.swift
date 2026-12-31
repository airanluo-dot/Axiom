import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class CenteredRankOneIntersectionTests: XCTestCase {
    private let engine = MathEngine()
    private let unit = "circle((0,0),1)"
    private let narrow = "conic(1,2,1,0,0,-2e-20)"

    private func intersections(_ a: String, _ b: String) throws -> [MathPoint] {
        let result = try GeometryOperations.elementaryIntersections(engine.evaluate(a), engine.evaluate(b))
        return try XCTUnwrap(result)
    }

    private func check(_ points: [MathPoint], _ expected: [(Double, Double)],
                       file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(points.count, expected.count, file: file, line: line)
        for (point, coordinate) in zip(points, expected) {
            XCTAssertEqual(try point.x.requireReal(), coordinate.0, file: file, line: line)
            XCTAssertEqual(try point.y.requireReal(), coordinate.1, file: file, line: line)
        }
    }

    func testIndependentLineOffsetsRetainFourClosePointsRegardlessOfScale() throws {
        let points = try intersections(unit, narrow)
        // Independent line substitution and Decimal square roots.
        let a = 0.7071067812572582, b = 0.7071067811158368
        try check(points, [(-a,b), (-b,a), (b,-a), (a,-b)])
        XCTAssertTrue(points.allSatisfy { !$0.x.isExact && !$0.y.isExact })
        XCTAssertEqual(try intersections(narrow, unit), points)
        for conic in ["conic(-1,-2,-1,0,0,2e-20)", "conic(1e300,2e300,1e300,0,0,-2e280)",
                      "conic(-1e-300,-2e-300,-1e-300,0,0,2e-320)"] {
            XCTAssertEqual(try intersections(unit, conic), points, conic)
        }
        for k in ["2e-16", "2e-18", "2e-8", "2-2e-20"] {
            XCTAssertEqual(try intersections(unit, "conic(1,2,1,0,0,-(\(k)))").count, 4)
        }
    }

    func testTranslatedObliqueDirectionsAndNegativeCrossCoefficient() throws {
        let circle = "circle((2,-3),5)"
        let rising = "conic(9,24,16,36,48,34)" // (3(x-2)+4(y+3))²=2
        let falling = "conic(9,-24,16,-108,144,322)" // (3(x-2)-4(y+3))²=2
        let points = try intersections(circle, rising)
        try check(points, [(-2.1633004992763505,-0.2310780161360108), (-1.8238892443068078,0.2214703238233796),
                           (5.823889244306808,-6.22147032382338), (6.1633004992763505,-5.768921983863989)])
        XCTAssertEqual(try intersections(rising, circle), points)
        try check(intersections(falling, circle),
                  [(-2.1633004992763505,-5.768921983863989), (-1.8238892443068078,-6.22147032382338),
                   (5.823889244306808,0.2214703238233796), (6.1633004992763505,-0.2310780161360108)])
        let shiftedUpper = "translate(arcCenter((0,0),(5,0),(-5,0),true),(2,-3))"
        XCTAssertEqual(try intersections(shiftedUpper, rising), Array(points.prefix(2)))
        let typed = try engine.evaluate(shiftedUpper)
        let restored = try JSONDecoder().decode(MathValue.self, from: JSONEncoder().encode(typed))
        let result = try GeometryOperations.elementaryIntersections(restored, engine.evaluate(rising))
        XCTAssertEqual(try XCTUnwrap(result), Array(points.prefix(2)))
    }

    func testRankOneTangentsRepeatedLineAndNoRealIntersections() throws {
        let h = sqrt(0.5)
        try check(intersections(unit, "conic(1,2,1,0,0,-2)"), [(-h,-h), (h,h)])
        try check(intersections(unit, "conic(1,2,1,0,0,0)"), [(-h,h), (h,-h)])
        for constant in ["2e-20", "-2-2e-20"] {
            XCTAssertTrue(try intersections(unit, "conic(1,2,1,0,0,\(constant))").isEmpty)
        }
        let points = try intersections(unit, "conic(1,2,1,0,0,-1)")
        try check(points, [(-1,0),(0,-1),(0,1),(1,0)])
        XCTAssertTrue(points.allSatisfy(\.isExact))
        let shared = try intersections("conic(1,0,1,0,0,-2)", "conic(1,2,1,0,0,-2)")
        let r = sqrt(2.0)
        try check(shared, [(-r,0),(0,-r),(0,r),(r,0)])
        XCTAssertEqual(shared.flatMap(\.coordinates).filter(\.isExact).count, 4)
    }

    func testClosedArcFiltersBeforeAnyCoordinateCollapse() throws {
        let north = "arcCenter((0,0),(1,0),(-1,0),true)"
        let south = "arcCenter((0,0),(1,0),(-1,0),false)"
        let quarter = "arcCenter((0,0),(1,0),(0,1),true)"
        let full = try intersections(unit, narrow)
        XCTAssertEqual(try intersections(north, narrow), Array(full.prefix(2)))
        XCTAssertEqual(try intersections(narrow, south), Array(full.suffix(2)))
        XCTAssertEqual(try intersections("arcRadians((0,0),1,0,3)", narrow), Array(full.prefix(2)))
        XCTAssertEqual(try intersections(narrow, "arcRadians((0,0),1,0,-3)"), Array(full.suffix(2)))
        XCTAssertEqual(try intersections("arcRadians((0,0),1,0,7)", narrow), full)
        XCTAssertTrue(try intersections(quarter, narrow).isEmpty)
        try check(intersections(quarter, "conic(1,2,1,0,0,-1)"), [(0,1),(1,0)])
        let collapsed = "conic(1,2,1,0,0,-2e-40)"
        XCTAssertThrowsError(try intersections(unit, collapsed)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Distinct intersections"))
        }
        // The two nearby points straddle (-1,1). They have the same display
        // coordinate, yet exactly one lies on this arc and neither equals its start.
        let left = "arcCenter((0,0),(-1,1),(-1,-1),true)"
        let reverse = "arcCenter((0,0),(-1,-1),(-1,1),false)"
        let singleton = "arcCenter((0,0),(-1,1),(-1,1),true)"
        try check(intersections(left, collapsed), [(-1,1)])
        XCTAssertEqual(try intersections(reverse, collapsed), try intersections(collapsed, left))
        XCTAssertTrue(try intersections(singleton, collapsed).isEmpty)
        try check(intersections(singleton, "conic(1,2,1,0,0,0)"), [(-1,1)])
    }

    func testOnlyRankOneQuadraticsWithTheRequiredCenterUseThisPath() throws {
        // A nonzero gradient at the center shifts the lines to x=0,1.
        let shifted = try intersections(unit, "conic(1,0,0,-1,0,0)")
        try check(shifted, [(0,-1),(0,1),(1,0)])
        let general = try engine.evaluate("conic(5,-6,5,0,0,-8+6e-20)")
        XCTAssertNil(try GeometryOperations.elementaryIntersections(engine.evaluate(unit), general))
        XCTAssertThrowsError(try intersections(unit, "conic(-2,0,-2,0,0,2)")) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected coincident circles") }
        }
    }

    func testDirectConicToleranceCannotMergeExactSecants() throws {
        let circle = GeometryConic.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: -1)
        let lines = GeometryConic.quadratic(a: 1, b: 2, c: 1, d: 0, e: 0, f: -2e-20)
        let result = try GeometryOperations.conicIntersections(circle, lines, tolerance: 0.1)
        XCTAssertEqual(result.points.count, 4)
        XCTAssertEqual(result.points, try GeometryOperations.conicIntersections(lines, circle, tolerance: 1e-14).points)
        XCTAssertLessThan(result.maximumNormalizedResidual, 1e-14)
        let arc = try GeometryArc(center: .init(x: 0, y: 0), radius: 1, startAngle: 0, sweepAngle: 3)
        let subset = try GeometryOperations.intersections(.conic(lines), .arc(arc))
        XCTAssertEqual(subset, Array(result.points.prefix(2)))
    }
}
