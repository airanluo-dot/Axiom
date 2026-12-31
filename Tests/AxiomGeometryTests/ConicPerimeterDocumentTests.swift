import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class ConicPerimeterDocumentTests: XCTestCase {
    private let origin = GeometryPoint(x: 0, y: 0)
    private let reference = 9.688448220547675
    private var ellipse: GeometryConic { .ellipse(center: origin, semiMajor: 2, semiMinor: 1, rotation: 0) }

    func testDirectNativeEllipseAndQuadraticUseTheSameMeasurement() throws {
        XCTAssertEqual(try GeometryMeasurements.length(.conic(ellipse)), reference)
        XCTAssertEqual(try GeometryMeasurements.length(.conic(.ellipse(
            center: .init(x: 3, y: -4), semiMajor: 1, semiMinor: 2, rotation: 0.8))), reference)
        XCTAssertEqual(try GeometryMeasurements.length(.conic(
            .quadratic(a: 0.25, b: 0, c: 1, d: 0, e: 0, f: -1))), reference)
    }

    func testOriginalIdentityRotationRetainsPerimeterAfterDocumentReopen() throws {
        let document = GeometryDocument(nodes: [
            .init(id: "o", construction: .freePoint(origin)),
            .init(id: "e", construction: .conic(ellipse)),
            .init(id: "r", construction: .rotate(object: "e", center: "o", angle: 0)),
            .init(id: "d", construction: .dilate(object: "e", center: "o", factor: -2))
        ])
        let restored = try JSONDecoder().decode(GeometryDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(restored, document)
        let values = try restored.evaluate()
        XCTAssertEqual(values, try document.evaluate())
        guard case .conic(.quadratic) = try XCTUnwrap(values["r"]) else {
            return XCTFail("The zero rotation must exercise the general quadratic path")
        }
        XCTAssertEqual(try GeometryMeasurements.length(XCTUnwrap(values["e"])), reference)
        XCTAssertEqual(try GeometryMeasurements.length(XCTUnwrap(values["r"])), reference)
        XCTAssertEqual(try GeometryMeasurements.length(XCTUnwrap(values["d"])), 2 * reference)
    }

    func testStoredThinAndSubnormalNativeAxesAreNotCollapsed() throws {
        XCTAssertEqual(try GeometryMeasurements.length(.conic(.ellipse(
            center: origin, semiMajor: 1, semiMinor: .leastNonzeroMagnitude, rotation: 0))), 4)
        XCTAssertEqual(try GeometryMeasurements.length(.conic(.ellipse(
            center: origin, semiMajor: .leastNonzeroMagnitude, semiMinor: .leastNonzeroMagnitude, rotation: 0))),
                       6 * Double.leastNonzeroMagnitude)
    }

    func testNativePointEmptyAndUnboundedConicsStayRejected() {
        for conic in [
            GeometryConic.quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: 1),
            .quadratic(a: 1, b: 0, c: 1, d: 0, e: 0, f: 0),
            .quadratic(a: 1, b: 0, c: -1, d: 0, e: 0, f: -1),
            .parabola(vertex: origin, focalParameter: 1, rotation: 0)
        ] {
            XCTAssertThrowsError(try GeometryMeasurements.length(.conic(conic)))
        }
    }

    func testNativeFinalOverflowIsAnExplicitRangeError() {
        XCTAssertThrowsError(try GeometryMeasurements.length(.conic(.ellipse(
            center: origin, semiMajor: 0x1p1022, semiMinor: 1, rotation: 0)))) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }
}
