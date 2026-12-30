import XCTest
@testable import AxiomMath

final class ExactMatrixTests: XCTestCase {
    func testExplicitMatrixMultiplicationAndListBoundary() throws {
        let engine = MathEngine()
        let matrix = try engine.evaluate("matrix([[1,2],[3,4]])^2")
        XCTAssertEqual(matrix.description, "matrix([[7, 10], [15, 22]])")
        XCTAssertTrue(matrix.isExact)
        XCTAssertEqual(try engine.evaluate("[[1,2],[3,4]]^2").description, "[[1, 4], [9, 16]]")
        XCTAssertEqual(try engine.evaluate("matmul([[1,2,3],[4,5,6]],[[1,0],[0,1],[1,1]])").description, "matrix([[4, 5], [10, 11]])")
        XCTAssertEqual(try engine.evaluate("matadd([[1,2]],[[3,4]])").description, "matrix([[4, 6]])")
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,2]])*matrix([[1,2]])"))
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,2]])+1"))
    }

    func testExactInversePowersAndDeterminant() throws {
        var engine = MathEngine()
        let a = try engine.evaluate("matrix([[1,2],[3,4]])")
        engine.setVariable(name: "A", value: a)
        XCTAssertEqual(try engine.evaluate("A^-1").description, "matrix([[-2, 1], [3/2, -1/2]])")
        XCTAssertEqual(try engine.evaluate("A^-2").description, "matrix([[11/2, -5/2], [-15/4, 7/4]])")
        XCTAssertEqual(try engine.evaluate("A*A^-1=identity(2)"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("A^0=identity(2)"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("det(A)").description, "-2")
        XCTAssertEqual(try engine.evaluate("trace(A)").description, "5")
        XCTAssertEqual(try engine.evaluate("A/2").description, "matrix([[1/2, 1], [3/2, 2]])")
        XCTAssertThrowsError(try engine.evaluate("A^(1/2)"))
        XCTAssertThrowsError(try engine.evaluate("inverse([[1,2],[2,4]])"))
        XCTAssertThrowsError(try engine.evaluate("matrix([[1,2]])^0"))
    }

    func testExactEliminationDoesNotDiscardTinyNonzeroPivots() throws {
        let engine = MathEngine()
        let determinant = try engine.evaluate("det([[1,1],[1,1+1e-100]])")
        XCTAssertEqual(determinant, .exact(try Rational(decimal: "1e-100")))
        XCTAssertEqual(try engine.evaluate("rank([[1,1],[1,1+1e-100]])").description, "2")
        XCTAssertEqual(try engine.evaluate("rref([[1,1],[1,1+1e-100]])=identity(2)"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("matrix([[1,1],[1,1+1e-100]])*inverse([[1,1],[1,1+1e-100]])=identity(2)"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("det([[0,1],[1,0]])").description, "-1")
    }

    func testRowReductionAndNullspaceRetainExactFractions() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("rref([[1,2,3],[2,4,6]])").description, "matrix([[1, 2, 3], [0, 0, 0]])")
        XCTAssertEqual(try engine.evaluate("rank([[1,2,3],[2,4,6]])").description, "1")
        let basis = try engine.evaluate("nullspace([[1,2,3],[2,4,6]])").requireList()
        XCTAssertEqual(basis.count, 2)
        XCTAssertTrue(basis.allSatisfy(\.isExact))
        let a = try engine.evaluate("matrix([[1,2,3],[2,4,6]])").requireMatrix()
        for vector in basis {
            let product = try a.multiplied(by: vector.requireMatrix())
            XCTAssertEqual(product.description, "matrix([[0], [0]])")
        }
        XCTAssertEqual(try engine.evaluate("nullspace(identity(2))"), .list([]))
    }

    func testMatrixIndexingTransposeAndTypedRowsColumns() throws {
        var engine = MathEngine()
        engine.setVariable(name: "A", value: try engine.evaluate("matrix([[1,2],[3,4]])"))
        XCTAssertEqual(try engine.evaluate("A^T").description, "matrix([[1, 3], [2, 4]])")
        XCTAssertEqual(try engine.evaluate("A[2;1]").description, "3")
        XCTAssertEqual(try engine.evaluate("A[1;]").description, "matrix([[1, 2]])")
        XCTAssertEqual(try engine.evaluate("A[;2]").description, "matrix([[2], [4]])")
        XCTAssertEqual(try engine.evaluate("A[[2,1];[2,1]]").description, "matrix([[4, 3], [2, 1]])")
        XCTAssertEqual(try engine.evaluate("A[1,2;2]").description, "matrix([[2], [4]])")
        XCTAssertEqual(try engine.evaluate("rows(A)[1]").description, "matrix([[1, 2]])")
        XCTAssertEqual(try engine.evaluate("columns(A)[2]").description, "matrix([[2], [4]])")
        XCTAssertEqual(try engine.evaluate("[10,20,30][1,3]").description, "[10, 30]")
        XCTAssertThrowsError(try engine.evaluate("A[0;1]"))
        XCTAssertThrowsError(try engine.evaluate("A[1;3]"))
    }

    func testBlockMatricesAndMatrixAggregates() throws {
        var engine = MathEngine()
        let block = try engine.evaluate("matrix([[identity(2),zeros(2,1)],[zeros(1,2),matrix([[3]])]])")
        XCTAssertEqual(block.description, "matrix([[1, 0, 0], [0, 1, 0], [0, 0, 3]])")
        engine.setVariable(name: "A", value: try engine.evaluate("matrix([[1,2],[3,4]])"))
        XCTAssertEqual(try engine.evaluate("sum(A,k,1,3)=3*A"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("product(A,k,1,3)=A^3"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("mean(A,3*A)=2*A"), .boolean(true))
        XCTAssertEqual(try engine.evaluate("total([A,A])=2*A"), .boolean(true))
        XCTAssertThrowsError(try engine.evaluate("matrix([[identity(2),1]])"))
    }

    func testComplexMatrixBasicOperationsAndExplicitNumericalBackendBoundary() throws {
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate("matrix([[i,1],[0,-i]])^2=-identity(2)"), .boolean(true))
        XCTAssertThrowsError(try engine.evaluate("inverse(matrix([[sqrt(2)]]))")) { error in
            guard let mathError = error as? MathError, case .unsupported = mathError else { return XCTFail("Approximate inverse requires an installed numerical backend") }
        }
    }

    func testMatrixCodableValidatesShapeAndScalarTypes() throws {
        let value = try MathEngine().evaluate("matrix([[1/3,2],[3,4]])")
        let encoded = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(MathValue.self, from: encoded), value)
        let invalidScalar: [String: [[MathValue]]] = ["values": [[.boolean(true)]]]
        XCTAssertThrowsError(try JSONDecoder().decode(MathMatrix.self, from: JSONEncoder().encode(invalidScalar)))
        let invalidShape: [String: [[MathValue]]] = ["values": [[.integer(1)], [.integer(2), .integer(3)]]]
        XCTAssertThrowsError(try JSONDecoder().decode(MathMatrix.self, from: JSONEncoder().encode(invalidShape)))
        XCTAssertThrowsError(try MathMatrix([]))
        XCTAssertThrowsError(try MathMatrix([[.real(.infinity)]]))
    }
}
