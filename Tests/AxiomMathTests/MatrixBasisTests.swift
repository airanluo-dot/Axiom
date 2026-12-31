import XCTest
@testable import AxiomMath

final class MatrixBasisTests: XCTestCase {
    func testFourFundamentalSpacesUseOriginalColumnsAndReducedRows() throws {
        let engine = MathEngine()
        let source = "matrix([[0,1,2,-1],[0,2,4,-2],[1,0,3,5]])"
        let a = try engine.evaluate(source).requireMatrix()
        let rows = try a.rowSpaceExactly()
        let columns = try a.columnSpaceExactly()
        XCTAssertEqual(rows, try a.reducedRowEchelonExactly().matrix.rows().prefix(2).map { $0 })
        XCTAssertEqual(columns, try a.columns().prefix(2).map { $0 })
        XCTAssertNotEqual(columns, try a.reducedRowEchelonExactly().matrix.columns().prefix(2).map { $0 })
        XCTAssertEqual(try engine.evaluate("rowspace(\(source))"), .list(rows.map(MathValue.matrix)))
        XCTAssertEqual(try engine.evaluate("columnspace(\(source))"), .list(columns.map(MathValue.matrix)))
        let kernel = try engine.evaluate("nullspace(\(source))").requireList()
        let left = try engine.evaluate("leftnullspace(\(source))").requireList()
        XCTAssertEqual(kernel.count + rows.count, a.columnCount)
        XCTAssertEqual(left.count + columns.count, a.rowCount)
        for vector in kernel {
            XCTAssertEqual(try a.multiplied(by: vector.requireMatrix()), try MathMatrix.zeros(rows: a.rowCount, columns: 1))
        }
        for vector in left {
            XCTAssertEqual(try a.transposed().multiplied(by: vector.requireMatrix()), try MathMatrix.zeros(rows: a.columnCount, columns: 1))
        }
        XCTAssertEqual(try engine.evaluate("rowspace(zeros(2,3))"), .list([]))
        XCTAssertEqual(try engine.evaluate("leftnullspace(identity(2))"), .list([]))
    }

    func testRationalPivotSurvivesInOriginalColumnAndLinearCombinations() throws {
        let engine = MathEngine()
        let source = "matrix([[1,1,2],[1,1+10^-100,2]])"
        XCTAssertEqual(try engine.evaluate("columnspace(\(source))"), try engine.evaluate("columns(\(source)[;1,2])"))
        XCTAssertEqual(try engine.evaluate("rowspace(\(source))"), try engine.evaluate("rows([[1,0,2],[0,1,0]])"))
        XCTAssertEqual(try engine.evaluate("nullspace(\(source))"), try engine.evaluate("[matrix([[-2],[0],[1]])]"))
    }

    func testSelectionChecksTheResultShapeBeforeTakingCartesianProducts() throws {
        let engine = MathEngine()
        let repeated = try engine.evaluate("identity(1)[repeat(1,1024);1]").requireMatrix()
        XCTAssertEqual(repeated.rowCount, 1024)
        XCTAssertEqual(repeated.columnCount, 1)
        for expression in ["identity(1)[repeat(1,1025);1]", "identity(1)[1;repeat(1,1025)]"] {
            XCTAssertThrowsError(try engine.evaluate(expression)) { error in
                guard case MathError.resourceLimit = error else { return XCTFail("Expected selection dimension limit") }
            }
        }
    }

    func testMixedDotProductsKeepRationalInputsAndApproximateProvenance() throws {
        let a = try MathMatrix([[.exact(try Rational(decimal: "100000000000000000003")), .real(-1e20)]])
        let b = try MathMatrix([[.real(1)], [.integer(1)]])
        XCTAssertEqual(try a.multiplied(by: b)[0, 0], .real(3))
        let m = try MathMatrix([[.real(1e308), .real(-1e308), .integer(3)]])
        let n = try MathMatrix([[.integer(2)], [.integer(2)], [.integer(1)]])
        XCTAssertEqual(try m.multiplied(by: n)[0, 0], .real(3))
        let exact = try MathEngine().evaluate("matrix([[10^400,1,-10^400]])*matrix([[1],[1],[1]])")
        XCTAssertEqual(exact, try MathEngine().evaluate("identity(1)"))
        XCTAssertTrue(exact.isExact)
    }
}
