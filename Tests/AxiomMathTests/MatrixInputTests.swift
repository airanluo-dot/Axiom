import Foundation
import XCTest
@testable import AxiomMath

private final class MatrixAxisCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [String] = []
    func append(_ name: String) { lock.lock(); defer { lock.unlock() }; calls.append(name) }
    var names: [String] { lock.lock(); defer { lock.unlock() }; return calls }
}

final class MatrixInputTests: XCTestCase {
    func testHashDimensionsConstructActualTypedCellsAndHonorCustomNames() throws {
        var engine = MathEngine()
        try engine.define(name: "matrix", parameters: ["values"], expression: "41")
        let shape = try XCTUnwrap(MatrixShortcut("#24"))
        XCTAssertEqual(shape.rows, 2)
        XCTAssertEqual(shape.columns, 4)
        for source in ["#24", "\\#24", shape.source] {
            let matrix = try engine.evaluate(source).requireMatrix()
            XCTAssertEqual(matrix, try MathMatrix.zeros(rows: 2, columns: 4))
            XCTAssertEqual(try engine.evaluate(source + "[2;4]"), .integer(0))
            XCTAssertEqual(try engine.evaluate(source + "[;]"), .matrix(matrix))
        }
        XCTAssertEqual(try engine.evaluate("matrix([[3]])"), .integer(41))
        XCTAssertEqual(try engine.evaluate("matrix", bindings: ["matrix": .integer(7)]), .integer(7))
        XCTAssertThrowsError(try engine.evaluate("matrix"))
        XCTAssertEqual(try engine.evaluate("2#32^T"), .matrix(try MathMatrix.zeros(rows: 2, columns: 3)))
    }

    func testIndexNotationUsesItsStandardOperationWithoutOverridingDirectCalls() throws {
        var engine = MathEngine()
        try engine.define(name: "matrixAt", parameters: ["m", "r", "c"], expression: "71")
        try engine.define(name: "matrixRows", parameters: ["m", "r"], expression: "72")
        try engine.define(name: "matrixColumns", parameters: ["m", "c"], expression: "73")
        engine.setVariable(name: "A", value: try engine.evaluate("matrix([[1,2],[3,4]])"))
        XCTAssertEqual(try engine.evaluate("A[2;1]"), .integer(3))
        XCTAssertEqual(try engine.evaluate("A[2;]"), try engine.evaluate("matrix([[3,4]])"))
        XCTAssertEqual(try engine.evaluate("A[;1]"), try engine.evaluate("matrix([[1],[3]])"))
        XCTAssertEqual(try engine.evaluate("matrixAt(A,2,1)"), .integer(71))
        XCTAssertEqual(try engine.evaluate("matrixRows(A,2)"), .integer(72))
        XCTAssertEqual(try engine.evaluate("matrixColumns(A,1)"), .integer(73))
    }

    func testBadShortcutsReportOriginalUTF8RangesAndRespectExpansionLimits() throws {
        let engine = MathEngine()
        for malformed in ["#", "#0", "#01", "#30", "#245", "#12.3", "#１２"] {
            XCTAssertNil(MatrixShortcut(malformed))
            XCTAssertThrowsError(try engine.parse("π + " + malformed)) { error in
                XCTAssertEqual((error as? MathError)?.code, "syntax_error", malformed)
                XCTAssertEqual((error as? MathError)?.sourceSpan?.start, 5)
            }
        }
        XCTAssertThrowsError(try engine.parse("π + #24 + @")) { error in
            XCTAssertEqual((error as? MathError)?.sourceSpan?.start, 11)
            XCTAssertEqual((error as? MathError)?.sourceSpan?.end, 12)
        }
        XCTAssertThrowsError(try MathParser.normalizedInput(String(repeating: "#99+", count: 1_235))) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
    }

    func testMatrixAxesUseEnclosingScopeOnceAndCellsRetainLexicalBindings() throws {
        let calls = MatrixAxisCalls()
        var engine = MathEngine()
        engine.registerFunction(name: "rowValues") { _ in
            calls.append("rows")
            return .list([.integer(1), .integer(2)])
        }
        engine.registerFunction(name: "columnValues") { _ in
            calls.append("columns")
            return .list([.integer(3), .integer(4)])
        }
        try engine.define(name: "f", parameters: ["t"], expression: "r+t")
        engine.setVariable(name: "r", value: .integer(10))
        let source = "f(c)+r for r=rowValues();c=columnValues()"
        XCTAssertEqual(try engine.evaluate(source), try engine.evaluate("matrix([[14,15],[15,16]])"))
        XCTAssertEqual(calls.names, ["rows", "columns"])
        XCTAssertEqual(try engine.evaluate("r"), .integer(10))
        XCTAssertEqual(try engine.evaluate("r+c for r=[1,2];c=[r,r+1]"), try engine.evaluate("matrix([[11,12],[12,13]])"))
        XCTAssertEqual(try engine.evaluate("r+c for r=[1,2],c=[3,4]"), .list([.integer(4), .integer(5), .integer(5), .integer(6)]))
    }

    func testBindingMetadataSurvivesSerializationAndSubstitution() throws {
        let engine = MathEngine()
        let expression = try engine.parse("a*b+u for a=L;b=M")
        XCTAssertEqual(expression.symbols, ["u", "L", "M"])
        let restored = try JSONDecoder().decode(MathExpression.self, from: JSONEncoder().encode(expression))
        XCTAssertEqual(restored, expression)
        XCTAssertEqual(try engine.parse(restored.description), expression)
        let substituted = engine.substitute(restored, bindings: [
            "a": .number(90), "b": .number(80), "u": .number(1),
            "L": .list([.number(2), .number(3)]), "M": .list([.number(4), .number(5)])
        ])
        XCTAssertTrue(substituted.symbols.isEmpty)
        XCTAssertEqual(try engine.evaluate(substituted), try engine.evaluate("matrix([[9,11],[13,16]])"))
    }

    func testNoCellsAreEvaluatedBeforeAxisChecksOrInUnselectedBranches() throws {
        let engine = MathEngine()
        for (source, code) in [
            ("1/0 for θ=[1];theta=[2]", "domain_error"),
            ("1/0 for i=[];j=[2]", "dimension_mismatch"),
            ("1/0 for i=[1];j=[]", "dimension_mismatch"),
            ("1/0 for i=[1];j=[1...1025]", "resource_limit"),
            ("1/0 for i=[1...500];j=[1...500]", "resource_limit"),
            ("1/(i-j) for i=[1];j=[1]", "division_by_zero"),
            ("a+b for a=[1];b=[2];c=[3]", "syntax_error"),
            ("a+b for a=[1],b=[2];c=[3]", "syntax_error")
        ] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, code, source)
            }
        }
        XCTAssertEqual(try engine.evaluate("if(false,1/0 for i=[1];j=[1],7)"), .integer(7))
        XCTAssertEqual(try engine.evaluate("if([false,false],1/0 for i=[1];j=[1],7)"), .list([.integer(7), .integer(7)]))
        XCTAssertEqual(try engine.evaluate("if(i=j,0,1/(i-j)) for i=[1,2];j=[1,2]"),
                       try engine.evaluate("matrix([[0,-1],[1,0]])"))
    }

    func testComponentPlanConsumesTheMatrixAsOneValueAndKeepsOnlyFreeCoordinates() throws {
        let engine = MathEngine()
        let source = "det(r*x+c for r=[1,2];c=[1,2])"
        let plan = try engine.componentPlan(source, independentVariables: ["x", "r", "c"])
        XCTAssertFalse(plan.isList)
        XCTAssertEqual(plan.components.count, 1)
        XCTAssertEqual(plan.independentSymbols, ["x"])
        let session = try plan.makeSession()
        for value in [-3, 0, 7] {
            let x = MathValue.integer(Int64(value))
            let result = try session.evaluate(path: .init(), bindings: ["x": x])
            XCTAssertEqual(result, .integer(-Int64(value)))
            XCTAssertEqual(result, try engine.evaluate(source, bindings: ["x": x]))
        }
        let scalar = try engine.componentPlan("(a+b for a=[1];b=[2])[1;1]", independentVariables: [])
        XCTAssertFalse(scalar.isList)
        XCTAssertEqual(try scalar.makeSession().evaluate(path: .init()), .integer(3))
    }
}
