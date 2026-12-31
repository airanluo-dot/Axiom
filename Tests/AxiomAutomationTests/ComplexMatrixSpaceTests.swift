import XCTest
import AxiomMath
@testable import AxiomAutomation

final class ComplexMatrixSpaceTests: XCTestCase {
    private func installed() -> MathEngine {
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        return engine
    }

    private func assertBasis(_ value: MathValue, real: [[[Double]]], imaginary: [[[Double]]],
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let basis = try value.requireList()
        XCTAssertEqual(basis.count, real.count, file: file, line: line)
        guard basis.count == real.count else { return }
        for index in basis.indices {
            let matrix = try basis[index].requireMatrix()
            XCTAssertEqual(matrix.rowCount, real[index].count, file: file, line: line)
            XCTAssertEqual(matrix.columnCount, real[index][0].count, file: file, line: line)
            guard matrix.rowCount == real[index].count, matrix.columnCount == real[index][0].count else { continue }
            for row in real[index].indices {
                for column in real[index][row].indices {
                    let number = try XCTUnwrap(matrix[row, column].complexValue, file: file, line: line)
                    XCTAssertEqual(number.real, real[index][row][column], file: file, line: line)
                    XCTAssertEqual(number.imaginary, imaginary[index][row][column], file: file, line: line)
                }
            }
        }
    }

    private func verifyOriginalFive(_ engine: MathEngine) throws {
        let source = "matrix([[i,1,0],[-1,i,0]])"
        XCTAssertEqual(try engine.evaluate("rank(\(source))"), .integer(1))
        try assertBasis(engine.evaluate("rowspace(\(source))"),
                        real: [[[1,0,0]]], imaginary: [[[0,-1,0]]])
        try assertBasis(engine.evaluate("columnspace(\(source))"),
                        real: [[[0],[-1]]], imaginary: [[[1],[0]]])
        try assertBasis(engine.evaluate("nullspace(\(source))"),
                        real: [[[0],[1],[0]], [[0],[0],[1]]],
                        imaginary: [[[1],[0],[0]], [[0],[0],[0]]])
        try assertBasis(engine.evaluate("leftnullspace(\(source))"),
                        real: [[[0],[1]]], imaginary: [[[-1],[0]]])
    }

    func testBareEngineSharesFiveOriginalSpaceOperations() throws {
        try verifyOriginalFive(MathEngine())
    }

    func testInstalledEngineSharesFiveOriginalSpaceOperations() throws {
        try verifyOriginalFive(installed())
    }

    func testIndependentTallBasisHasCanonicalRowsColumnsAndFreeCoordinates() throws {
        let engine = installed(), source = "matrix([[1,i,0,1],[i,-1,0,i],[0,0,i,2]])"
        XCTAssertEqual(try engine.evaluate("rank(\(source))"), .integer(2))
        try assertBasis(engine.evaluate("rowspace(\(source))"),
                        real: [[[1,0,0,1]], [[0,0,1,0]]],
                        imaginary: [[[0,1,0,0]], [[0,0,0,-2]]])
        try assertBasis(engine.evaluate("columnspace(\(source))"),
                        real: [[[1],[0],[0]], [[0],[0],[0]]],
                        imaginary: [[[0],[1],[0]], [[0],[0],[1]]])
        try assertBasis(engine.evaluate("nullspace(\(source))"),
                        real: [[[0],[1],[0],[0]], [[-1],[0],[0],[1]]],
                        imaginary: [[[-1],[0],[0],[0]], [[0],[0],[2],[0]]])
    }

    func testLeftNullspaceUsesTransposeWithoutConjugation() throws {
        let result = try installed().evaluate("leftnullspace(matrix([[i,1,0],[-1,i,0]]))")
        // (-i,1) is killed by transpose(A); (i,1) is not.
        try assertBasis(result, real: [[[0],[1]]], imaginary: [[[-1],[0]]])
        let basis = try result.requireList()
        guard basis.count == 1 else { return }
        let vector = try basis[0].requireMatrix()
        XCTAssertNotEqual(vector[0,0].complexValue, ComplexNumber(real: 0, imaginary: 1))
    }

    func testExactComplexRankDoesNotDiscardTinyNonzeroPivot() throws {
        let engine = installed()
        let matrix = try engine.evaluate("matrix([[i,1],[i,complex(1,1e-30)]])").requireMatrix()
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: matrix, tolerance: 0.25), .integer(2))
        XCTAssertEqual(try engine.matrixOperation(.nullspace, matrix: matrix, tolerance: 0.25), .list([]))
        XCTAssertEqual(try engine.matrixOperation(.leftnullspace, matrix: matrix, tolerance: 0.25), .list([]))
    }

    func testRankAndOriginalColumnSelectionAvoidUnrequestedProjection() throws {
        let engine = MathEngine()
        for source in ["matrix([[complex(0,1/(2^1074)),1]])", "matrix([[i,1/(2^1076)]])"] {
            let matrix = try engine.evaluate(source).requireMatrix()
            XCTAssertEqual(try engine.matrixOperation(.rank, matrix: matrix), .integer(1))
            XCTAssertEqual(try engine.matrixOperation(.leftnullspace, matrix: matrix), .list([]))
            let columns = try engine.matrixOperation(.columnspace, matrix: matrix).requireList()
            XCTAssertEqual(columns.count, 1)
            guard columns.count == 1 else { return }
            let column = try columns[0].requireMatrix()
            XCTAssertEqual(column.values, [[matrix[0,0]]])
        }
    }

    func testRequestedBasisRejectsNonzeroOverflowAndUnderflow() throws {
        let engine = installed()
        for matrix in ["matrix([[complex(0,1/(2^1074)),1]])", "matrix([[i,1/(2^1076)]])"] {
            for function in ["rowspace", "nullspace"] {
                XCTAssertThrowsError(try engine.evaluate("\(function)(\(matrix))")) { error in
                    guard case MathError.unsupported(let message) = error else {
                        return XCTFail("Expected a final basis binary64 range error, received \(error)")
                    }
                    XCTAssertTrue(message.contains("binary64"), message)
                }
            }
        }
    }

    func testRoundedKernelAndRowBasisHonorRequestedTolerance() throws {
        let engine = installed()
        let thirds = try engine.evaluate("matrix([[3*i,1]])").requireMatrix()
        try assertBasis(engine.matrixOperation(.nullspace, matrix: thirds),
                        real: [[[0],[1]]], imaginary: [[[1.0/3.0],[0]]])
        for operation in [MatrixOperation.nullspace, .rowspace] {
            XCTAssertThrowsError(try engine.matrixOperation(operation, matrix: thirds, tolerance: 1e-20)) { error in
                guard case MathError.nonConvergence = error else {
                    return XCTFail("Expected an actual rounded residual failure, received \(error)")
                }
            }
        }
        let halves = try engine.evaluate("matrix([[2*i,1]])").requireMatrix()
        try assertBasis(engine.matrixOperation(.nullspace, matrix: halves, tolerance: 1e-20),
                        real: [[[0],[1]]], imaginary: [[[0.5],[0]]])
    }

    func testOriginalColumnsRetainExactFractionsAndSignedZeros() throws {
        let third = try Rational(BigInteger.one, BigInteger(3))
        let matrix = try MathMatrix([
            [.complex(ComplexNumber(real: -0.0, imaginary: 2)), .exact(third)],
            [.integer(5), .integer(1)]
        ])
        let result = try MathEngine().matrixOperation(.columnspace, matrix: matrix).requireList()
        XCTAssertEqual(result.count, 2)
        guard result.count == 2 else { return }
        let first = try result[0].requireMatrix(), second = try result[1].requireMatrix()
        XCTAssertEqual(first.values, [[matrix[0,0]], [matrix[1,0]]])
        XCTAssertEqual(second.values, [[.exact(third)], [.integer(1)]])
        XCTAssertTrue(second.isExact)
        XCTAssertEqual(try XCTUnwrap(first[0,0].complexValue).real.bitPattern, (-0.0).bitPattern)
    }

    func testWideExactRatiosDetermineRankAndStayInOriginalColumns() throws {
        let numerator = String(repeating: "9", count: 5000)
        let denominator = "1" + String(repeating: "0", count: 4999) + "1"
        let engine = installed()
        let source = "matrix([[i,(\(numerator))/(\(denominator))],[-1,i]])"
        let matrix = try engine.evaluate(source).requireMatrix()
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: matrix), .integer(2))
        XCTAssertEqual(try engine.matrixOperation(.nullspace, matrix: matrix), .list([]))
        let columns = try engine.matrixOperation(.columnspace, matrix: matrix).requireList()
        XCTAssertEqual(columns.count, 2)
        guard columns.count == 2 else { return }
        let second = try columns[1].requireMatrix()
        XCTAssertEqual(second[0,0], matrix[0,1])
        guard case .exact(let retained) = second[0,0] else { return XCTFail("The original exact ratio was projected") }
        XCTAssertEqual(retained.numerator.description, numerator)
        XCTAssertEqual(retained.denominator.description, denominator)
    }

    func testFullRankSquareReturnsEmptyRightAndLeftBases() throws {
        let engine = installed()
        let matrix = try engine.evaluate("matrix([[1,i],[i,1]])").requireMatrix()
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: matrix), .integer(2))
        XCTAssertEqual(try engine.matrixOperation(.nullspace, matrix: matrix), .list([]))
        XCTAssertEqual(try engine.matrixOperation(.leftnullspace, matrix: matrix), .list([]))
        try assertBasis(engine.matrixOperation(.rowspace, matrix: matrix),
                        real: [[[1,0]], [[0,1]]], imaginary: [[[0,0]], [[0,0]]])
    }

    func testPublicMaximumThinShapesRemainAvailableForRequestedResults() throws {
        let imaginary = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))
        let zero = MathValue.complex(ComplexNumber(real: 0, imaginary: 0))
        let tall = try MathMatrix(Array(repeating: [imaginary], count: 1024))
        let wide = try MathMatrix([[imaginary] + Array(repeating: zero, count: 1023)])
        let engine = MathEngine()
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: tall), .integer(1))
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: wide), .integer(1))
        let columns = try engine.matrixOperation(.columnspace, matrix: tall).requireList()
        XCTAssertEqual(columns.count, 1)
        guard columns.count == 1 else { return }
        XCTAssertEqual(try columns[0].requireMatrix().values, tall.values)
        XCTAssertEqual(try engine.matrixOperation(.nullspace, matrix: tall), .list([]))
        XCTAssertEqual(try engine.matrixOperation(.leftnullspace, matrix: wide), .list([]))
        let rows = try engine.matrixOperation(.rowspace, matrix: wide).requireList()
        XCTAssertEqual(rows.count, 1)
        guard rows.count == 1 else { return }
        let row = try rows[0].requireMatrix()
        XCTAssertEqual(row.rowCount, 1)
        XCTAssertEqual(row.columnCount, 1024)
        XCTAssertEqual(row[0,0].complexValue, ComplexNumber(real: 1, imaginary: 0))
        for index in 1..<1024 { XCTAssertEqual(row[0,index].complexValue, ComplexNumber(real: 0, imaginary: 0)) }
    }

    func testRealExactAndApproximateSpaceSemanticsRemainUnchanged() throws {
        let engine = installed()
        let exact = try engine.evaluate("matrix([[1,1],[1,1+10^-100]])").requireMatrix()
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: exact), .integer(2))
        XCTAssertEqual(try engine.matrixOperation(.nullspace, matrix: exact), .list([]))
        let approximate = try MathMatrix([[.real(1),.real(1)],[.real(1),.real(1.00000000000001)]])
        XCTAssertEqual(try engine.matrixOperation(.rank, matrix: approximate), .integer(1))
        try assertBasis(engine.matrixOperation(.nullspace, matrix: approximate),
                        real: [[[-1],[1]]], imaginary: [[[0],[0]]])
    }

    func testNamedOverridesBuiltinsStructuredCallsAndLaziness() throws {
        var engine = installed()
        try engine.define(name: "nullspace", parameters: ["M"], expression: "99")
        try engine.define(name: "rank", parameters: ["M"], expression: "99")
        let source = "matrix([[i,1,0],[-1,i,0]])"
        XCTAssertEqual(try engine.evaluate("nullspace(\(source))"), .integer(99))
        XCTAssertEqual(try engine.evaluate("rank(\(source))"), .integer(99))
        XCTAssertEqual(try engine.evaluate("builtin(rank,\(source))"), .integer(1))
        XCTAssertEqual(try engine.evaluate("if(1=0,builtin(nullspace,matrix([[1/0,i]])),7)"), .integer(7))
        let matrix = try engine.evaluate(source).requireMatrix()
        let a = try engine.evaluate("builtin(nullspace,\(source))")
        let b = try engine.matrixOperation(.nullspace, matrix: matrix)
        XCTAssertEqual(a, b)
        try assertBasis(a, real: [[[0],[1],[0]], [[0],[0],[1]]],
                        imaginary: [[[1],[0],[0]], [[0],[0],[0]]])
    }

    func testDenseWorkAndToleranceErrorsRemainDistinct() throws {
        let value = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))
        let dense = try MathMatrix(Array(repeating: Array(repeating: value, count: 86), count: 86))
        XCTAssertThrowsError(try MathEngine().matrixOperation(.rank, matrix: dense)) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expected the original generic work budget, received \(error)")
            }
        }
        let scalar = try MathMatrix([[value]])
        for tolerance in [0.0, 1.0, Double.infinity] {
            XCTAssertThrowsError(try MathEngine().matrixOperation(.nullspace, matrix: scalar, tolerance: tolerance)) { error in
                guard case MathError.domain = error else {
                    return XCTFail("Expected invalid tolerance domain error, received \(error)")
                }
            }
        }
    }

    func testCancellationRemainsCancellation() async throws {
        let task = Task { () throws -> MathValue in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().evaluate("nullspace(matrix([[i,1,0],[-1,i,0]]))")
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled basis extraction returned a value")
        } catch is CancellationError {
            // Preserve the shared cancellation contract.
        }
    }
}
