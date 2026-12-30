import Foundation
import XCTest
@testable import AxiomPlot

final class PlotSeriesTests: XCTestCase {
    func testScalarSingleElementListAndEmptyListRemainDistinctThroughJSON() throws {
        let point = Point2D(x: 1, y: 2)
        let scalar = PlotSeries(isList: false, members: [PlotSeriesMember(path: [], geometry: point)], evaluationCount: 1)
        let singleton = PlotSeries(isList: true, members: [PlotSeriesMember(path: [1], geometry: point)], evaluationCount: 1)
        let empty = PlotSeries<Point2D>(isList: true, members: [], evaluationCount: 0)
        for source in [scalar, singleton, empty] {
            let encoded = try JSONEncoder().encode(source)
            let decoded = try JSONDecoder().decode(PlotSeries<Point2D>.self, from: encoded)
            XCTAssertEqual(decoded, source)
        }
        XCTAssertNotEqual(scalar, singleton)
        XCTAssertThrowsError(try PlotSeries<Point2D>(isList: false, members: [], evaluationCount: 0).validate())
        XCTAssertThrowsError(try PlotSeries(isList: false, members: singleton.members, evaluationCount: 1).validate())
        XCTAssertThrowsError(try PlotSeries(isList: true, members: scalar.members, evaluationCount: 1).validate())
    }

    func testEmptyAndFailedMembersKeepTheirOriginalListSlots() throws {
        let absent = PlotSeriesMember<Point2D>(path: [1], diagnostics: ["No finite samples were available in the requested viewport."])
        let valid = PlotSeriesMember(path: [2], geometry: Point2D(x: 5, y: 10))
        let failure = PlotComponentError(code: "type", message: "The selected component is a matrix, not a real plotting value.")
        let failed = PlotSeriesMember<Point2D>(path: [3], componentError: failure)
        let source = PlotSeries(isList: true, members: [absent, valid, failed], evaluationCount: 17,
                                diagnostics: ["One component could not be sampled."])
        let encoded = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(PlotSeries<Point2D>.self, from: encoded)
        XCTAssertEqual(decoded, source)
        XCTAssertEqual(decoded.members.map(\.path), [[1], [2], [3]])
        XCTAssertNil(decoded.members[0].geometry)
        XCTAssertNil(decoded.members[0].componentError)
        XCTAssertEqual(decoded.members[1].geometry, Point2D(x: 5, y: 10))
        XCTAssertEqual(decoded.members[2].componentError, failure)
        XCTAssertEqual(decoded.evaluationCount, 17)
    }

    func testPathsUseNumericOrderingAndCannotContainBothParentAndChildLeaves() throws {
        func series(_ paths: [[Int]]) -> PlotSeries<Point2D> {
            PlotSeries(isList: true, members: paths.map { PlotSeriesMember(path: $0, geometry: Point2D(x: 0, y: 0)) }, evaluationCount: 1)
        }
        try series([[1, 2], [1, 10], [2], [10]]).validate()
        for invalid in [[[10], [2]], [[1], [1]], [[1], [1, 2]], [[0]], [[-1]], [[]]] {
            XCTAssertThrowsError(try series(invalid).validate())
            XCTAssertThrowsError(try JSONEncoder().encode(series(invalid)))
        }
        let malformed = #"{"isList":true,"members":[{"path":[2],"geometry":{"x":1,"y":2}},{"path":[1],"geometry":{"x":3,"y":4}}],"evaluationCount":2}"#
        XCTAssertThrowsError(try JSONDecoder().decode(PlotSeries<Point2D>.self, from: Data(malformed.utf8)))
    }

    func testMissingGeometryCannotSilentlyMasqueradeAsSuccessOrLoseItsError() throws {
        let unknown = PlotSeriesMember<Point2D>(path: [1])
        XCTAssertThrowsError(try unknown.validate())
        XCTAssertThrowsError(try JSONEncoder().encode(unknown))
        let contradictory = PlotSeriesMember(path: [1], geometry: Point2D(x: 1, y: 2),
            componentError: PlotComponentError(code: "domain", message: "A real coordinate is required."))
        XCTAssertThrowsError(try contradictory.validate())
        let missingEvidence = #"{"path":[1],"diagnostics":[]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(PlotSeriesMember<Point2D>.self, from: Data(missingEvidence.utf8)))
        XCTAssertThrowsError(try PlotComponentError(code: "", message: "An error occurred.").validate())
        XCTAssertThrowsError(try PlotComponentError(code: "domain", message: "   ").validate())
        let valid = PlotSeriesMember(path: [], geometry: Point2D(x: 0, y: 0))
        XCTAssertThrowsError(try PlotSeries(isList: false, members: [valid], evaluationCount: -1).validate())
    }
}
