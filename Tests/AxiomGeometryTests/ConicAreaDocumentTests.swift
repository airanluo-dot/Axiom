import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class ConicAreaDocumentTests: XCTestCase {
    private let origin = GeometryPoint(x: 0, y: 0)
    private var ellipse: GeometryConic { .ellipse(center: origin, semiMajor: 2, semiMinor: 1, rotation: 0) }

    func testOriginalIdentityRotationRetainsItsAreaInDirectDocumentAPI() throws {
        let document = GeometryDocument(nodes: [
            .init(id: "o", construction: .freePoint(origin)),
            .init(id: "e", construction: .conic(ellipse)),
            .init(id: "r", construction: .rotate(object: "e", center: "o", angle: 0))
        ])
        let values = try document.evaluate()
        XCTAssertEqual(try GeometryMeasurements.area(XCTUnwrap(values["e"])), 2 * Double.pi)
        guard case .conic(.quadratic) = try XCTUnwrap(values["r"]) else {
            return XCTFail("The identity image must exercise the actual general quadratic path")
        }
        XCTAssertEqual(try GeometryMeasurements.area(XCTUnwrap(values["r"])), 2 * Double.pi)
    }

    func testDirectTransformedDocumentReopensWithSameCoefficientsAndArea() throws {
        let document = GeometryDocument(nodes: [
            .init(id: "o", construction: .freePoint(origin)),
            .init(id: "e", construction: .conic(ellipse)),
            .init(id: "d", construction: .dilate(object: "e", center: "o", factor: -2)),
            .init(id: "t", construction: .translate(object: "d", dx: 3, dy: 4))
        ])
        let reopened = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(reopened, document)
        let before = try document.evaluate(), after = try reopened.evaluate()
        XCTAssertEqual(before, after)
        XCTAssertEqual(try GeometryMeasurements.area(XCTUnwrap(after["t"])), 8 * Double.pi)
    }

    func testDirectStoredDoubleCrossTermAndAnisotropyShareTheAreaKernel() throws {
        XCTAssertEqual(try GeometryMeasurements.area(.conic(.quadratic(a: 5, b: 6, c: 5, d: -16, e: -16, f: 0))), 4 * Double.pi)
        XCTAssertEqual(try GeometryMeasurements.area(.conic(.quadratic(a: 0x1p1000, b: 0, c: 0x1p-1000, d: 0, e: 0, f: -1))), Double.pi)
        XCTAssertEqual(try GeometryMeasurements.area(.conic(.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: -.leastNonzeroMagnitude))), 3 * Double.leastNonzeroMagnitude)
    }

    func testDirectEmptyPointAndUnboundedCurvesRemainRejected() {
        for conic in [
            GeometryConic.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: 1),
            .quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: 0),
            .quadratic(a: 1, b: 0, c: -1, d: 0, e: 0, f: -1),
            .quadratic(a: 0, b: 0, c: 1, d: -4, e: 0, f: 0)
        ] {
            XCTAssertThrowsError(try GeometryMeasurements.area(.conic(conic)))
        }
    }

    func testFinalDirectAreaOverflowRemainsAnExplicitRangeError() {
        XCTAssertThrowsError(try GeometryMeasurements.area(.conic(.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: -0x1p1023)))) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
