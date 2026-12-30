import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class MatrixExpressionTests: XCTestCase {
    func testSourceMatrixToolsPreserveFractionsAndTheirArithmeticLabel() throws {
        let service = AutomationService()
        let output = try service.execute(.init(operation: "matrix", arguments: ["expression": .string("matrix([[1/3,0],[0,2/5]])"), "op": .string("inverse")]))
        let expected = try MathMatrix([[.integer(3), .integer(0)], [.integer(0), .exact(Rational(5, 2))]])
        XCTAssertEqual(try output["value"].decode(MathValue.self), .matrix(expected))
        XCTAssertEqual(output["arithmetic"], .string("exact-rational"))
        let approximate = WorkspaceDocument(variables: ["a": 2])
        let rank = try service.execute(.init(operation: "matrix", arguments: ["expression": .string("matrix([[a,0],[0,a]])"), "document": .from(approximate), "op": .string("rank")]))
        XCTAssertEqual(rank["exact"], .bool(false))
        XCTAssertEqual(rank["arithmetic"], .string("binary64-real-or-complex"))
    }

    func testExactLinearSystemsDistinguishUniqueInfiniteAndInconsistent() throws {
        let service = AutomationService()
        func solve(_ matrix: String, _ rhs: String) throws -> JSONValue {
            try service.execute(.init(operation: "matrix", arguments: ["expression": .string(matrix), "rhsExpression": .string(rhs), "op": .string("solve")]))
        }
        let unique = try solve("matrix([[1,1],[1,-1]])", "[1/3,1/5]")
        let expected: MathValue = .list([.exact(try Rational(4, 15)), .exact(try Rational(1, 15))])
        XCTAssertEqual(unique["status"], .string("unique"))
        XCTAssertEqual(try unique["particularSolution"].decode(MathValue.self), expected)
        let infinite = try solve("matrix([[1,1],[2,2]])", "[1,2]")
        XCTAssertEqual(infinite["status"], .string("infinite"))
        XCTAssertEqual(try infinite["nullspaceBasis"].decode([[MathValue]].self), [[.integer(-1), .integer(1)]])
        let none = try solve("matrix([[1,1],[2,2]])", "[1,3]")
        XCTAssertEqual(none["status"], .string("none"))
        XCTAssertEqual(none["particularSolution"], .null)
    }

    func testMathMLAndLaTeXMatrixRoundtripKeepsMatrixSemantics() throws {
        let engine = try AutomationService().engine([:])
        let source = "matrix([[1/3,2],[3,4]])"
        let expression = try engine.parse(source), expected = try engine.evaluate(expression)
        let mathML = MathMarkup.mathML(expression)
        XCTAssertTrue(mathML.contains("<matrix>"))
        XCTAssertEqual(try engine.evaluate(MathMarkup.parseMathML(mathML)), expected)
        XCTAssertEqual(try engine.evaluate(MathMarkup.latex(expression)), expected)
        let presentation = "<math><mfenced open=\"[\" close=\"]\"><mtable><mtr><mtd><mn>1</mn></mtd><mtd><mn>2</mn></mtd></mtr></mtable></mfenced></math>"
        XCTAssertNotNil(try engine.evaluate(MathMarkup.parseMathML(presentation)).matrixValue)
        let nestedList = try engine.parse("[[1,2],[3,4]]")
        XCTAssertNil(try engine.evaluate(MathMarkup.parseMathML(MathMarkup.mathML(nestedList))).matrixValue)
    }

    func testProfessionalPrecisionRetainsTypedMatricesAndLazyScalarDependencies() throws {
        let matrix = MathBlock(kind: .expression, source: "A=matrix([[a,0],[0,2/5]])")
        let inverse = MathBlock(kind: .expression, source: "inverse(A)")
        let determinant = MathBlock(kind: .expression, source: "det(A)")
        let large = MathBlock(kind: .expression, source: "b=exp(1000)")
        let fraction = MathBlock(kind: .expression, source: "a=1/3")
        var document = WorkspaceDocument(blocks: [matrix, inverse, determinant, large, fraction])
        document.mode = .professional; document.settings.precision = 30
        let result = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertTrue(result.results[matrix.id]?.value?.matrixValue?.isExact == true)
        XCTAssertEqual(result.results[inverse.id]?.value, try MathEngine().evaluate("matrix([[3,0],[0,5/2]])"))
        XCTAssertEqual(result.results[determinant.id]?.value, .exact(try Rational(2, 15)))
        XCTAssertNil(result.results[large.id]?.error)
        XCTAssertTrue(result.results[large.id]?.text.hasPrefix("197007111401704699") == true)
        XCTAssertNil(result.results[fraction.id]?.error)
        let exportedValue = try AutomationService().execute(.init(operation: "evaluate", arguments: ["document": .from(document), "expression": .string("inverse(A)"), "digits": .number(30)]))
        XCTAssertEqual(exportedValue["arithmetic"], .string("exact-rational"))
        XCTAssertEqual(try exportedValue["value"].decode(MathValue.self), result.results[inverse.id]?.value)
    }
}
