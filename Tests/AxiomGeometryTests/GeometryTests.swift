import XCTest
@testable import AxiomGeometry

final class GeometryTests: XCTestCase {
    private func point(_ id: String, _ x: Double, _ y: Double) -> GeometryNode { GeometryNode(id: id, construction: .freePoint(GeometryPoint(x: x,y: y))) }

    func testConstructionOrderAndDynamicMovement() throws {
        var document = GeometryDocument(nodes: [
            GeometryNode(id: "M", construction: .midpoint("A","B")),
            GeometryNode(id: "l", construction: .line(through: "A",and: "B")), point("B",4,0),point("A",0,0)
        ])
        guard case .point(let midpoint)? = try document.evaluate()["M"] else { return XCTFail("Missing midpoint") }
        XCTAssertEqual(midpoint, GeometryPoint(x: 2,y: 0))
        try document.movePoint(id: "B",to: GeometryPoint(x: 4,y: 2))
        guard case .point(let moved)? = try document.evaluate()["M"] else { return XCTFail("Missing midpoint") }
        XCTAssertEqual(moved, GeometryPoint(x: 2,y: 1))
        XCTAssertThrowsError(try document.movePoint(id: "M",to: GeometryPoint(x: 8,y: 8)))
    }
    func testCyclesMissingIDsAndDegenerateLineAreErrors() {
        let cycle = GeometryDocument(nodes: [GeometryNode(id: "A",construction: .midpoint("A","B")),point("B",0,0)])
        XCTAssertThrowsError(try cycle.evaluate())
        XCTAssertThrowsError(try GeometryDocument(nodes: [GeometryNode(id:"A",construction:.midpoint("X","Y"))]).evaluate())
        XCTAssertThrowsError(try GeometryLine(through: GeometryPoint(x:0,y:0),and: GeometryPoint(x:0,y:0)))
    }
    func testCircleLineIntersectionsAndTangent() throws {
        let circle = try GeometryCircle(center: GeometryPoint(x:0,y:0),radius: 1)
        let line = try GeometryLine(a:0,b:1,c:0)
        let points = try GeometryOperations.intersections(.circle(circle),.line(line))
        XCTAssertEqual(points,[GeometryPoint(x:-1,y:0),GeometryPoint(x:1,y:0)])
        XCTAssertEqual(try GeometryOperations.intersections(.circle(circle),.line(GeometryLine(a:0,b:1,c:-1))).count,1)
        XCTAssertTrue(try GeometryOperations.intersections(.circle(circle),.line(GeometryLine(a:0,b:1,c:-2))).isEmpty)
        XCTAssertThrowsError(try GeometryOperations.intersections(.circle(circle),.circle(circle)))
    }
    func testCollinearSegmentsClassifyDisjointTouchingAndOverlapping() throws {
        let first = GeometryValue.segment(GeometrySegment(start:GeometryPoint(x:0,y:0),end:GeometryPoint(x:1,y:0)))
        let disjoint = GeometryValue.segment(GeometrySegment(start:GeometryPoint(x:2,y:0),end:GeometryPoint(x:3,y:0)))
        let touching = GeometryValue.segment(GeometrySegment(start:GeometryPoint(x:1,y:0),end:GeometryPoint(x:2,y:0)))
        let overlapping = GeometryValue.segment(GeometrySegment(start:GeometryPoint(x:0.5,y:0),end:GeometryPoint(x:2,y:0)))
        XCTAssertTrue(try GeometryOperations.intersections(first,disjoint).isEmpty)
        XCTAssertEqual(try GeometryOperations.intersections(first,touching),[GeometryPoint(x:1,y:0)])
        XCTAssertThrowsError(try GeometryOperations.intersections(first,overlapping))
    }
    func testCircumcircleAnglesAndPolygonMeasurements() throws {
        let a = GeometryPoint(x:0,y:0),b = GeometryPoint(x:4,y:0),c = GeometryPoint(x:0,y:3)
        let circle = try GeometryOperations.circumcircle(a,b,c)
        XCTAssertEqual(circle.center,GeometryPoint(x:2,y:1.5))
        XCTAssertEqual(circle.radius,2.5,accuracy:1e-12)
        XCTAssertEqual(try GeometryMeasurements.area([a,b,c]),6,accuracy:1e-12)
        XCTAssertEqual(try GeometryMeasurements.perimeter([a,b,c]),12,accuracy:1e-12)
        XCTAssertEqual(try GeometryMeasurements.angle(b,vertex:a,c),Double.pi/2,accuracy:1e-12)
        XCTAssertEqual(try GeometryMeasurements.directedAngle(c,vertex:a,b),3*Double.pi/2,accuracy:1e-12)
        XCTAssertThrowsError(try GeometryOperations.circumcircle(a,b,GeometryPoint(x:8,y:0)))
    }
    func testGliderProjectionPreservesConstraint() throws {
        var document = GeometryDocument(nodes:[point("O",0,0),GeometryNode(id:"C",construction:.circleRadius(center:"O",radius:2)),GeometryNode(id:"G",construction:.pointOnCircle(circle:"C",angle:0))])
        try document.movePoint(id:"G",to:GeometryPoint(x:5,y:5))
        guard case .point(let p)? = try document.evaluate()["G"] else { return XCTFail("Missing glider") }
        XCTAssertEqual(p.length,2,accuracy:1e-12)
        XCTAssertEqual(p.x,p.y,accuracy:1e-12)
    }
    func testConicParameterizationAndTransform() throws {
        let ellipse = GeometryConic.ellipse(center:GeometryPoint(x:2,y:-1),semiMajor:3,semiMinor:2,rotation:0.6)
        for t in stride(from:0.0,through:6.0,by:0.2) { XCTAssertEqual(ellipse.value(at:try ellipse.point(at:t)),0,accuracy:1e-12) }
        let transform = SimilarityTransform(m11:0,m12:-2,m21:2,m22:0,tx:3,ty:4)
        guard case .conic(let transformed) = try GeometryOperations.transform(.conic(ellipse),by:transform) else { return XCTFail("Expected conic") }
        for t in [0.0,0.5,1,2] { XCTAssertEqual(transformed.value(at:transform.apply(try ellipse.point(at:t))),0,accuracy:1e-10) }
        let intersections = try GeometryOperations.intersections(.line(GeometryLine(a:0,b:1,c:0)),.conic(.ellipse(center:GeometryPoint(x:0,y:0),semiMajor:2,semiMinor:1,rotation:0)))
        XCTAssertEqual(intersections,[GeometryPoint(x:-2,y:0),GeometryPoint(x:2,y:0)])
    }
    func testSimultaneousConstraintsAndInconsistentConstraints() throws {
        let document = GeometryDocument(nodes:[point("A",0,0),point("B",3,1)],constraints:[.fixedPoint(point:"A",position:GeometryPoint(x:0,y:0)),.distance(first:"A",second:"B",value:2),.horizontal("A","B")])
        let solution = try document.solvingConstraints()
        XCTAssertTrue(solution.converged)
        XCTAssertLessThan(solution.residuals.map(abs).max()!,1e-8)
        guard case .point(let b)? = try solution.document.evaluate()["B"] else { return XCTFail("Missing B") }
        XCTAssertEqual(b.x,2,accuracy:1e-7);XCTAssertEqual(b.y,0,accuracy:1e-7)
        let inconsistent = GeometryDocument(nodes:[point("A",0,0)],constraints:[.fixedPoint(point:"A",position:GeometryPoint(x:0,y:0)),.fixedPoint(point:"A",position:GeometryPoint(x:1,y:0))])
        XCTAssertFalse(try inconsistent.solvingConstraints().converged)
    }
    func testArcAndReflectionOrientation() throws {
        let arc = try GeometryArc(center:GeometryPoint(x:0,y:0),radius:2,startAngle:0,sweepAngle:Double.pi/2)
        XCTAssertEqual(arc.length,Double.pi,accuracy:1e-12)
        let reflection = SimilarityTransform(m11:1,m12:0,m21:0,m22:-1,tx:0,ty:0)
        guard case .arc(let reflected) = try GeometryOperations.transform(.arc(arc),by:reflection) else { return XCTFail("Expected arc") }
        XCTAssertEqual(reflected.sweepAngle,-Double.pi/2,accuracy:1e-12)
        XCTAssertEqual(reflected.point(at:1).y,-2,accuracy:1e-12)
    }
}
