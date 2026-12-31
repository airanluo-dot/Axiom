import Foundation
import XCTest
@testable import AxiomGeometry

final class CenteredDilationDocumentRangeTests: XCTestCase {
    private func document(_ coordinate: Double, factor: Double, radius: Double = 1,
                          pivot: Double? = nil) -> GeometryDocument {
        GeometryDocument(nodes: [
            .init(id: "p", construction: .freePoint(.init(x: coordinate, y: 0))),
            .init(id: "o", construction: .freePoint(.init(x: pivot ?? coordinate, y: 0))),
            .init(id: "c", construction: .circleRadius(center: "p", radius: radius)),
            .init(id: "d", construction: .dilate(object: "c", center: "o", factor: factor))
        ])
    }
    private func image(_ document: GeometryDocument) throws -> GeometryCircle {
        let encoded = try JSONEncoder().encode(document)
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: encoded)
        XCTAssertEqual(reopened, document)
        guard case .circle(let circle)? = try reopened.evaluate()["d"] else {
            XCTFail("A saved circle dilation must remain a circle")
            throw GeometryError.wrongType("d")
        }
        return circle
    }

    func testLargeStoredCenterSurvivesEncodingAndDilation() throws {
        let result = try image(document(0x1p1023, factor: 3))
        XCTAssertEqual(result.center.x.bitPattern, Double(0x1p1023).bitPattern)
        XCTAssertEqual(result.center.y, 0)
        XCTAssertEqual(result.radius, 3)
    }

    func testSubnormalStoredCenterSurvivesEncodingAndDilation() throws {
        let result = try image(document(.leastNonzeroMagnitude, factor: 0.5))
        XCTAssertEqual(result.center.x.bitPattern, Double.leastNonzeroMagnitude.bitPattern)
        XCTAssertEqual(result.radius, 0.5)
    }

    func testFiniteAffineTranslationCancelsBeforeProjectingTheCenter() throws {
        let source = try GeometryCircle(center: .init(x: 0x1p1023, y: 0), radius: 1)
        let transform = SimilarityTransform(m11: 2, m12: 0, m21: 0, m22: 2, tx: -0x1p1023, ty: 0)
        guard case .circle(let result) = try GeometryOperations.transform(.circle(source), by: transform) else {
            return XCTFail("Expected the actual circle image")
        }
        XCTAssertEqual(result.center.x.bitPattern, Double(0x1p1023).bitPattern)
        XCTAssertEqual(result.radius, 2)
    }

    func testFinalUnrepresentableCentersAreRejected() {
        XCTAssertThrowsError(try image(document(0x1p1023, factor: 3, pivot: 0)))
        XCTAssertThrowsError(try image(document(.leastNonzeroMagnitude, factor: 0.5, pivot: 0)))
    }

    func testFinalUnrepresentableNonzeroRadiiAreRejected() {
        XCTAssertThrowsError(try image(document(0, factor: 3, radius: 0x1p1023)))
        XCTAssertThrowsError(try image(document(0, factor: 0.5, radius: .leastNonzeroMagnitude)))
    }

    func testNegativeDilationAndDirectDocumentZeroScaleContractRemain() throws {
        let result = try image(document(0x1p1023, factor: -3))
        XCTAssertEqual(result.center.x, 0x1p1023)
        XCTAssertEqual(result.radius, 3)
        XCTAssertThrowsError(try image(document(1, factor: 0)))
    }
}
