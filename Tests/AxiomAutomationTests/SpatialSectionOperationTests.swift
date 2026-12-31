import XCTest
import AxiomPlot
@testable import AxiomAutomation

final class SpatialSectionOperationTests: XCTestCase {
    private let bounds: JSONValue = .object([
        "xMin": .number(-1), "xMax": .number(1),
        "yMin": .number(100), "yMax": .number(102),
        "zMin": .number(20), "zMax": .number(22)
    ])

    private func section(_ expression: String, axis: String, value: Double,
                         resolution: Int = 8) throws -> Curve2D {
        try AutomationService().execute(.init(operation: "plot3d", arguments: [
            "kind": .string("section"), "expression": .string(expression),
            "axis": .string(axis), "value": .number(value), "bounds": bounds,
            "resolution": .number(Double(resolution)), "maximumEvaluations": .number(2000)
        ])).decode(Curve2D.self)
    }

    func testSectionsUseTheTwoUnfixedWorldAxes() throws {
        // Independent analytic planes. Every returned point lies on the
        // specified plane and covers the corresponding world-axis interval.
        for (axis, fixed, expression, u, lowV, highV) in [
            ("x", 0.0, "y=101", 101.0, 20.0, 22.0),
            ("y", 101.0, "x=0", 0.0, 20.0, 22.0),
            ("z", 21.0, "x=0", 0.0, 100.0, 102.0)
        ] {
            let result = try section(expression, axis: axis, value: fixed)
            let points = result.segments.flatMap { $0 }
            XCTAssertFalse(points.isEmpty, axis)
            XCTAssertTrue(points.allSatisfy { $0.isFinite && $0.x == u && (lowV...highV).contains($0.y) }, axis)
            XCTAssertEqual(try XCTUnwrap(points.map(\.y).min()), lowV, accuracy: 1e-12)
            XCTAssertEqual(try XCTUnwrap(points.map(\.y).max()), highV, accuracy: 1e-12)
            XCTAssertLessThanOrEqual(result.evaluationCount, 2000)
        }
    }

    func testSectionResolutionActuallyChangesSampling() throws {
        let coarse = try section("x=0", axis: "z", value: 21, resolution: 4)
        let fine = try section("x=0", axis: "z", value: 21, resolution: 16)
        XCTAssertGreaterThan(fine.evaluationCount, coarse.evaluationCount)
        XCTAssertGreaterThan(fine.segments.flatMap { $0 }.count, coarse.segments.flatMap { $0 }.count)
        for result in [coarse, fine] {
            XCTAssertTrue(result.segments.flatMap { $0 }.allSatisfy { $0.x == 0 && (100...102).contains($0.y) })
        }
    }

    func testSectionAndRevolutionHonorExplicitEvaluationBudgets() throws {
        for kind in ["section", "revolution"] {
            var args: [String: JSONValue] = ["kind": .string(kind), "expression": .string(kind == "section" ? "x=0" : "1"),
                "resolution": .number(4), "maximumEvaluations": .number(1), "lower": .number(0), "upper": .number(1)]
            XCTAssertThrowsError(try AutomationService().execute(.init(operation: "plot3d", arguments: args))) { error in
                guard case PlotError.evaluationBudgetExceeded = error else {
                    return XCTFail("The explicit sampling budget must stop \(kind), received \(error)")
                }
            }
            for invalid in [0.0, 1.5, 100_000_001.0] {
                args["maximumEvaluations"] = .number(invalid)
                XCTAssertThrowsError(try AutomationService().execute(.init(operation: "plot3d", arguments: args))) { error in
                    guard case AutomationError.invalidArgument(let message) = error else { return XCTFail("\(error)") }
                    XCTAssertTrue(message.contains("maximumEvaluations"))
                }
            }
        }
    }

    func testSectionRejectsInvalidResolutionAndRevolutionKeepsCylinderGeometry() throws {
        for invalid in [0.0, 2.5, 1025.0] {
            XCTAssertThrowsError(try AutomationService().execute(.init(operation: "plot3d", arguments: [
                "kind": .string("section"), "expression": .string("x=0"), "resolution": .number(invalid)
            ]))) { error in
                guard case AutomationError.invalidArgument(let message) = error else { return XCTFail("\(error)") }
                XCTAssertTrue(message.contains("resolution"))
            }
        }
        let cylinder = try AutomationService().execute(.init(operation: "plot3d", arguments: [
            "kind": .string("revolution"), "expression": .string("1"),
            "lower": .number(0), "upper": .number(1), "resolution": .number(4), "maximumEvaluations": .number(10_000)
        ])).decode(Mesh3D.self)
        XCTAssertFalse(cylinder.vertices.isEmpty)
        XCTAssertFalse(cylinder.triangles.isEmpty)
        XCTAssertLessThanOrEqual(cylinder.evaluationCount, 10_000)
        for p in cylinder.vertices {
            XCTAssertTrue(p.isFinite && (0...1).contains(p.x))
            XCTAssertEqual(p.y * p.y + p.z * p.z, 1, accuracy: 1e-12)
        }
        XCTAssertNil(cylinder.parameters)
    }
}
