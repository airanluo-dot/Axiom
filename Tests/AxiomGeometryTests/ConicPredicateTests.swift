import Foundation
import XCTest
import AxiomMath
@testable import AxiomGeometry

final class ConicPredicateTests: XCTestCase {
    func testRoundedProportionalityCannotEstablishInfiniteIntersections() throws {
        let first = GeometryConic.quadratic(a: 3,b: 0,c: 2,d: 0,e: 0,f: -1)
        let second = GeometryConic.quadratic(a: 1,b: 0,c: 2.0/3,d: 0,e: 0,f: -1.0/3)
        let points = try GeometryOperations.conicIntersections(first,second).points
        XCTAssertEqual(points.count, 2)
        XCTAssertTrue(points.allSatisfy { abs($0.x) < 1e-14 && abs(abs($0.y)-sqrt(0.5)) < 1e-14 })
    }

    func testExactDiscriminantDistinguishesIndefiniteFromEmptyRankOneLocus() throws {
        let conic = GeometryConic.quadratic(a: 1.0.nextUp,b: 2,c: 1-Double.ulpOfOne,d: 0,e: 0,f: 1)
        // The quadratic determinant is -4*2^-104, although binary64
        // multiplication rounds (1+2^-52)*(1-2^-52) to one.
        XCTAssertThrowsError(try GeometryOperations.conicIntersections(conic,conic)) { error in
            guard case GeometryError.nonUniqueIntersection = error else { return XCTFail("Expected a nonempty infinite hyperbola, got \(error)") }
        }
    }

    func testSingletonIncidenceDoesNotUseResidualTolerance() throws {
        let point = GeometryConic.quadratic(a: 1,b: 0,c: 1,d: 0,e: 0,f: 0)
        let near = GeometryConic.quadratic(a: 1,b: 0,c: 1,d: 0,e: 0,f: -1e-30)
        XCTAssertTrue(try GeometryOperations.conicIntersections(point,near,tolerance: 0.1).points.isEmpty)
    }
}
