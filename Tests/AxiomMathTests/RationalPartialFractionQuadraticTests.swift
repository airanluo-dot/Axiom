import Foundation
import XCTest
@testable import AxiomMath

/// Additional sign/translation controls; the original nine methods and
/// twenty protocol fixtures stay frozen with their original failure record.
final class RationalPartialFractionQuadraticTests: XCTestCase {
    private func check(_ source: String, points: [Double], intervals: [ClosedRange<Double>],
                       integrand: (Double) -> Double, primitive reference: (Double) -> Double) throws {
        let engine = MathEngine()
        let primitive = try engine.integrateSymbolically(source)
        let derivative = try engine.derivative(primitive)
        for x in points {
            XCTAssertEqual(try engine.evaluateReal(derivative, variables: ["x": x]),
                           integrand(x), accuracy: 2e-11, "\(source) at \(x)")
        }
        for interval in intervals {
            let actual = try engine.evaluateReal(primitive, variables: ["x": interval.upperBound])
                - engine.evaluateReal(primitive, variables: ["x": interval.lowerBound])
            XCTAssertEqual(actual, reference(interval.upperBound) - reference(interval.lowerBound),
                           accuracy: 2e-11, "\(source) on \(interval)")
        }
    }

    func testRepeatedRealQuadraticsOnAllThreeComponents() throws {
        let root = Double(2).squareRoot()
        try check("1/(x^2-2)^2", points: [-3, -2, -1, 0, 1, 2, 3],
                  intervals: [-3 ... -2, -1 ... 1, 2 ... 3],
                  integrand: { 1 / Foundation.pow($0 * $0 - 2, 2) },
                  primitive: { -$0 / (4 * ($0 * $0 - 2))
                      - Foundation.log(abs(($0 - root) / ($0 + root))) / (8 * root) })
        try check("1/(x^2-2)^3", points: [-3, -2, -1, 0, 1, 2, 3],
                  intervals: [-3 ... -2, -1 ... 1, 2 ... 3],
                  integrand: { 1 / Foundation.pow($0 * $0 - 2, 3) },
                  primitive: { -$0 / (8 * Foundation.pow($0 * $0 - 2, 2))
                      + 3 * $0 / (32 * ($0 * $0 - 2))
                      + 3 * Foundation.log(abs(($0 - root) / ($0 + root))) / (64 * root) })
    }

    func testShiftedNonmonicRepeatedQuadraticWithLinearNumerator() throws {
        let root = Double(5).squareRoot()
        try check("(5*x-7)/(2*x^2+2*x+3)^2", points: [-3, -2, 0, 1, 2, 3],
                  intervals: [-2 ... 0, 0 ... 3],
                  integrand: { (5 * $0 - 7) / Foundation.pow(2 * $0 * $0 + 2 * $0 + 3, 2) },
                  primitive: {
                      let q = 2 * $0 * $0 + 2 * $0 + 3
                      let j = (2 * $0 + 1) / (10 * q)
                          + Foundation.atan((2 * $0 + 1) / root) / (5 * root)
                      return -5 / (4 * q) - 19 * j / 2
                  })
    }
}
