import Foundation
import XCTest
@testable import AxiomMath

final class CenteredDilationRangeTests: XCTestCase {
    private func circle(_ coordinate: Double, factor: Double, radius: Double = 1) throws -> MathGeometryObject {
        let point = try MathPoint([.real(coordinate), .real(0)])
        let value = try MathEngine().evaluate("dilate(circle(p,r),p,k)", bindings: [
            "p": .point(point), "r": .real(radius), "k": .real(factor)
        ])
        XCTAssertFalse(value.isExact)
        return try XCTUnwrap(value.geometryValue)
    }

    func testLargeCenterSurvivesAnUnrepresentableIntermediateTranslation() throws {
        let image = try circle(0x1p1023, factor: 3)
        XCTAssertEqual(image.kind, .circle)
        XCTAssertEqual(try image.points[0].x.requireReal().bitPattern, Double(0x1p1023).bitPattern)
        XCTAssertEqual(try image.points[0].y.requireReal(), 0)
        XCTAssertEqual(try image.parameters[0].requireReal(), 3)
    }

    func testSubnormalCenterSurvivesAnUnrepresentableIntermediateTranslation() throws {
        let image = try circle(.leastNonzeroMagnitude, factor: 0.5)
        XCTAssertEqual(try image.points[0].x.requireReal().bitPattern, Double.leastNonzeroMagnitude.bitPattern)
        XCTAssertEqual(try image.parameters[0].requireReal(), 0.5)
    }

    func testFiniteTranslationStillCancelsBeforeCoordinateProjection() throws {
        let image = try circle(0x1p1023, factor: 2)
        XCTAssertEqual(try image.points[0].x.requireReal(), 0x1p1023)
        XCTAssertEqual(try image.parameters[0].requireReal(), 2)
    }

    func testExactCircleInputsRetainTheirExactType() throws {
        let engine = MathEngine()
        for source in ["2^1023", "2^(-1074)"] {
            let image = try engine.evaluate("dilate(circle((\(source),0),1),(\(source),0),3)")
            XCTAssertTrue(image.isExact)
            let object = try XCTUnwrap(image.geometryValue)
            XCTAssertEqual(object.points[0], try XCTUnwrap(engine.evaluate("(\(source),0)").pointValue))
            XCTAssertEqual(object.parameters[0], .integer(3))
        }
    }

    func testExistingPointDilationRetainsTheSameCenters() throws {
        for coordinate in [Double(0x1p1023), .leastNonzeroMagnitude] {
            let point = try MathPoint([.real(coordinate), .real(0)])
            let image = try MathEngine().evaluate("dilate(p,p,k)", bindings: [
                "p": .point(point), "k": .real(coordinate == .leastNonzeroMagnitude ? 0.5 : 3)
            ])
            XCTAssertFalse(image.isExact)
            XCTAssertEqual(try XCTUnwrap(image.pointValue).x.requireReal().bitPattern, coordinate.bitPattern)
        }
    }

    func testFinalNonzeroCenterOutsideBinary64RemainsAnError() throws {
        for (coordinate, factor) in [(Double(0x1p1023), 3.0), (.leastNonzeroMagnitude, 0.5)] {
            let point = try MathPoint([.real(coordinate), .real(0)])
            XCTAssertThrowsError(try MathEngine().evaluate("dilate(circle(p,1),(0,0),k)", bindings: [
                "p": .point(point), "k": .real(factor)
            ])) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
                XCTAssertTrue(error.localizedDescription.lowercased().contains("binary64"))
            }
        }
    }

    func testFinalNonzeroRadiusOutsideBinary64RemainsAnError() throws {
        for (radius, factor) in [(Double(0x1p1023), 3.0), (.leastNonzeroMagnitude, 0.5)] {
            XCTAssertThrowsError(try circle(0, factor: factor, radius: radius)) { error in
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
                XCTAssertTrue(error.localizedDescription.lowercased().contains("binary64"))
            }
        }
    }

    func testNegativeScaleAndExistingZeroScaleContractArePreserved() throws {
        let image = try circle(0x1p1023, factor: -3)
        XCTAssertEqual(try image.points[0].x.requireReal(), 0x1p1023)
        XCTAssertEqual(try image.parameters[0].requireReal(), 3)
        let result = try MathEngine().evaluate("dilate(circle((1,2),3),(4,5),0)")
        XCTAssertEqual(result, try MathEngine().evaluate("(4,5)"))
    }
}
