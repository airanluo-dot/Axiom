import XCTest
import AxiomPlot
@testable import AxiomAutomation

final class PlotClippingTests: XCTestCase {
    private let unit = PlotBounds2D(xMin: -1, xMax: 1, yMin: -1, yMax: 1)

    func testHugeSegmentsKeepTheirAnalyticalLineAtEveryBoundary() throws {
        let diagonal = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1e308, y: -1e308), to: .init(x: 1e308, y: 1e308), bounds: unit))
        XCTAssertEqual(diagonal.start, Point2D(x: -1, y: -1))
        XCTAssertEqual(diagonal.end, Point2D(x: 1, y: 1))
        // Both attribute fractions necessarily round to 0.5. Their equality
        // must not collapse or distort the independently constructed geometry.
        XCTAssertEqual(diagonal.startFraction, 0.5)
        XCTAssertEqual(diagonal.endFraction, 0.5)
        let shallow = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1e308, y: -5e307), to: .init(x: 1e308, y: 5e307), bounds: unit))
        XCTAssertEqual(shallow.start, Point2D(x: -1, y: -0.5))
        XCTAssertEqual(shallow.end, Point2D(x: 1, y: 0.5))
        let reversed = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: 1e308, y: -1e308), to: .init(x: -1e308, y: 1e308), bounds: unit))
        XCTAssertEqual(reversed.start, Point2D(x: 1, y: -1))
        XCTAssertEqual(reversed.end, Point2D(x: -1, y: 1))
    }

    func testAsymmetricCancellationMatchesIndependentExactReference() throws {
        // For A = the exact binary64 value of 1e308, the line through
        // (-A,-A) and (1,2) is y = (x*(A+2)+A)/(A+1). Thus the intersections
        // are (-1,-2/(A+1)) and (1/(A+2),1). Expected bit patterns were
        // independently rounded using Python Fraction.from_float(A), whose
        // fraction-to-float conversion is correctly rounded.
        let value = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1e308, y: -1e308), to: .init(x: 1, y: 2), bounds: unit))
        XCTAssertEqual(value.start.x, -1)
        XCTAssertEqual(value.start.y.bitPattern, 0x800e_61ac_f033_d1a4)
        XCTAssertEqual(value.end.x.bitPattern, 0x0007_30d6_7819_e8d2)
        XCTAssertEqual(value.end.y, 1)
        XCTAssertNotEqual(value.start, value.end)
        XCTAssertTrue((0...1).contains(value.startFraction))
        XCTAssertTrue((value.startFraction...1).contains(value.endFraction))
    }

    func testSubnormalAndLargeViewportsRetainExactBoundaryCoordinates() throws {
        for scale in [Double.leastNonzeroMagnitude, 1e-308, 1e307] {
            let bounds = PlotBounds2D(xMin: -scale, xMax: scale, yMin: -scale, yMax: scale)
            let value = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1e308, y: -1e308), to: .init(x: 1e308, y: 1e308), bounds: bounds))
            XCTAssertEqual(value.start, Point2D(x: -scale, y: -scale))
            XCTAssertEqual(value.end, Point2D(x: scale, y: scale))
        }
        let low = 1e308, high = low.nextUp
        let bounds = PlotBounds2D(xMin: low, xMax: high, yMin: low, yMax: high)
        let value = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1e308, y: -1e308), to: .init(x: .greatestFiniteMagnitude, y: .greatestFiniteMagnitude), bounds: bounds))
        XCTAssertEqual(value.start, Point2D(x: low, y: low))
        XCTAssertEqual(value.end, Point2D(x: high, y: high))
    }

    func testIntersectionRoundingUsesNearestEvenIncludingSubnormals() throws {
        let one = 1.0
        let bounds = PlotBounds2D(xMin: 0, xMax: 0.5, yMin: 0, yMax: 2)
        let lowerTie = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1, y: one), to: .init(x: 1, y: one.nextUp), bounds: bounds))
        XCTAssertEqual(lowerTie.start.y.bitPattern, one.bitPattern)
        XCTAssertEqual(lowerTie.end.y.bitPattern, one.nextUp.bitPattern)
        let upperTie = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1, y: one.nextUp), to: .init(x: 1, y: one.nextUp.nextUp), bounds: bounds))
        XCTAssertEqual(upperTie.start.y.bitPattern, one.nextUp.nextUp.bitPattern)
        let smallest = Double.leastNonzeroMagnitude
        let tinyBounds = PlotBounds2D(xMin: 0, xMax: 0.5, yMin: -smallest, yMax: smallest)
        let subnormal = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -1, y: 0), to: .init(x: 1, y: smallest), bounds: tinyBounds))
        XCTAssertEqual(subnormal.start.y.bitPattern, 0)
        XCTAssertEqual(subnormal.end.y.bitPattern, smallest.bitPattern)
    }

    func testVerticalHorizontalDegenerateAndSameSideSegments() throws {
        let horizontal = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: -2, y: 0.5), to: .init(x: 2, y: 0.5), bounds: unit))
        XCTAssertEqual(horizontal.start, Point2D(x: -1, y: 0.5))
        XCTAssertEqual(horizontal.end, Point2D(x: 1, y: 0.5))
        XCTAssertEqual(horizontal.startFraction, 0.25)
        XCTAssertEqual(horizontal.endFraction, 0.75)
        let vertical = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: 0.5, y: 2), to: .init(x: 0.5, y: -2), bounds: unit))
        XCTAssertEqual(vertical.start, Point2D(x: 0.5, y: 1))
        XCTAssertEqual(vertical.end, Point2D(x: 0.5, y: -1))
        let point = Point2D(x: 0.25, y: -0.75)
        let degenerate = try XCTUnwrap(PlotRendering.clipSegment(from: point, to: point, bounds: unit))
        XCTAssertEqual(degenerate.start, point)
        XCTAssertEqual(degenerate.end, point)
        XCTAssertEqual(degenerate.startFraction, 0)
        XCTAssertEqual(degenerate.endFraction, 0)
        let outside: [(Point2D, Point2D)] = [
            (.init(x: -2, y: -100), .init(x: -2, y: 100)),
            (.init(x: 2, y: -100), .init(x: 3, y: 100)),
            (.init(x: -100, y: -2), .init(x: 100, y: -3)),
            (.init(x: -100, y: 2), .init(x: 100, y: 3))
        ]
        for (first, last) in outside { XCTAssertNil(try PlotRendering.clipSegment(from: first, to: last, bounds: unit)) }
        XCTAssertThrowsError(try PlotRendering.clipSegment(from: .init(x: .infinity, y: 0), to: point, bounds: unit))
    }

    func testUnresolvableVisibleSliverFailsWithoutInventingATangent() throws {
        let bounds = PlotBounds2D(xMin: 0, xMax: 1, yMin: 0, yMax: 1)
        let tangent = try XCTUnwrap(PlotRendering.clipSegment(from: .init(x: 2, y: 0), to: .init(x: 0, y: 2), bounds: bounds))
        XCTAssertEqual(tangent.start, Point2D(x: 1, y: 1))
        XCTAssertEqual(tangent.end, tangent.start)
        // y=2-(1+2/A)*x cuts a positive-length sliver at the upper-right
        // corner. Its two exact endpoints both round to (1,1), so reporting a
        // tangent point would falsely change the geometry.
        XCTAssertThrowsError(try PlotRendering.clipSegment(from: .init(x: 1e308, y: -1e308), to: .init(x: 0, y: 2), bounds: bounds)) { error in
            guard let failure = error as? AutomationError, case .invalidArgument(let message) = failure else {
                return XCTFail("Expected a coordinate-resolution error, received \(error)")
            }
            XCTAssertTrue(message.contains("resolution"))
        }
    }

    func testCurveClippingPreservesPathBreaksIsolatedPointsAndMetadata() throws {
        let curve = Curve2D(segments: [
            [.init(x: -2, y: 0), .init(x: 0, y: 0), .init(x: 2, y: 0), .init(x: 2, y: 2), .init(x: 0, y: 2), .init(x: 0, y: 0)],
            [.init(x: -0.5, y: -0.5), .init(x: 0.5, y: 0.5)],
            [.init(x: 0.5, y: 0)], [.init(x: 2, y: 2)]
        ], evaluationCount: 31, warnings: ["Original sampler warning"])
        let result = try PlotRendering.clipped(curve, bounds: unit)
        XCTAssertEqual(result.segments, [
            [.init(x: -1, y: 0), .init(x: 0, y: 0), .init(x: 1, y: 0)],
            [.init(x: 0, y: 1), .init(x: 0, y: 0)],
            [.init(x: -0.5, y: -0.5), .init(x: 0.5, y: 0.5)],
            [.init(x: 0.5, y: 0)]
        ])
        XCTAssertEqual(result.evaluationCount, 31)
        XCTAssertEqual(result.warnings, ["Original sampler warning"])
        XCTAssertThrowsError(try PlotRendering.clipped(Curve2D(segments: [[.init(x: .nan, y: 0)]]), bounds: unit))
    }
}
