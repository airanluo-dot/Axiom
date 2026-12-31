import XCTest
import AxiomMath
import AxiomNumerics
@testable import AxiomAutomation

final class ComplexMatrixInverseTests: XCTestCase {
    private func engine() -> MathEngine {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    private func assertMatrix(_ value: MathValue, _ real: [[Double]], _ imaginary: [[Double]],
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let matrix = try value.requireMatrix()
        XCTAssertEqual(matrix.rowCount, real.count, file: file, line: line)
        XCTAssertEqual(matrix.columnCount, real[0].count, file: file, line: line)
        guard matrix.rowCount == real.count, matrix.columnCount == real[0].count else { return }
        for row in real.indices {
            for column in real[row].indices {
                let number = try XCTUnwrap(matrix[row, column].complexValue, file: file, line: line)
                XCTAssertEqual(number.real, real[row][column], file: file, line: line)
                XCTAssertEqual(number.imaginary, imaginary[row][column], file: file, line: line)
            }
        }
    }

    func testScalarAndComplexDiagonalInverses() throws {
        let engine = engine()
        try assertMatrix(engine.evaluate("inverse(matrix([[1+i]]))"), [[0.5]], [[-0.5]])
        try assertMatrix(engine.evaluate("inverse(matrix([[i,0],[0,1]]))"),
                         [[0, 0], [0, 1]], [[-1, 0], [0, 0]])
    }

    func testNondiagonalAndDenseGaussianRationalInverses() throws {
        let engine = engine()
        try assertMatrix(engine.evaluate("inverse(matrix([[1,i],[i,1]]))"),
                         [[0.5, 0], [0, 0.5]], [[0, -0.5], [-0.5, 0]])
        // det(A)=4+2i; the adjugate divided by that scalar gives these cells.
        try assertMatrix(engine.evaluate("inverse(matrix([[1+i,2,0],[0,1-i,1],[i,0,2]]))"),
                         [[0.2, -0.8, 0.4], [0.1, 0.6, -0.3], [-0.3, 0.2, 0.4]],
                         [[-0.6, 0.4, -0.2], [0.2, 0.2, -0.1], [-0.1, 0.4, -0.2]])
    }

    func testExactRealCellsAreNotProjectedBeforeComplexInversion() throws {
        // det(A)=11/9. The real cells stay 1/3 and 2/3 before inversion.
        let inverse = try engine().evaluate("inverse(matrix([[1/3,i],[i,2/3]]))")
        try assertMatrix(inverse, [[6.0/11, 0], [0, 3.0/11]], [[0, -9.0/11], [-9.0/11, 0]])
        XCTAssertFalse(try inverse.requireMatrix().isExact)
    }

    func testStructuredOperationPowersAndUserFunctionsShareTheInverse() throws {
        let service = AutomationService()
        let definitions: JSONValue = .array([.object([
            "name": .string("inverse"), "parameters": .array([.string("M")]), "expression": .string("99")
        ])])
        let source = "matrix([[1,i],[i,1]])"
        let standard = try service.execute(.init(operation: "matrix", arguments: [
            "expression": .string(source), "op": .string("inverse"), "functions": definitions
        ]))
        XCTAssertEqual(standard["exact"], .bool(false))
        XCTAssertEqual(standard["arithmetic"], .string("binary64-real-or-complex"))
        try assertMatrix(standard["value"].decode(MathValue.self), [[0.5, 0], [0, 0.5]], [[0, -0.5], [-0.5, 0]])
        let custom = try service.execute(.init(operation: "evaluate", arguments: [
            "expression": .string("inverse(\(source))"), "functions": definitions
        ]))
        XCTAssertEqual(try custom["value"].decode(MathValue.self), .integer(99))
        try assertMatrix(engine().evaluate("\(source)^(-2)"), [[0, 0], [0, 0]], [[0, -0.5], [-0.5, 0]])
    }

    func testUnselectedSingularBranchIsNotEvaluated() throws {
        try assertMatrix(engine().evaluate(
            "if(1=1,inverse(matrix([[1,i],[i,1]])),inverse(matrix([[1,i],[i,-1]])))"),
            [[0.5, 0], [0, 0.5]], [[0, -0.5], [-0.5, 0]])
    }

    func testSingularDimensionsAndRepresentabilityHaveDistinctErrors() throws {
        let engine = engine()
        let cases = [
            ("inverse(matrix([[1,i],[i,-1]]))", "domain_error"),
            ("inverse(matrix([[1,i,0],[0,1,i]]))", "dimension_mismatch"),
            ("inverse(matrix([[complex(0,1e-320)]]))", "unsupported_operation"),
            ("inverse(matrix([[complex(1e308,1)]]))", "unsupported_operation")
        ]
        for (source, code) in cases {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                XCTAssertEqual((error as? MathError)?.code, code)
            }
        }
    }

    func testExtremeFiniteComponentsAndSmallestNonzeroComponent() throws {
        let engine = engine()
        try assertMatrix(engine.evaluate("inverse(matrix([[complex(1e308,1e308)]]))"), [[5e-309]], [[-5e-309]])
        try assertMatrix(engine.evaluate("inverse(matrix([[complex(1e-308,1e-308)]]))"), [[5e307]], [[-5e307]])
        var bound = engine
        bound.setVariable(name: "tiny", value: .real(Double.leastNonzeroMagnitude))
        try assertMatrix(bound.evaluate("inverse(matrix([[complex(1,tiny)]]))"), [[1]], [[-Double.leastNonzeroMagnitude]])
    }

    func testScalarZeroOrientationsAreRetainedWhereDefinedByTheInput() throws {
        var engine = engine()
        engine.setVariable(name: "zero", value: .real(-0.0))
        let scalar = try engine.evaluate("inverse(matrix([[complex(zero,1)]]))").requireMatrix()
        let value = try XCTUnwrap(scalar[0, 0].complexValue)
        XCTAssertEqual(value.real, 0)
        XCTAssertEqual(value.real.sign, .minus)
        XCTAssertEqual(value.imaginary, -1)
        let diagonal = try engine.evaluate("inverse(matrix([[complex(1,0),0],[0,i]]))").requireMatrix()
        let first = try XCTUnwrap(diagonal[0, 0].complexValue)
        XCTAssertEqual(first.real, 1)
        XCTAssertEqual(first.imaginary, 0)
        XCTAssertEqual(first.imaginary.sign, .minus)
    }

    func testOriginalMaximumDimensionIsNotHalvedByInternalRealBlocks() throws {
        let size = 1024
        let rows: [[MathValue]] = (0..<size).map { row in
            (0..<size).map { column in row == column
                ? .complex(ComplexNumber(real: 0, imaginary: 1)) : .integer(0) }
        }
        let inverse = try engine().matrixOperation(.inverse, matrix: MathMatrix(rows)).requireMatrix()
        XCTAssertEqual(inverse.rowCount, size)
        XCTAssertEqual(inverse.columnCount, size)
        for row in 0..<size {
            for column in 0..<size {
                guard let value = inverse[row, column].complexValue,
                      value.real == 0, value.imaginary == (row == column ? -1 : 0) else {
                    return XCTFail("A 1024-dimensional diagonal inverse changed at (\(row),\(column))")
                }
            }
        }
    }

    func testExpandedDenseWorkBudgetIsReportedExplicitly() throws {
        let size = 96
        // A=(1-i)I+iJ is nonsingular: its eigenvalues are 1-i and 1+95i.
        // Its expanded dense work exceeds the bounded native inverse budget.
        let rows: [[MathValue]] = (0..<size).map { row in
            (0..<size).map { column in row == column ? .integer(1)
                : .complex(ComplexNumber(real: 0, imaginary: 1)) }
        }
        XCTAssertThrowsError(try engine().matrixOperation(.inverse, matrix: MathMatrix(rows))) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expanded work must report a resource limit, not a dimension/singularity result: \(error)")
            }
        }
    }

    func testCancellationRemainsCancellation() async throws {
        let task = Task { () throws -> MathValue in
            withUnsafeCurrentTask { $0?.cancel() }
            var engine = MathEngine()
            NumericalFunctionBridge.install(into: &engine)
            return try engine.evaluate("inverse(matrix([[1,i],[i,1]]))")
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled inversion returned a value")
        } catch is CancellationError {
            // Preserve the established cancellation error.
        }
    }
}
