import XCTest
@testable import AxiomMath

final class SpatialValueTests: XCTestCase {
    private let engine = MathEngine()

    private func assertPoint(_ value: MathValue, _ expected: [Int64], file: StaticString = #filePath, line: UInt = #line) throws {
        let point = try XCTUnwrap(value.pointValue, file: file, line: line)
        XCTAssertEqual(point.coordinates, expected.map(MathValue.integer), file: file, line: line)
    }
    private func assertApproximatePoint(_ value: MathValue, _ expected: [Double], accuracy: Double = 2e-14, file: StaticString = #filePath, line: UInt = #line) throws {
        let point = try XCTUnwrap(value.pointValue, file: file, line: line)
        XCTAssertEqual(point.dimension, expected.count, file: file, line: line)
        for (coordinate, reference) in zip(point.coordinates, expected) {
            XCTAssertEqual(try coordinate.requireReal(), reference, accuracy: accuracy, file: file, line: line)
        }
    }

    func testTypedConstructorsKeepAnchorsAndExactCoordinates() throws {
        let result = try engine.evaluate("vector((1/3,2),(4/3,5))")
        let vector = try XCTUnwrap(result.vectorValue)
        XCTAssertTrue(result.isExact)
        XCTAssertFalse(vector.isBasedAtOrigin)
        XCTAssertNil(result.realValue)
        XCTAssertEqual(vector.start.x, .exact(try Rational(1).divided(by: 3)))
        try assertPoint(engine.evaluate("vector((1/3,2),(4/3,5)).displacement"), [1,3])
        try assertPoint(engine.evaluate("vector(vector((1,2),(4,6))).start"), [0,0])
        try assertPoint(engine.evaluate("vector((10,20),vector((1,2),(4,6))).end"), [13,24])
        XCTAssertEqual(try engine.evaluate("vector(2,3,4).z"), .integer(4))
        XCTAssertEqual(try engine.evaluate("segment((1,2),(3,4)).end.x"), .integer(3))
        XCTAssertEqual(try engine.evaluate("triangle((0,0),(3,0),(0,4)).vertices[2]"), try engine.evaluate("(3,0)"))
        XCTAssertEqual(try engine.evaluate("sphere((1,2,3),1/7).radius"), .exact(try Rational(1).divided(by: 7)))
        XCTAssertThrowsError(try engine.evaluate("vector((1e-400,0),(1,0)).x"))
        XCTAssertFalse(try XCTUnwrap(engine.evaluate("vector((1e-400,0),(1,0))").vectorValue).isBasedAtOrigin)
    }

    func testExactDistanceMidpointAndTriangleMeasurements() throws {
        XCTAssertEqual(try engine.evaluate("distance((0,0),(3/5,4/5))"), .integer(1))
        XCTAssertEqual(try engine.evaluate("distance((1,2,3),(3,5,9))"), .integer(7))
        XCTAssertEqual(try engine.evaluate("midpoint((1/3,2/7),(5/3,12/7))"), try engine.evaluate("(1,1)"))
        try assertPoint(engine.evaluate("midpoint(segment((1,2,3),(3,4,5)))"), [2,3,4])
        XCTAssertEqual(try engine.evaluate("area(triangle((0,0),(3,0),(0,4)))"), .integer(6))
        XCTAssertEqual(try engine.evaluate("perimeter(triangle((0,0),(3,0),(0,4)))"), .integer(12))
        XCTAssertEqual(try engine.evaluate("triangle((0,0,0),(3,0,0),(0,0,4)).area"), .integer(6))
        XCTAssertEqual(try engine.evaluate("abs((3,4))"), .integer(5))
        XCTAssertEqual(try engine.evaluate("length(vector((1,2),(4,6)))"), .integer(5))
    }

    func testOriginVectorAlgebraAndExplicitRebasing() throws {
        XCTAssertEqual(try engine.evaluate("dot(vector(1,2,3),vector(4,-5,6))"), .integer(12))
        try assertPoint(engine.evaluate("cross(vector(1,2,3),vector(4,5,6)).end"), [-3,6,-3])
        try assertPoint(engine.evaluate("cross((1,0,0),(0,1,0))"), [0,0,1])
        try assertPoint(engine.evaluate("(vector(1,2)+vector(3,4)).end"), [4,6])
        try assertPoint(engine.evaluate("(vector(1,2)-vector(3,4)).end"), [-2,-2])
        XCTAssertEqual(try engine.evaluate("normalize(vector(3,4)).end"), try engine.evaluate("(3/5,4/5)"))
        XCTAssertEqual(try engine.evaluate("dot(vector(vector((1,2),(4,6))),vector(1,1))"), .integer(7))
        for source in [
            "dot(vector((1,1),(2,2)),vector(1,2))",
            "cross(vector((1,0,0),(2,0,0)),vector(0,1,0))",
            "vector((1,1),(2,2))+vector(1,2)",
            "normalize(vector((1,1),(2,2)))",
            "vector((1,1),(2,2)).y", "cross(vector(1,0),vector(0,1))",
            "vector(1,2)*vector(3,4)", "dot((1,2),vector(3,4))"
        ] { XCTAssertThrowsError(try engine.evaluate(source), source) }
    }

    func testListsBroadcastWhilePrimitivesStayAtomic() throws {
        XCTAssertEqual(try engine.evaluate("distance((0,0),[(3,4),(5,12)])"), .list([.integer(5),.integer(13)]))
        XCTAssertEqual(try engine.evaluate("vector([1,2],3).end.y"), .list([.integer(3),.integer(3)]))
        XCTAssertEqual(try engine.evaluate("segment((0,0),([1,2],[3,4])).end.x"), .list([.integer(1),.integer(2)]))
        XCTAssertEqual(try engine.evaluate("norm([vector(3,4),vector(5,12)])"), .list([.integer(5),.integer(13)]))
        XCTAssertEqual(try engine.evaluate("length([vector(3,4),vector(5,12)])"), .integer(2))
        XCTAssertEqual(try engine.evaluate("abs([(3,4),(5,12)])"), .list([.integer(5),.integer(13)]))
        XCTAssertEqual(try engine.evaluate("sphere((0,0,0),[1/2,1/3]).radius"), try engine.evaluate("[1/2,1/3]"))
        XCTAssertThrowsError(try engine.evaluate("segment([0,0],[1,1])"))
        XCTAssertThrowsError(try engine.evaluate("vector([1,2])"))
        XCTAssertThrowsError(try engine.evaluate("distance([(0,0),(1,1)],[(2,2)])"))
        XCTAssertEqual(try engine.evaluate("[]"), .list([]))
    }

    func testAffineTransformationsUseActualEndpointsAndMatrixShapes() throws {
        try assertPoint(engine.evaluate("(segment((1,2),(3,4))+(10,-1)).end"), [13,3])
        try assertPoint(engine.evaluate("(2*vector((1,2),(3,4))).start"), [2,4])
        try assertPoint(engine.evaluate("((10,-1)+segment((1,2),(3,4))).end"), [13,3])
    }

    func testMatrixAndCenteredTransformsPreserveExactGeometry() throws {
        XCTAssertEqual(try engine.evaluate("(vector((1,2),(3,4))/2).end"), try engine.evaluate("(3/2,2)"))
        try assertPoint(engine.evaluate("dilate((4,5),(1,1),-2)"), [-5,-7])
        try assertPoint(engine.evaluate("translate((1,2),(3,4),(5,7))"), [3,5])
        try assertPoint(engine.evaluate("translate((1,2),vector((3,4),(5,7)))"), [3,5])
        try assertPoint(engine.evaluate("matrix([[2,1],[0,-1]])*(3,4)"), [10,-4])
        let triangle = try XCTUnwrap(engine.evaluate("matrix([[2,1],[0,-1]])*triangle((0,0),(3,0),(0,4))").triangleValue)
        XCTAssertEqual(triangle.vertices, [try MathPoint([.integer(0),.integer(0)]), try MathPoint([.integer(6),.integer(0)]), try MathPoint([.integer(4),.integer(-4)])])
        XCTAssertEqual(try engine.evaluate("area(matrix([[2,1],[0,-1]])*triangle((0,0),(3,0),(0,4)))"), .integer(12))
        try assertPoint(engine.evaluate("(matrix([[1,0,0],[0,0,1]])*segment((1,2,3),(4,5,6))).end"), [4,6])
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,0,0],[0,1,0]])*(1,2)"))
        XCTAssertThrowsError(try engine.evaluate("(1,2)*matrix([[1,0],[0,1]])"))
        XCTAssertThrowsError(try engine.evaluate("matrix([[i,0],[0,1]])*(1,2)"))
    }

    func testSpheresRejectNonuniformImagesAndKeepSingletonMeaning() throws {
        let sphere = try XCTUnwrap(engine.evaluate("dilate(sphere((1,2,3),1/7),(0,0,0),-5)").sphereValue)
        XCTAssertEqual(sphere.radius, .exact(try Rational(5).divided(by: 7)))
        try assertPoint(.point(sphere.center), [-5,-10,-15])
        let transformed = try XCTUnwrap(engine.evaluate("matrix([[3,-4,0],[4,3,0],[0,0,5]])*sphere((1,0,0),1/7)").sphereValue)
        try assertPoint(.point(transformed.center), [3,4,0])
        XCTAssertEqual(transformed.radius, .exact(try Rational(5).divided(by: 7)))
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,0,0],[0,2,0],[0,0,1]])*sphere((0,0,0),1)"))
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,1,0],[0,1,0],[0,0,1]])*sphere((0,0,0),1)"))
        let nearUniform = try MathMatrix([[.real(1),.real(0),.real(0)], [.real(0),.real(1.000000000000001),.real(0)], [.real(0),.real(0),.real(1)]])
        XCTAssertThrowsError(try engine.evaluate("M*sphere((0,0,0),1)", bindings: ["M": .matrix(nearUniform)]))
        let singleton = try XCTUnwrap(engine.evaluate("matrix([[1,1,0],[0,2,0],[0,0,0]])*sphere((1,2,3),0)").sphereValue)
        try assertPoint(.point(singleton.center), [3,4,0]); XCTAssertEqual(singleton.radius, .integer(0))
        XCTAssertEqual(try engine.evaluate("sphere((0,0,0),1e400).radius"), .exact(try Rational(decimal: "1e400")))
        XCTAssertThrowsError(try engine.evaluate("sphere((0,0,0),-1e-400)"))
    }

    func testRotationsRespectAngleModeAndIndependentAxisGeometry() throws {
        var degrees = MathEngine(angleMode: .degrees)
        try assertPoint(degrees.evaluate("rotate((2,1),(1,1),90)"), [1,2])
        try assertPoint(degrees.evaluate("rotate((1,0),(0,0),360*10^400+90)"), [0,1])
        try degrees.define(name: "sin", parameters: ["x"], expression: "0")
        try degrees.define(name: "cos", parameters: ["x"], expression: "0")
        try assertPoint(degrees.evaluate("rotate((1,0),(0,0),90)"), [0,1])
        try assertApproximatePoint(engine.evaluate("rotate((1,0),(0,0),pi/2)"), [0,1])
        try assertPoint(degrees.evaluate("rotate3d((2,1,0),vector((1,1,0),(1,1,5)),90)"), [1,2,0])
        // A positive 120-degree rotation about (1,1,1) cycles the coordinate
        // axes. This expected point is independent of the implemented formula.
        try assertApproximatePoint(degrees.evaluate("rotate3d((1,0,0),vector(1,1,1),120)"), [0,1,0])
        XCTAssertEqual(try degrees.evaluate("rotate3d(sphere((1,0,0),2/7),vector(0,0,1),90).radius"), .exact(try Rational(2).divided(by: 7)))
        try assertPoint(degrees.evaluate("rotate3d(sphere((1,0,0),2/7),vector(0,0,1),90).center"), [0,1,0])
        XCTAssertThrowsError(try degrees.evaluate("rotate3d((1,0,0),vector(0,0,0),90)"))
        XCTAssertThrowsError(try degrees.evaluate("rotate((1,2,3),(0,0,0),90)"))
    }

    func testReflectionUsesTheInfiniteLineAndHandlesLargeExactEndpoints() throws {
        try assertPoint(engine.evaluate("reflect((2,1),segment((0,1),(1,2)))"), [0,3])
        try assertPoint(engine.evaluate("reflect((2,3),vector((-1e400,-1e400),(1e400,1e400)))"), [3,2])
        XCTAssertEqual(try engine.evaluate("reflect(reflect((3/7,5/11),segment((1,2),(4,6))),segment((1,2),(4,6)))"), try engine.evaluate("(3/7,5/11)"))
        XCTAssertEqual(try engine.evaluate("area(reflect(triangle((0,0),(3,0),(0,4)),segment((0,0),(1,1))))"), .integer(6))
        XCTAssertThrowsError(try engine.evaluate("reflect((1,2),segment((0,0),(0,0)))"))
        XCTAssertThrowsError(try engine.evaluate("reflect((1,2,3),vector(1,0,0))"))
    }

    func testDegenerateObjectsRemainValidWithoutInventingDirections() throws {
        XCTAssertEqual(try engine.evaluate("norm(vector(0,0))"), .integer(0))
        XCTAssertEqual(try engine.evaluate("segment((1,2),(1,2)).length"), .integer(0))
        XCTAssertEqual(try engine.evaluate("area(triangle((0,0,0),(1,2,3),(2,4,6)))"), .integer(0))
        XCTAssertEqual(try engine.evaluate("area(triangle((1,2),(1,2),(1,2)))"), .integer(0))
        XCTAssertThrowsError(try engine.evaluate("normalize((0,0))"))
        XCTAssertThrowsError(try engine.evaluate("normalize(vector(0,0,0))"))
        XCTAssertThrowsError(try engine.evaluate("length(sphere((0,0,0),1))"))
        let flat = try XCTUnwrap(engine.evaluate("triangle((0,0,0),(1,2,3),(2,4,6))").triangleValue)
        XCTAssertTrue(try flat.isDegenerate)
        XCTAssertThrowsError(try flat.unitNormal)
        let oriented = try XCTUnwrap(engine.evaluate("triangle((0,0,0),(1,0,0),(0,1,0))").triangleValue)
        XCTAssertFalse(try oriented.isDegenerate)
        try assertPoint(.point(oriented.unitNormal), [0,0,1])
        for source in ["segment((0,0),(0,0,0))", "triangle((0,0),(1,0),(0,1,0))", "sphere((0,0),1)", "sphere((0,0,0),-1)", "vector(1,2).z", "vector(1,2,3,4)"] {
            XCTAssertThrowsError(try engine.evaluate(source), source)
        }
    }

    func testLargeAndSubnormalInputsDoNotOverflowIntermediateGeometry() throws {
        let huge = Double.greatestFiniteMagnitude, tiny = Double.leastNonzeroMagnitude
        let a = try MathPoint([.real(huge),.real(tiny)])
        let midpoint = try a.midpoint(with: a)
        XCTAssertEqual(midpoint.x.realValue, huge)
        XCTAssertEqual(midpoint.y.realValue, tiny)
        let tinyVector = try MathVector(displacement: MathPoint([.real(tiny),.real(tiny)]))
        try assertApproximatePoint(engine.evaluate("(v/s).end", bindings: ["v": .spatial(.vector(tinyVector)), "s": .real(tiny)]), [1,1], accuracy: 0)
        let x = try MathPoint([.real(1e308),.real(1e308)])
        let y = try MathPoint([.real(1e308),.real(-1e308)])
        XCTAssertEqual(try engine.evaluate("dot(a,b)", bindings: ["a": .point(x),"b": .point(y)]).requireReal(), 0)
        let p = try MathPoint([.real(1e308),.real(1e308),.real(0)])
        try assertApproximatePoint(engine.evaluate("cross(p,p)", bindings: ["p": .point(p)]), [0,0,0], accuracy: 0)
        XCTAssertEqual(try engine.evaluate("dot((1e-200,0),(1e-200,0))"), .exact(try Rational(decimal: "1e-400")))
        let tinyPoint = try MathPoint([.real(1e-200),.real(0)])
        XCTAssertThrowsError(try engine.evaluate("dot(p,p)", bindings: ["p": .point(tinyPoint)]))
        try assertApproximatePoint(engine.evaluate("normalize((1e400,1e400))"), [1 / sqrt(2.0),1 / sqrt(2.0)])
        let translated = try engine.evaluate("translate(p,a,b)", bindings: [
            "p": .point(try MathPoint([.real(-1e308),.real(0)])),
            "a": .point(try MathPoint([.real(-1e308),.real(0)])),
            "b": .point(try MathPoint([.real(1e308),.real(0)]))
        ])
        XCTAssertEqual(try XCTUnwrap(translated.pointValue).x.realValue, 1e308)
        let axis = try MathVector(start: MathPoint([.real(0),.real(0),.real(-1e308)]), end: MathPoint([.real(0),.real(0),.real(1e308)]))
        // The axis displacement is larger than binary64, but its direction
        // and this rotated point are both representable.
        try assertApproximatePoint(MathEngine(angleMode: .degrees).evaluate("rotate3d((1,0,0),axis,90)", bindings: ["axis": .spatial(.vector(axis))]), [0,1,0], accuracy: 0)
        XCTAssertEqual(try axis.scaledLength(by: .real(0.125)).requireReal(), 2.5e307, accuracy: 5e292)
    }

    func testCodecsRejectInvalidPrimitiveShapesAndRetainTypes() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let values = try engine.evaluate("[segment((1/3,2),(3,4)),vector(1,2,3),triangle((0,0),(1,0),(0,1)),sphere((1,2,3),0)]")
        XCTAssertEqual(try decoder.decode(MathValue.self, from: encoder.encode(values)), values)
        let two = try MathPoint([.integer(0),.integer(0)]), three = try MathPoint([.integer(0),.integer(0),.integer(0)])
        func object<T: Encodable>(_ value: T) throws -> Any { try JSONSerialization.jsonObject(with: encoder.encode(value)) }
        let badSegment: [String: Any] = ["start": try object(two), "end": try object(three)]
        XCTAssertThrowsError(try decoder.decode(MathSegment.self, from: JSONSerialization.data(withJSONObject: badSegment)))
        XCTAssertThrowsError(try decoder.decode(MathVector.self, from: JSONSerialization.data(withJSONObject: badSegment)))
        let badTriangle: [String: Any] = ["vertices": try [two,two,two,two].map { try object($0) }]
        XCTAssertThrowsError(try decoder.decode(MathTriangle.self, from: JSONSerialization.data(withJSONObject: badTriangle)))
        for radius in [MathValue.integer(-1), .boolean(false), .point(two)] {
            let badSphere: [String: Any] = ["center": try object(three), "radius": try object(radius)]
            XCTAssertThrowsError(try decoder.decode(MathSphere.self, from: JSONSerialization.data(withJSONObject: badSphere)))
        }
        XCTAssertThrowsError(try MathPoint([.real(.infinity),.integer(0)]))
        XCTAssertThrowsError(try MathSphere(center: three, radius: .real(.nan)))
        XCTAssertThrowsError(try MathPoint([values,.integer(0)]))
    }
}
