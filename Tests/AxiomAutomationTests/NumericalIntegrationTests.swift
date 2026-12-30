import XCTest
import AxiomMath
@testable import AxiomAutomation

final class NumericalIntegrationTests: XCTestCase {
    let service = AutomationService()

    func testSharedGeneralEigenpairsThroughStructuredAPI() throws {
        let result = try service.execute(.init(operation: "matrix", arguments: ["op": .string("eigen"), "values": .array([.array([.number(0),.number(-1)]),.array([.number(1),.number(0)])])]))
        let roots = try XCTUnwrap(result["eigenvalues"].arrayValue)
        XCTAssertEqual(Set(roots.compactMap { $0["imaginary"].numberValue }), Set([1.0,-1.0]))
        XCTAssertLessThan(try XCTUnwrap(result["maximumResidual"].numberValue), 1e-10)
    }

    func testDistributionLocationScaleAndMassPolicyAreExplicit() throws {
        let shifted = try service.execute(.init(operation:"distribution",arguments:["name":.string("t"),"op":.string("cdf"),"df":.number(7),"shift":.number(5),"scale":.number(3),"x":.number(5)]))
        XCTAssertEqual(shifted.numberValue,0.5)
        var arguments: [String:JSONValue] = ["name":.string("binomial"),"op":.string("pdf"),"trials":.number(10),"probability":.number(0.5),"x":.number(5.2)]
        XCTAssertEqual(try XCTUnwrap(service.execute(.init(operation:"distribution",arguments:arguments)).numberValue),252.0/1024,accuracy:1e-12)
        arguments["op"] = .string("pmf")
        XCTAssertEqual(try service.execute(.init(operation:"distribution",arguments:arguments)).numberValue,0)
        let summary = try service.execute(.init(operation:"distribution",arguments:["name":.string("t"),"op":.string("summary"),"df":.number(1)]))
        XCTAssertEqual(summary["mean"],.null)
        XCTAssertEqual(summary["variance"],.null)
        XCTAssertFalse(try XCTUnwrap(summary["notes"].arrayValue).isEmpty)
    }

    func testExpressionBridgeUsesSameDistributionAndMatrixSemantics() throws {
        let normal = try service.execute(.init(operation:"evaluate",arguments:["expression":.string("normalcdf(0)")]))
        XCTAssertEqual(normal["text"].stringValue,"0.5")
        let shifted = try service.execute(.init(operation:"evaluate",arguments:["expression":.string("tcdf(5,7,5,3)")]))
        XCTAssertEqual(shifted["text"].stringValue,"0.5")
        let determinant = try service.execute(.init(operation:"evaluate",arguments:["expression":.string("det([[0,2,1],[1,1,0],[2,0,1]])")]))
        XCTAssertEqual(try determinant["value"].decode(MathValue.self).realValue, -4)
        let rows = try service.execute(.init(operation:"evaluate",arguments:["expression":.string("rows([[1,2],[3,4]])")]))
        let firstRow = try MathMatrix([[.integer(1), .integer(2)]])
        let secondRow = try MathMatrix([[.integer(3), .integer(4)]])
        XCTAssertEqual(try rows["value"].decode(MathValue.self), .list([.matrix(firstRow), .matrix(secondRow)]))
        let columns = try service.execute(.init(operation:"evaluate",arguments:["expression":.string("columns([[1,2],[3,4]])")]))
        let firstColumn = try MathMatrix([[.integer(1)], [.integer(3)]])
        let secondColumn = try MathMatrix([[.integer(2)], [.integer(4)]])
        XCTAssertEqual(try columns["value"].decode(MathValue.self), .list([.matrix(firstColumn), .matrix(secondColumn)]))
    }

    func testAgentDragPreservesGliderAndRejectsDerivedPoint() throws {
        let json = #"{"nodes":[{"id":"O","label":"","construction":{"freePoint":{"_0":{"x":0,"y":0}}}},{"id":"C","label":"","construction":{"circleRadius":{"center":"O","radius":2}}},{"id":"G","label":"","construction":{"pointOnCircle":{"circle":"C","angle":0}}},{"id":"M","label":"","construction":{"midpoint":{"_0":"O","_1":"G"}}}],"constraints":[]}"#
        let geometry = try JSONDecoder().decode(JSONValue.self,from:Data(json.utf8))
        let result = try service.execute(.init(operation:"geometry",arguments:["op":.string("move"),"geometry":geometry,"id":.string("G"),"x":.number(5),"y":.number(5)]))
        let nodes = try XCTUnwrap(result["nodes"].arrayValue)
        let glider = try XCTUnwrap(nodes.first { $0["id"].stringValue == "G" })
        XCTAssertEqual(try XCTUnwrap(glider["construction"]["pointOnCircle"]["angle"].numberValue),Double.pi/4,accuracy:1e-12)
        XCTAssertThrowsError(try service.execute(.init(operation:"geometry",arguments:["op":.string("move"),"geometry":geometry,"id":.string("M"),"x":.number(5),"y":.number(5)])))
    }
}
