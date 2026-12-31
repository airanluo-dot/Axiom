import XCTest
import AxiomMath
import AxiomDocument
import AxiomNumerics
@testable import AxiomAutomation

final class MatrixBridgeTests: XCTestCase {
    private func engine() -> MathEngine {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    private func exactMatrix(_ values: [[Int64]]) throws -> MathValue {
        let rows: [[MathValue]] = values.map { $0.map(MathValue.integer) }
        return .matrix(try MathMatrix(rows))
    }

    func testInstallingBackendPreservesExactDeterminantAndInverse() throws {
        let engine = engine()
        // Both rows round to the same binary64 row. Exact arithmetic must still
        // recover (n+1)(n-1)-n*n = -1 for n = 10^20.
        let determinant = try engine.evaluate("det([[100000000000000000001,100000000000000000000],[100000000000000000000,99999999999999999999]])")
        XCTAssertEqual(determinant, .integer(-1))

        let positive = MathValue.exact(try Rational(2, 3))
        let negative = MathValue.exact(try Rational(-1, 3))
        let expected = try MathMatrix([[positive, negative], [negative, positive]])
        let inverse = try engine.evaluate("inverse(matrix([[2,1],[1,2]]))")
        XCTAssertEqual(inverse, .matrix(expected))
        XCTAssertTrue(try inverse.requireMatrix().isExact)
        XCTAssertEqual(try engine.evaluate("trace(matrix([[1/3,0],[0,2/3]]))"), .integer(1))
    }

    func testDocumentAndAgentEvaluationShareTypedMatrixMultiplication() throws {
        let definition = MathBlock(source: "A=matrix([[1,2],[3,4]])")
        let product = MathBlock(source: "A*A")
        let document = WorkspaceDocument(blocks: [definition, product])
        let expected = try exactMatrix([[7, 10], [15, 22]])
        let evaluated = WorkspaceEvaluator.evaluate(document)
        XCTAssertTrue(evaluated.diagnostics.isEmpty)
        let block = try XCTUnwrap(evaluated.results[product.id])
        XCTAssertNil(block.error)
        XCTAssertEqual(block.value, expected)

        let documentJSON = try JSONValue.from(document)
        let response = try AutomationService().execute(.init(operation: "evaluate", arguments: ["document": documentJSON, "expression": .string("A^2")]))
        XCTAssertEqual(try response["value"].decode(MathValue.self), expected)
        XCTAssertEqual(response["exact"], .bool(true))

        let nested = try engine().evaluate("[[1,2],[3,4]]^2")
        let expectedList: MathValue = .list([.list([.integer(1), .integer(4)]), .list([.integer(9), .integer(16)])])
        XCTAssertEqual(nested, expectedList)
        XCTAssertNil(nested.matrixValue)
    }

    func testApproximateBackendKeepsScaledRowsAndTypedOutput() throws {
        var engine = engine()
        let matrix = try MathMatrix([[.real(1e20), .real(0)], [.real(0), .real(2)]])
        engine.setVariable(name: "A", value: .matrix(matrix))
        let inverse = try engine.evaluate("inverse(A)").requireMatrix()
        XCTAssertFalse(inverse.isExact)
        XCTAssertEqual(try inverse[0, 0].requireReal(), 1e-20, accuracy: 1e-32)
        XCTAssertEqual(try inverse[1, 1].requireReal(), 0.5, accuracy: 1e-15)
        XCTAssertEqual(try engine.evaluate("rank(A)"), .integer(2))
        let rref = try engine.evaluate("rref(A)").requireMatrix()
        XCTAssertEqual(rref.values, [[.real(1), .real(0)], [.real(0), .real(1)]])
        XCTAssertEqual(try engine.evaluate("det(A)").requireReal(), 2e20, accuracy: 1e8)
    }

    func testComplexEigenvectorsAreTypedColumnsPairedWithEigenvalues() throws {
        let engine = engine()
        let roots = try engine.evaluate("eigenvalues(matrix([[0,-1],[1,0]]))").requireList()
        let vectors = try engine.evaluate("eigenvectors(matrix([[0,-1],[1,0]]))").requireList()
        XCTAssertEqual(roots.count, 2)
        XCTAssertEqual(vectors.count, 2)
        XCTAssertEqual(Set(roots.compactMap { $0.complexValue?.imaginary }), Set([-1.0, 1.0]))
        for (root, vector) in zip(roots, vectors) {
            let lambda = try XCTUnwrap(root.complexValue)
            let column = try vector.requireMatrix()
            XCTAssertEqual(column.rowCount, 2)
            XCTAssertEqual(column.columnCount, 1)
            guard column.rowCount == 2, column.columnCount == 1 else { continue }
            let first = try XCTUnwrap(column[0, 0].complexValue)
            let second = try XCTUnwrap(column[1, 0].complexValue)
            // The independent analytic equations for A=[0,-1;1,0] are
            // -v₂=λv₁ and v₁=λv₂; checking norm also excludes the zero vector.
            let firstResidual = (-second) - lambda * first
            let secondResidual = first - lambda * second
            XCTAssertLessThan(firstResidual.magnitude, 1e-12)
            XCTAssertLessThan(secondResidual.magnitude, 1e-12)
            XCTAssertEqual(hypot(first.magnitude, second.magnitude), 1, accuracy: 1e-12)
        }
    }

    func testApproximateNullspaceReturnsIndependentColumnBasis() throws {
        var engine = engine()
        let matrix = try MathMatrix([[.real(1), .real(2), .real(3)], [.real(2), .real(4), .real(6)]])
        engine.setVariable(name: "A", value: .matrix(matrix))
        let result = try engine.evaluate("nullspace(A)").requireList()
        XCTAssertEqual(result.count, 2)
        var vectors: [[Double]] = []
        for entry in result {
            let column = try entry.requireMatrix()
            XCTAssertEqual(column.rowCount, 3)
            XCTAssertEqual(column.columnCount, 1)
            guard column.rowCount == 3, column.columnCount == 1 else { continue }
            let vector = try column.values.map { try $0[0].requireReal() }
            let residual = vector[0] + 2 * vector[1] + 3 * vector[2]
            XCTAssertEqual(residual, 0, accuracy: 1e-12)
            vectors.append(vector)
        }
        guard vectors.count == 2 else { return XCTFail("Expected two column basis vectors") }
        let freeCoordinatesDeterminant = vectors[0][1] * vectors[1][2] - vectors[0][2] * vectors[1][1]
        XCTAssertGreaterThan(abs(freeCoordinatesDeterminant), 1e-12)
        XCTAssertEqual(try engine.evaluate("nullspace(identity(2))"), .list([]))
    }

    func testComplexInverseKeepsImaginaryPartsAndUnimplementedEigenStillRejects() throws {
        let engine = engine()
        // Retain the original complex inverse input; the new implemented
        // capability must return -i instead of the old unsupported error.
        let inverse = try engine.evaluate("inverse(matrix([[i,0],[0,1]]))").requireMatrix()
        let first = try XCTUnwrap(inverse[0, 0].complexValue)
        XCTAssertEqual(first.real, 0)
        XCTAssertEqual(first.imaginary, -1)
        XCTAssertEqual(try inverse[1, 1].requireReal(), 1)
        XCTAssertFalse(inverse.isExact)
        XCTAssertEqual(inverse[0, 1].complexValue, ComplexNumber(real: 0))
        XCTAssertEqual(inverse[1, 0].complexValue, ComplexNumber(real: 0))
        for operation in ["eigenvalues", "eigenvectors"] {
            XCTAssertThrowsError(try engine.evaluate("\(operation)(matrix([[i,0],[0,1]]))")) { error in
                guard case MathError.unsupported = error else {
                    return XCTFail("Expected the retained complex-eigen backend limitation, received \(error)")
                }
            }
        }
        let real = try MathMatrix([[.real(1)]])
        for tolerance in [0.0, -1.0, Double.nan, Double.infinity, 1.0] {
            XCTAssertThrowsError(try engine.matrixOperation(.inverse, matrix: real, tolerance: tolerance))
        }
    }

    func testNativeSVDAndPseudoinverseReturnTypedResults() throws {
        let engine = engine()
        #if canImport(Accelerate)
        let singular = try engine.evaluate("singularvalues(matrix([[3,0],[0,0],[0,4]]))").requireList()
        XCTAssertEqual(singular.count, 2)
        guard singular.count == 2 else { return }
        XCTAssertEqual(try singular[0].requireReal(), 4, accuracy: 1e-12)
        XCTAssertEqual(try singular[1].requireReal(), 3, accuracy: 1e-12)
        let inverse = try engine.evaluate("pseudoinverse(matrix([[3,0],[0,0],[0,4]]))").requireMatrix()
        XCTAssertEqual(inverse.rowCount, 2)
        XCTAssertEqual(inverse.columnCount, 3)
        guard inverse.rowCount == 2, inverse.columnCount == 3 else { return }
        let expected: [[Double]] = [[1.0 / 3, 0, 0], [0, 0, 0.25]]
        for row in 0..<2 {
            for column in 0..<3 {
                XCTAssertEqual(try inverse[row, column].requireReal(), expected[row][column], accuracy: 1e-12)
            }
        }
        #else
        XCTAssertThrowsError(try engine.evaluate("pseudoinverse(matrix([[3,0],[0,0],[0,4]]))")) { error in
            guard case NumericsError.unsupported = error else { return XCTFail("Expected a native-backend requirement, received \(error)") }
        }
        #endif
    }
}
