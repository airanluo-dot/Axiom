import AxiomAutomation
import AxiomDocument
import AxiomPlot
import XCTest
@testable import AxiomApp

final class PointInspectionTests: XCTestCase {
    func testInspectorGetsCoordinatesAndAllowedAxesFromTheActualInteractionService() throws {
        let point = MathBlock(kind: .plot2D, source: "(a,a^2)")
        let document = WorkspaceDocument(blocks: [point], variables: ["a": -3])
        guard case .points(let info) = try NativePlotWorkflow.inspect(point, in: document) else {
            return XCTFail("A fixed point was sent for scalar function analysis")
        }
        XCTAssertEqual(info, try WorkspacePlotInteractions.describe(blockID: point.id, in: document))
        XCTAssertEqual(info.members.first?.point, .init(x: -3, y: 9))
        XCTAssertEqual(info.members.first?.dragAxes, ["x"])
    }

    func testPointListsKeepOriginalPathsWhileGraphsKeepTheirIntersections() throws {
        let list = MathBlock(kind: .plot2D, source: "[(1,2),(5,3)]")
        guard case .points(let info) = try NativePlotWorkflow.inspect(list, in: .init(blocks: [list])) else {
            return XCTFail("Expected separate points")
        }
        XCTAssertEqual(info.members.map(\.path), [[1], [2]])
        XCTAssertEqual(info.members.map(\.dragAxes), [["x", "y"], ["x", "y"]])
        let first = MathBlock(kind: .plot2D, source: "y=(x²−4)/2")
        let second = MathBlock(kind: .plot2D, source: "y=x+2")
        guard case .function(let analysis) = try NativePlotWorkflow.inspect(first, in: .init(blocks: [first, second])) else {
            return XCTFail("A real curve lost its function analysis")
        }
        XCTAssertEqual(analysis.comparisons.first?.points.map(\.x).sorted(), [-2,4])
    }

    func testKeyboardStepNeverPassesThroughTheScreenCoordinateProjection() {
        let point = Point2D(x: 2.9999995410890516, y: 4.000000310611482)
        let right = NativePlotWorkflow.keyboardDestination(point, x: 1, y: 0, bounds: PlotBounds2D())
        XCTAssertEqual(right.x.bitPattern, 0x400999995c018a36)
        XCTAssertEqual(right.y.bitPattern, point.y.bitPattern)
        let zero = Point2D(x: -0.0, y: 4)
        let up = NativePlotWorkflow.keyboardDestination(zero, x: 0, y: 1, bounds: PlotBounds2D())
        XCTAssertEqual(up.x.sign, .minus)
        XCTAssertEqual(up.y, 4.2)
    }
}
