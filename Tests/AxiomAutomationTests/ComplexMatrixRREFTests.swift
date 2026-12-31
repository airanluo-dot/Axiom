import XCTest
import AxiomMath
@testable import AxiomAutomation

final class ComplexMatrixRREFTests: XCTestCase {
    private func installed() -> MathEngine {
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
        XCTAssertFalse(matrix.isExact, file: file, line: line)
        for row in real.indices {
            for column in real[row].indices {
                let number = try XCTUnwrap(matrix[row, column].complexValue, file: file, line: line)
                XCTAssertEqual(number.real, real[row][column], file: file, line: line)
                XCTAssertEqual(number.imaginary, imaginary[row][column], file: file, line: line)
            }
        }
    }

    func testBareEngineReducesOriginalRankDeficientRectangle() throws {
        let result = try MathEngine().evaluate("rref(matrix([[i,1,0],[-1,i,0]]))")
        try assertMatrix(result, [[1,0,0],[0,0,0]], [[0,-1,0],[0,0,0]])
    }

    func testInstalledEngineReducesOriginalRankDeficientRectangle() throws {
        let result = try installed().evaluate("rref(matrix([[i,1,0],[-1,i,0]]))")
        try assertMatrix(result, [[1,0,0],[0,0,0]], [[0,-1,0],[0,0,0]])
    }

    func testRowSwapsAndLeadingZeroColumnsKeepCanonicalPivots() throws {
        let engine = installed()
        try assertMatrix(engine.evaluate("rref(matrix([[-1,i,0],[i,1,0]]))"),
                         [[1,0,0],[0,0,0]], [[0,-1,0],[0,0,0]])
        try assertMatrix(engine.evaluate("rref(matrix([[0,0,0],[0,i,1],[0,0,0]]))"),
                         [[0,1,0],[0,0,0],[0,0,0]], [[0,0,-1],[0,0,0],[0,0,0]])
    }

    func testDifferentExactRowDenominatorsDisappearWithoutChangingRREF() throws {
        // Solving the first two columns against the third gives 45/44 and 17i/308.
        let result = try installed().evaluate("rref(matrix([[1/3,i,2/7],[1/7,i,1/11]]))")
        try assertMatrix(result, [[1,0,45.0/44.0],[0,1,0]], [[0,0,0],[0,0,17.0/308.0]])
    }

    func testExactRankDoesNotDiscardTinyNonzeroComplexPivot() throws {
        let engine = installed()
        let matrix = try engine.evaluate("matrix([[i,1],[i,complex(1,1e-30)]])").requireMatrix()
        let result = try engine.matrixOperation(.rref, matrix: matrix, tolerance: 0.25)
        try assertMatrix(result, [[1,0],[0,1]], [[0,0],[0,0]])
    }

    func testWideExactRatioRetainsAnOtherwiseLostPivot() throws {
        let numerator = String(repeating: "9", count: 5000)
        let denominator = "1" + String(repeating: "0", count: 4999) + "1"
        let source = "rref(matrix([[i,(\(numerator))/(\(denominator))],[-1,i]]))"
        // The determinant is numerator/denominator - 1, exactly nonzero.
        try assertMatrix(MathEngine().evaluate(source), [[1,0],[0,1]], [[0,0],[0,0]])
        try assertMatrix(installed().evaluate(source), [[1,0],[0,1]], [[0,0],[0,0]])
    }

    func testSmallestNonzeroFinalComponentIsRetained() throws {
        let result = try installed().evaluate("rref(matrix([[i,1/(2^1074)]]))")
        try assertMatrix(result, [[1,0]], [[0,-Double.leastNonzeroMagnitude]])
    }

    func testToleranceChecksRoundedReconstructionWithoutChangingRank() throws {
        let engine = installed()
        let matrix = try engine.evaluate("matrix([[3*i,1]])").requireMatrix()
        try assertMatrix(engine.matrixOperation(.rref, matrix: matrix),
                         [[1,0]], [[0,-1.0/3.0]])
        XCTAssertThrowsError(try engine.matrixOperation(.rref, matrix: matrix, tolerance: 1e-20)) { error in
            guard case MathError.nonConvergence = error else {
                return XCTFail("Expected rounded reconstruction residual failure, received \(error)")
            }
        }
        let exactProjection = try engine.evaluate("matrix([[2*i,1]])").requireMatrix()
        try assertMatrix(engine.matrixOperation(.rref, matrix: exactProjection, tolerance: 1e-20),
                         [[1,0]], [[0,-0.5]])
    }

    func testNonzeroProjectionOverflowAndUnderflowAreExplicit() throws {
        let engine = installed()
        for source in ["rref(matrix([[complex(0,1/(2^1074)),1]]))", "rref(matrix([[i,1/(2^1076)]]))"] {
            XCTAssertThrowsError(try engine.evaluate(source)) { error in
                guard case MathError.unsupported(let message) = error else {
                    return XCTFail("Expected a binary64 range error, received \(error)")
                }
                XCTAssertTrue(message.contains("binary64"), message)
            }
        }
    }

    func testPublicMaximumDimensionRemainsAvailableForThinMatrices() throws {
        let zero = MathValue.complex(ComplexNumber(real: 0, imaginary: 0))
        let imaginary = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))
        let tall = try MathMatrix(Array(repeating: [imaginary], count: 1024))
        let wide = try MathMatrix([[imaginary] + Array(repeating: zero, count: 1023)])
        let engine = MathEngine()
        let a = try engine.matrixOperation(.rref, matrix: tall).requireMatrix()
        let b = try engine.matrixOperation(.rref, matrix: wide).requireMatrix()
        XCTAssertEqual(a.rowCount, 1024)
        XCTAssertEqual(a.columnCount, 1)
        XCTAssertEqual(b.rowCount, 1)
        XCTAssertEqual(b.columnCount, 1024)
        XCTAssertEqual(a[0,0].complexValue, ComplexNumber(real: 1, imaginary: 0))
        XCTAssertEqual(b[0,0].complexValue, ComplexNumber(real: 1, imaginary: 0))
        for index in 1..<1024 {
            XCTAssertEqual(a[index,0].complexValue, ComplexNumber(real: 0, imaginary: 0))
            XCTAssertEqual(b[0,index].complexValue, ComplexNumber(real: 0, imaginary: 0))
        }
    }

    func testDenseWorkLimitIsAResourceError() throws {
        let imaginary = MathValue.complex(ComplexNumber(real: 0, imaginary: 1))
        let matrix = try MathMatrix(Array(repeating: Array(repeating: imaginary, count: 86), count: 86))
        XCTAssertThrowsError(try MathEngine().matrixOperation(.rref, matrix: matrix)) { error in
            guard case MathError.resourceLimit = error else {
                return XCTFail("Expected the explicit dense work budget, received \(error)")
            }
        }
    }

    func testRealExactAndNumericalRREFSemanticsRemainUnchanged() throws {
        var engine = installed()
        let exact = try engine.evaluate("rref(matrix([[1,1],[1,1+10^-100]]))").requireMatrix()
        XCTAssertTrue(exact.isExact)
        XCTAssertEqual(exact.values, [[.integer(1),.integer(0)],[.integer(0),.integer(1)]])
        let approximate = try MathMatrix([[.real(1),.real(1)],[.real(1),.real(1.00000000000001)]])
        engine.setVariable(name: "A", value: .matrix(approximate))
        let reduced = try engine.evaluate("rref(A)").requireMatrix()
        XCTAssertEqual(reduced.values, [[.real(1),.real(1)],[.real(0),.real(0)]])
    }

    func testUserOverrideBuiltinQualificationAndLazyBranches() throws {
        var engine = installed()
        try engine.define(name: "rref", parameters: ["M"], expression: "99")
        XCTAssertEqual(try engine.evaluate("rref(matrix([[i,1]]))"), .integer(99))
        XCTAssertEqual(try engine.evaluate("if(1=0,builtin(rref,matrix([[1/0,i]])),7)"), .integer(7))
        try assertMatrix(engine.evaluate("builtin(rref,matrix([[i,1]]))"), [[1,0]], [[0,-1]])
    }

    func testOtherUnimplementedComplexOperationsRemainExplicit() throws {
        let engine = installed()
        XCTAssertEqual(try engine.evaluate("rank(matrix([[i,1],[-1,i]]))"), .integer(1))
        // Preserve the original input; nonreal spectra now use the exact algebraic backend.
        let eigenvalues = try engine.evaluate("eigenvalues(matrix([[i,0],[0,1]]))").requireList()
        XCTAssertEqual(eigenvalues, [.complex(ComplexNumber(real: 0, imaginary: 1)),
                                     .complex(ComplexNumber(real: 1, imaginary: 0))])
    }

    func testCancellationRemainsCancellation() async throws {
        let task = Task { () throws -> MathValue in
            withUnsafeCurrentTask { $0?.cancel() }
            return try MathEngine().evaluate("rref(matrix([[i,1,0],[-1,i,0]]))")
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled row reduction returned a value")
        } catch is CancellationError {
            // Preserve the shared cancellation contract.
        }
    }
}
