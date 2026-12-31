import Foundation
import XCTest
import AxiomMath
import AxiomGeometry
import AxiomDocument
@testable import AxiomAutomation

final class GeometryBinary64BridgeTests: XCTestCase {
    private func reopened(_ geometry: GeometryDocument, extra: [MathBlock] = []) throws -> (WorkspaceDocument, UUID) {
        let block = MathBlock(kind: .geometry, source: try WorkspaceGeometryBindings.encode(geometry))
        let document = WorkspaceDocument(blocks: [block] + extra)
        return (try DocumentCodec.decode(DocumentCodec.encode(document)), block.id)
    }

    func testStoredBinary64CoordinatesKeepTheirTypeBitsAndSignedZeroAfterReopening() throws {
        for coordinate: Double in [-0.0, Double.leastNonzeroMagnitude, 0.1, -Double.greatestFiniteMagnitude] {
            let geometry = GeometryDocument(nodes: [
                GeometryNode(id: "p", construction: .freePoint(.init(x: coordinate, y: -0.0)))
            ])
            let (document, id) = try reopened(geometry)
            let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document)
            let point = try XCTUnwrap(snapshot.values["p"]?.pointValue)
            guard case .real(let x) = point.x, case .real(let y) = point.y else {
                XCTFail("Stored binary64 coordinates became exact decimal values"); continue
            }
            XCTAssertEqual(x.bitPattern, coordinate.bitPattern)
            XCTAssertEqual(y.bitPattern, (-0.0).bitPattern)
            guard case .point(let rendered)? = snapshot.renderValues["p"] else {
                XCTFail("Missing native point"); continue
            }
            XCTAssertEqual(rendered.x.bitPattern, coordinate.bitPattern)
            XCTAssertEqual(rendered.y.bitPattern, (-0.0).bitPattern)
        }
    }

    func testDependentMidpointRejectsUnrepresentableBinary64ResultAfterReopening() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "a", construction: .freePoint(.init(x: 0, y: 0))),
            GeometryNode(id: "b", construction: .freePoint(.init(x: Double.leastNonzeroMagnitude, y: 0))),
            GeometryNode(id: "s", construction: .segment(from: "a", to: "b")),
            GeometryNode(id: "g", construction: .pointOnSegment(segment: "s", parameter: 0.5))
        ])
        let (document, id) = try reopened(geometry)
        XCTAssertThrowsError(try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document))
        XCTAssertThrowsError(try AutomationService().execute(.init(operation: "geometry", arguments: [
            "op": .string("evaluate"), "document": .from(document), "blockID": .string(id.uuidString)
        ])))
    }

    func testExplicitExactExpressionsAndUserRealFunctionsKeepTheirOwnSemantics() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "literal", construction: .freePoint(.init(x: 0.1, y: -0.0))),
            GeometryNode(id: "exact", construction: .freePoint(.init(x: 0, y: 0)),
                         parameterExpressions: ["x": "1/3", "y": "-1/7"])
        ])
        let (document, id) = try reopened(geometry, extra: [
            MathBlock(source: "real(x)=7"), MathBlock(source: "complex(x,y)=9")
        ])
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document)
        XCTAssertEqual(snapshot.values["literal"]?.pointValue?.x, .real(0.1))
        XCTAssertFalse(try XCTUnwrap(snapshot.values["literal"]).isExact)
        let point = try XCTUnwrap(snapshot.values["exact"]?.pointValue)
        XCTAssertTrue(point.isExact)
        XCTAssertEqual(point.x, .exact(try Rational(1, 3)))
        XCTAssertEqual(point.y, .exact(try Rational(-1, 7)))
        XCTAssertEqual(try MathEngine().evaluate("real(1/3)"), .exact(try Rational(1, 3)))
        XCTAssertEqual(try WorkspaceEvaluator.makeEngine(document).0.evaluate("real(1)"), .integer(7))
    }

    private func checkStoredLine(_ first: GeometryPoint, _ last: GeometryPoint) throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "a", construction: .freePoint(first)),
            GeometryNode(id: "b", construction: .freePoint(last)),
            GeometryNode(id: "l", construction: .line(through: "a", and: "b"))
        ])
        let (document, id) = try reopened(geometry)
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document)
        XCTAssertTrue(snapshot.renderErrors.isEmpty)
        XCTAssertFalse(try XCTUnwrap(snapshot.values["l"]).isExact)
        guard case .line(let actual)? = snapshot.renderValues["l"] else {
            return XCTFail("The stored finite endpoints lost their renderable line")
        }
        let reference = try GeometryLine(through: first, and: last)
        for (value, expected) in [(actual.a, reference.a), (actual.b, reference.b), (actual.c, reference.c)] {
            XCTAssertEqual(value, expected, accuracy: 2 * expected.ulp)
            if expected != 0 { XCTAssertNotEqual(value, 0) }
        }
    }

    func testStoredHugeOffsetLineNormalizesBeforeProjection() throws {
        let value = 0.75 * Double.greatestFiniteMagnitude
        try checkStoredLine(.init(x: value, y: 0), .init(x: 0, y: value))
    }

    func testStoredTinyOffsetLineNormalizesBeforeProjection() throws {
        let value: Double = 0x1p-900
        try checkStoredLine(.init(x: value, y: 0), .init(x: 0, y: value))
    }

    func testStoredOppositeEndpointsNormalizeBeforeProjection() throws {
        let value = Double.greatestFiniteMagnitude
        try checkStoredLine(.init(x: -value, y: -value), .init(x: value, y: value))
    }

    func testStoredOrdinaryLineRemainsApproximateAfterReopening() throws {
        try checkStoredLine(.init(x: 3, y: 0), .init(x: 0, y: 3))
    }

    func testInlineGeometryFailureKeepsStableContextAcrossRequests() throws {
        let geometry = GeometryDocument(nodes: [
            GeometryNode(id: "a", construction: .freePoint(.init(x: 0, y: 0))),
            GeometryNode(id: "b", construction: .freePoint(.init(x: Double.leastNonzeroMagnitude, y: 0))),
            GeometryNode(id: "s", construction: .segment(from: "a", to: "b")),
            GeometryNode(id: "g", construction: .pointOnSegment(segment: "s", parameter: 0.5))
        ])
        var diagnostics: [String] = []
        for _ in 0..<2 {
            do {
                _ = try AutomationService().execute(.init(operation: "geometry", arguments: [
                    "op": .string("evaluate"), "geometry": .from(geometry)
                ]))
                XCTFail("An unrepresentable nonzero point must not succeed")
            } catch {
                XCTAssertEqual((error as? MathError)?.code, "resource_limit")
                diagnostics.append(error.localizedDescription)
                XCTAssertTrue(error.localizedDescription.contains("outside binary64 range"))
                XCTAssertTrue(error.localizedDescription.contains("g:"))
            }
        }
        XCTAssertEqual(diagnostics.count, 2)
        XCTAssertEqual(diagnostics.first, diagnostics.last)
    }

    func testSubnormalDeterminantIsRescaledBeforeItsLastBitIsRounded() throws {
        let tiny = Double.leastNonzeroMagnitude
        let first = GeometryPoint(x: 0.25, y: 0)
        let last = GeometryPoint(x: 0, y: 3 * tiny)
        let geometry = GeometryDocument(nodes: [
            .init(id: "p", construction: .freePoint(first)),
            .init(id: "q", construction: .freePoint(last)),
            .init(id: "l", construction: .line(through: "p", and: "q"))
        ])
        let (document, blockID) = try reopened(geometry)
        let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: blockID, in: document)
        guard case .line(let actual)? = snapshot.renderValues["l"] else { return XCTFail("Missing stored line") }
        XCTAssertEqual(actual.a, 12 * tiny)
        XCTAssertEqual(actual.b, 1)
        XCTAssertEqual(actual.c, -3 * tiny)
        XCTAssertEqual(actual, try GeometryLine(through: first, and: last))
    }

    func testSharedSegmentInterpolationPreservesRealZeroBitsWithoutChangingExactness() throws {
        let source = try MathSegment(start: MathPoint([.real(-0.0), .real(-0.0)]),
                                     end: MathPoint([.real(1), .real(-0.0)]))
        for parameter: Double in [0, 0.25, 1, 2] {
            let point = try source.interpolated(at: .real(parameter))
            XCTAssertFalse(point.isExact)
            XCTAssertEqual(try point.y.requireReal().bitPattern, (-0.0).bitPattern)
            if parameter == 0 { XCTAssertEqual(try point.x.requireReal().bitPattern, (-0.0).bitPattern) }
            else { XCTAssertEqual(try point.x.requireReal(), parameter) }
        }
        let mixed = try MathSegment(start: MathPoint([.real(0), .real(-0.0)]),
                                    end: MathPoint([.real(1), .real(0.0)]))
        XCTAssertEqual(try mixed.interpolated(at: .real(0)).y.requireReal().bitPattern, (-0.0).bitPattern)
        XCTAssertEqual(try mixed.interpolated(at: .real(1)).y.requireReal().bitPattern, 0.0.bitPattern)
        XCTAssertEqual(try mixed.interpolated(at: .real(0.25)).y.requireReal().bitPattern, 0.0.bitPattern)
        let exact = try MathSegment(start: MathPoint([.integer(0), .integer(0)]),
                                    end: MathPoint([.integer(1), .integer(0)]))
        XCTAssertEqual(try exact.interpolated(at: .exact(Rational(1, 4))).y, .integer(0))
        XCTAssertTrue(try exact.interpolated(at: .exact(Rational(1, 4))).isExact)
        XCTAssertFalse(try exact.interpolated(at: .real(0)).isExact)
    }

    func testDerivedSegmentGliderKeepsNegativeZeroAfterDocumentReopening() throws {
        for parameter: Double in [0, 0.25, 1] {
            let geometry = GeometryDocument(nodes: [
                GeometryNode(id: "a", construction: .freePoint(.init(x: -0.0, y: -0.0))),
                GeometryNode(id: "b", construction: .freePoint(.init(x: 1, y: -0.0))),
                GeometryNode(id: "s", construction: .segment(from: "a", to: "b")),
                GeometryNode(id: "g", construction: .pointOnSegment(segment: "s", parameter: parameter))
            ])
            let (document, id) = try reopened(geometry)
            let snapshot = try WorkspaceGeometryEvaluator.evaluate(blockID: id, in: document)
            let point = try XCTUnwrap(snapshot.values["g"]?.pointValue)
            XCTAssertEqual(try point.y.requireReal().bitPattern, (-0.0).bitPattern)
            if parameter == 0 { XCTAssertEqual(try point.x.requireReal().bitPattern, (-0.0).bitPattern) }
            guard case .point(let rendered)? = snapshot.renderValues["g"] else {
                XCTFail("Missing dependent glider"); continue
            }
            XCTAssertEqual(rendered.y.bitPattern, (-0.0).bitPattern)
            let native = try GeometrySegment(start: .init(x: -0.0, y: -0.0), end: .init(x: 1, y: -0.0))
                .interpolated(at: parameter)
            XCTAssertEqual(rendered.x.bitPattern, native.x.bitPattern)
            XCTAssertEqual(rendered.y.bitPattern, native.y.bitPattern)
        }
    }
}
