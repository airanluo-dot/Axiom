import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class GeometryMeasurementDisplayTests: XCTestCase {
    func testNativeDisplayTypedMeasureAndMeasurementAgreeAtEveryScale() throws {
        for scale in [0x1p1023, 1, 0x1p-1022, 4 * Double.leastNonzeroMagnitude] {
            let first = GeometryPoint(x: scale, y: 0), vertex = GeometryPoint(x: 0, y: 0)
            let second = GeometryPoint(x: scale, y: scale / 4), expected = atan(0.25)
            let display = try GeometryAngle(first: first, vertex: vertex, second: second)
            let typed = try MathGeometryObject(kind: .angle, points: [first, vertex, second].map {
                try MathPoint([.real($0.x), .real($0.y)])
            }, angleUnit: .radians)
            XCTAssertEqual(display.radians, expected, accuracy: 2 * expected.ulp)
            XCTAssertEqual(try typed.radians, display.radians, accuracy: 2 * expected.ulp)
            XCTAssertEqual(try GeometryMeasurements.angle(first, vertex: vertex, second), display.radians, accuracy: 2 * expected.ulp)
        }
    }

    func testFiniteAngleEndpointsDoNotRequireFiniteDisplacements() throws {
        let m = Double.greatestFiniteMagnitude
        let first = GeometryPoint(x: m, y: 0), vertex = GeometryPoint(x: -m, y: 0)
        let second = GeometryPoint(x: m, y: m), expected = atan(0.5)
        let display = try GeometryAngle(first: first, vertex: vertex, second: second)
        XCTAssertEqual(display.radians, expected, accuracy: 2 * expected.ulp)
        XCTAssertEqual(try GeometryMeasurements.angle(first, vertex: vertex, second), expected, accuracy: 2 * expected.ulp)
        XCTAssertEqual(try GeometryMeasurements.directedAngle(first, vertex: vertex, second), expected, accuracy: 2 * expected.ulp)
    }
}
