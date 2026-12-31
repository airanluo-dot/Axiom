import Foundation
import XCTest
@testable import AxiomGeometry

final class GeometryConstraintResidualRangeTests: XCTestCase {
    private let zero = GeometryPoint(x: 0, y: 0)
    private var scales: [Double] { [0x1p600, 1, 0x1p-500, 0x1p-1000] }
    private func point(_ id: String, _ value: GeometryPoint) -> GeometryNode {
        GeometryNode(id: id, construction: .freePoint(value))
    }
    private func residuals(_ document: GeometryDocument) throws -> [Double] {
        let data = try JSONEncoder().encode(document)
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: data)
        XCTAssertEqual(reopened, document)
        return try reopened.constraintResiduals()
    }
    private func points(_ scale: Double) -> [GeometryNode] {
        [point("o", zero), point("a", .init(x: scale, y: scale * 0x1p-30)),
         point("b", .init(x: scale, y: 0))]
    }

    func testDistanceResidualProjectsAfterSubtractingTheTarget() throws {
        for scale in scales {
            let document = GeometryDocument(nodes: points(scale),
                constraints: [.distance(first: "o", second: "a", value: scale)])
            let value = try XCTUnwrap(residuals(document).first)
            // sqrt(1+2^-60)-1 = 2^-61 plus a correction below half an ulp.
            let expected = scale * 0x1p-61
            XCTAssertGreaterThan(value, 0, "scale=\(scale)")
            XCTAssertEqual(value, expected, accuracy: 2 * expected.ulp, "scale=\(scale)")
        }
    }

    func testCircleResidualProjectsAfterSubtractingTheRadius() throws {
        for scale in scales {
            let document = GeometryDocument(nodes: points(scale) + [
                GeometryNode(id: "c", construction: .circleRadius(center: "o", radius: scale))
            ], constraints: [.pointOnCircle(point: "a", circle: "c")])
            let value = try XCTUnwrap(residuals(document).first), expected = scale * 0x1p-61
            XCTAssertGreaterThan(value, 0, "scale=\(scale)")
            XCTAssertEqual(value, expected, accuracy: 2 * expected.ulp, "scale=\(scale)")
        }
    }

    func testEqualLengthResidualRetainsTheDifferenceAndItsSign() throws {
        for scale in scales {
            let document = GeometryDocument(nodes: points(scale), constraints: [
                .equalLength(firstStart: "o", firstEnd: "a", secondStart: "o", secondEnd: "b"),
                .equalLength(firstStart: "o", firstEnd: "b", secondStart: "o", secondEnd: "a")
            ])
            let values = try residuals(document), expected = scale * 0x1p-61
            XCTAssertEqual(values.count, 2)
            XCTAssertGreaterThan(values[0], 0)
            XCTAssertLessThan(values[1], 0)
            XCTAssertEqual(values[0], expected, accuracy: 2 * expected.ulp, "scale=\(scale)")
            XCTAssertEqual(values[1], -expected, accuracy: 2 * expected.ulp, "scale=\(scale)")
        }
    }

    func testEqualLengthsCanCancelBeforeTheirIndividualNormsOverflow() throws {
        let m = Double.greatestFiniteMagnitude
        let document = GeometryDocument(nodes: [
            point("a", .init(x: -m, y: 0)), point("b", .init(x: m, y: 0)),
            point("c", .init(x: 0, y: -m)), point("d", .init(x: 0, y: m))
        ], constraints: [.equalLength(firstStart: "a", firstEnd: "b", secondStart: "c", secondEnd: "d")])
        XCTAssertEqual(try residuals(document), [0])
    }

    func testNonzeroUnrepresentableResidualCannotBecomeZero() {
        let document = GeometryDocument(nodes: [
            point("o", zero), point("p", .init(x: Double.leastNormalMagnitude, y: Double.leastNonzeroMagnitude))
        ], constraints: [.distance(first: "o", second: "p", value: Double.leastNormalMagnitude)])
        XCTAssertThrowsError(try residuals(document))
    }

    func testSatisfiedPythagoreanConstraintsRemainStationary() throws {
        for scale: Double in [0x1p900, 1, 0x1p-1000] {
            let document = GeometryDocument(nodes: [
                point("o", zero), point("p", .init(x: 3 * scale, y: 4 * scale))
            ], constraints: [.distance(first: "o", second: "p", value: 5 * scale)])
            let solution = try document.solvingConstraints(maxIterations: 1, tolerance: max(Double.leastNonzeroMagnitude, scale * 0x1p-80))
            XCTAssertEqual(solution.document, document)
            XCTAssertEqual(solution.residuals, [0])
            XCTAssertEqual(solution.iterations, 0)
            XCTAssertTrue(solution.converged)
        }
    }

    func testAResolvableNonzeroResidualCannotClaimImmediateConvergence() throws {
        let document = GeometryDocument(nodes: points(1),
            constraints: [.distance(first: "o", second: "a", value: 1)])
        let solution = try document.solvingConstraints(maxIterations: 1, tolerance: 0x1p-80)
        XCTAssertGreaterThan(solution.iterations, 0)
        XCTAssertFalse(solution.converged)
        XCTAssertTrue(solution.residuals.contains { $0 != 0 })
    }

    func testSubnormalEqualLengthsUseRepresentableLocalProbes() throws {
        let scale: Double = 0x1p-1000
        let document = GeometryDocument(nodes: points(scale), constraints: [
            .equalLength(firstStart: "o", firstEnd: "a", secondStart: "o", secondEnd: "b")
        ])
        XCTAssertGreaterThan(try XCTUnwrap(document.constraintResiduals().first), 0)
        var distantProbe = document
        distantProbe.nodes[0].construction = .freePoint(.init(x: 1e-6, y: 0))
        XCTAssertThrowsError(try distantProbe.constraintResiduals())
        let solution = try document.solvingConstraints(maxIterations: 1, tolerance: Double.leastNonzeroMagnitude)
        XCTAssertFalse(solution.converged)
        XCTAssertEqual(solution.iterations, 1)
        XCTAssertTrue(solution.residuals.allSatisfy { $0.isFinite && $0 != 0 })
    }
}
