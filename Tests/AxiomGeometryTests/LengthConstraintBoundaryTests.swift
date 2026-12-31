import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class LengthConstraintBoundaryTests: XCTestCase {
    private func point(_ id: String, _ x: Double, _ y: Double) -> GeometryNode {
        .init(id: id, construction: .freePoint(.init(x: x, y: y)))
    }

    func testTrueDistanceJustAboveTheToleranceMustMoveEvenIfProjectionEqualsIt() throws {
        for s: Double in [0x1p520, 1, 0x1p-520] {
            let distance = GeometryConstraint.distance(first: "o", second: "a", value: 0)
            var geometry = GeometryDocument(nodes: [point("o", 0, 0), point("a", s, 0)], constraints: [distance])
            XCTAssertEqual(try geometry.solvingConstraints(tolerance: s).iterations, 0)
            geometry.nodes[1] = point("a", s, s * 0x1p-30)
            XCTAssertEqual(try geometry.constraintResiduals(), [s])
            let result = try geometry.solvingConstraints(maxIterations: 1, tolerance: s)
            XCTAssertEqual(result.iterations, 1)
            XCTAssertTrue(result.converged)
            XCTAssertLessThan(try XCTUnwrap(result.residuals.first), s)
        }
    }

    func testCircleThroughPointAndExplicitRoundedRadiusAreDifferentConstraints() throws {
        for s: Double in [0x1p600, 1, 0x1p-1000] {
            let geometry = GeometryDocument(nodes: [
                point("o", 0, 0), point("a", s, s * 0x1p-30), point("b", 0, -s),
                .init(id: "through", construction: .circle(center: "o", through: "a")),
                .init(id: "given", construction: .circleRadius(center: "o", radius: s))
            ], constraints: [
                .pointOnCircle(point: "a", circle: "through"),
                .pointOnCircle(point: "a", circle: "given"),
                .pointOnCircle(point: "b", circle: "through")
            ])
            let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(geometry))
            let small = s * 0x1p-61
            XCTAssertEqual(try reopened.constraintResiduals(), [0, small, -small])
        }
    }

    func testLengthDifferenceCanBeSubnormalWhenTheLongerSegmentDoesNotFit() throws {
        let m = Double.greatestFiniteMagnitude, tiny = Double.leastNonzeroMagnitude
        let result = try PlanarLength.difference((-m, 0), (tiny, 0), (0, 0), (m, 0), tolerance: tiny)
        XCTAssertEqual(result.value, tiny)
        XCTAssertTrue(result.withinTolerance)
        let reverse = try PlanarLength.difference((0, 0), (m, 0), (-m, 0), (tiny, 0), tolerance: 0)
        XCTAssertEqual(reverse.value, -tiny)
        XCTAssertFalse(reverse.withinTolerance)
    }

    func testUnrelatedLargePointDoesNotSetTheProbeSizeForTinySharedSegments() throws {
        let s: Double = 0x1p-1000
        let document = GeometryDocument(nodes: [
            point("o", 0, 0), point("a", s, s * 0x1p-30), point("b", s, 0), point("other", 0x1p900, 1)
        ], constraints: [.equalLength(firstStart: "o", firstEnd: "a", secondStart: "o", secondEnd: "b")])
        let result = try document.solvingConstraints(maxIterations: 1, tolerance: Double.leastNonzeroMagnitude)
        XCTAssertEqual(result.iterations, 1)
        XCTAssertEqual(result.residuals, try result.document.constraintResiduals())
        XCTAssertEqual(result.document.nodes.last, document.nodes.last)
    }

    func testInvalidExternalCircleCannotBecomeAValidLengthBySquaring() throws {
        let geometry = GeometryDocument(nodes: [
            point("a", 1, 0), point("o", 0, 0),
            .init(id: "c", construction: .circleRadius(center: "o", radius: 1))
        ], constraints: [.pointOnCircle(point: "a", circle: "c")])
        for radius in [-1.0, Double.infinity, Double.nan] {
            var scene = try geometry.evaluate()
            guard case .circle(var circle)? = scene["c"] else { return XCTFail("Missing source circle") }
            circle.radius = radius
            scene["c"] = .circle(circle)
            XCTAssertThrowsError(try geometry.constraintResiduals { _ in scene })
        }
    }

    func testLineDistanceSlightlyAboveAToleranceCannotClaimConvergence() throws {
        let tiny: Double = 0x1p-30
        let geometry = GeometryDocument(nodes: [
            point("a", 0, 0), point("b", tiny, -1), point("p", 1, tiny),
            .init(id: "line", construction: .line(through: "a", and: "b"))
        ], constraints: [.pointOnLine(point: "p", line: "line")])
        // The stored normal is (1, 2^-30). The exact residual is
        // 1 + 2^-60 and its nearest binary64 value is precisely 1.
        XCTAssertEqual(try geometry.constraintResiduals(), [1])
        XCTAssertEqual(try geometry.solvingConstraints(maxIterations: 1, tolerance: 1).iterations, 1)
    }
}
