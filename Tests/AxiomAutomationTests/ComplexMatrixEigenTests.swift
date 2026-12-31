import XCTest
import AxiomMath
@testable import AxiomAutomation

final class ComplexMatrixEigenTests: XCTestCase {
    private func engine(installed: Bool = false) -> MathEngine {
        var engine = MathEngine()
        if installed { NumericalFunctionBridge.install(into: &engine) }
        return engine
    }

    private func roots(_ engine: MathEngine, _ source: String, tolerance: Double = 1e-12) throws -> [ComplexNumber] {
        let matrix = try engine.evaluate(source).requireMatrix()
        return try engine.matrixOperation(.eigenvalues, matrix: matrix, tolerance: tolerance).requireList().map {
            try XCTUnwrap($0.complexValue)
        }
    }

    private func vectors(_ engine: MathEngine, _ source: String, tolerance: Double = 1e-12) throws -> [MathMatrix] {
        let matrix = try engine.evaluate(source).requireMatrix()
        return try engine.matrixOperation(.eigenvectors, matrix: matrix, tolerance: tolerance).requireList().map {
            try $0.requireMatrix()
        }
    }

    private func verifyDefective(_ engine: MathEngine) throws {
        let source = "matrix([[i,1],[1,-i]])"
        XCTAssertEqual(try roots(engine, source), Array(repeating: ComplexNumber(real: 0, imaginary: 0), count: 2))
        let columns = try vectors(engine, source)
        XCTAssertEqual(columns.count, 2)
        guard columns.count == 2 else { return }
        let h = 1 / Double(2).squareRoot()
        for column in columns {
            XCTAssertEqual(column.rowCount, 2)
            XCTAssertEqual(column.columnCount, 1)
            guard column.rowCount == 2, column.columnCount == 1 else { continue }
            let first = try XCTUnwrap(column[0,0].complexValue)
            let second = try XCTUnwrap(column[1,0].complexValue)
            XCTAssertEqual(first.real, h, accuracy: 2e-16)
            XCTAssertEqual(first.imaginary, 0)
            XCTAssertEqual(second.real, 0)
            XCTAssertEqual(second.imaginary, -h, accuracy: 2e-16)
        }
        // Algebraic multiplicity is two, geometric multiplicity is one.
        XCTAssertEqual(columns[0], columns[1])
    }

    func testBareEngineReturnsPairedDefectiveSpectrumWithoutInventingBasis() throws {
        try verifyDefective(engine())
    }

    func testInstalledEngineUsesTheSameExactAlgebraicSpectrum() throws {
        try verifyDefective(engine(installed: true))
    }

    func testHermitianQuadraticRootsAndComplexRightVectors() throws {
        let values = try roots(engine(), "matrix([[1,i],[-i,2]])")
        XCTAssertEqual(values.count, 2)
        guard values.count == 2 else { return }
        XCTAssertEqual(values[0].real, 0.38196601125010515)
        XCTAssertEqual(values[1].real, 2.618033988749895)
        XCTAssertEqual(values.map(\.imaginary), [0,0])
        let columns = try vectors(engine(), "matrix([[1,i],[-i,2]])")
        XCTAssertEqual(columns.count, 2)
        for column in columns {
            XCTAssertEqual(column.rowCount, 2)
            XCTAssertEqual(column.columnCount, 1)
            guard column.rowCount == 2, column.columnCount == 1 else { continue }
            let a = try XCTUnwrap(column[0,0].complexValue), b = try XCTUnwrap(column[1,0].complexValue)
            XCTAssertGreaterThan(a.real, 0)
            XCTAssertEqual(a.imaginary, 0)
            XCTAssertEqual(b.real, 0)
            XCTAssertEqual(hypot(a.real, b.imaginary), 1, accuracy: 2e-15)
        }
    }

    func testCubicAndQuarticSpectraUseAllAlgebraicMultiplicities() throws {
        let e = engine(installed: true)
        let cube = try roots(e, "matrix([[0,0,i],[1,0,0],[0,1,0]])")
        XCTAssertEqual(cube.count, 3)
        guard cube.count == 3 else { return }
        XCTAssertEqual(cube.map(\.real), [-0.8660254037844386,0,0.8660254037844386])
        XCTAssertEqual(cube.map(\.imaginary), [0.5,-1,0.5])
        let fourth = try roots(e, "matrix([[i,0,0,-1],[1,i,0,0],[0,1,i,0],[0,0,1,i]])")
        XCTAssertEqual(fourth.count, 4)
        guard fourth.count == 4 else { return }
        XCTAssertEqual(fourth.map(\.real), [-0.7071067811865476,-0.7071067811865476,0.7071067811865476,0.7071067811865476])
        XCTAssertEqual(fourth.map(\.imaginary), [0.2928932188134525,1.7071067811865475,0.2928932188134525,1.7071067811865475])
    }

    func testRepeatedSemisimpleSpectrumKeepsIndependentDirections() throws {
        let columns = try vectors(engine(), "matrix([[2*i,0],[0,2*i]])")
        XCTAssertEqual(columns.count, 2)
        guard columns.count == 2 else { return }
        for i in 0..<2 {
            for j in 0..<2 {
                XCTAssertEqual(try XCTUnwrap(columns[i][j,0].complexValue),
                               ComplexNumber(real: i == j ? 1 : 0, imaginary: 0))
            }
        }
    }

    func testLargeCancellationRetainsTinyNonzeroRoot() throws {
        let values = try roots(engine(), "matrix([[2^501+i,1],[1,i]])")
        XCTAssertEqual(values.count, 2)
        guard values.count == 2 else { return }
        XCTAssertEqual(values[0].real, -Double(sign: .plus, exponent: -501, significand: 1))
        XCTAssertEqual(values[1].real, Double(sign: .plus, exponent: 501, significand: 1))
        XCTAssertEqual(values.map(\.imaginary), [1,1])
    }

    func testWideExactDiagonalRatioAvoidsLegacyLocalABISizeLimit() throws {
        let numerator = String(repeating: "9", count: 5000)
        let denominator = "1" + String(repeating: "0", count: 4999) + "1"
        let source = "matrix([[i,0],[0,(\(numerator))/(\(denominator))]])"
        let values = try roots(engine(), source)
        XCTAssertEqual(values, [ComplexNumber(real: 0, imaginary: 1), ComplexNumber(real: 1, imaginary: 0)])
    }

    func testOriginalDiagonalSignedZeroIsRetained() throws {
        let source = try MathMatrix([[.complex(ComplexNumber(real: -0.0, imaginary: 2))]])
        let values = try engine().matrixOperation(.eigenvalues, matrix: source).requireList()
        XCTAssertEqual(values.count, 1)
        guard values.count == 1 else { return }
        let value = try XCTUnwrap(values[0].complexValue)
        XCTAssertEqual(value.real.bitPattern, (-0.0).bitPattern)
        XCTAssertEqual(value.imaginary, 2)
    }

    func testPublicMaximumDimensionDoesNotAllocateUnrequestedVectors() throws {
        let n = 1024
        var rows = Array(repeating: Array(repeating: MathValue.integer(0), count: n), count: n)
        for i in 0..<n { rows[i][i] = .complex(ComplexNumber(real: Double(i), imaginary: 1)) }
        let matrix = try MathMatrix(rows)
        let values = try engine().matrixOperation(.eigenvalues, matrix: matrix).requireList()
        XCTAssertEqual(values.count, n)
        guard values.count == n else { return }
        XCTAssertEqual(values.first?.complexValue, ComplexNumber(real: 0, imaginary: 1))
        XCTAssertEqual(values.last?.complexValue, ComplexNumber(real: 1023, imaginary: 1))
    }

    func testSmallestRightVectorComponentSurvivesProjection() throws {
        let columns = try vectors(engine(), "matrix([[i,2^1074],[0,1+i]])")
        XCTAssertEqual(columns.count, 2)
        guard columns.count == 2 else { return }
        XCTAssertEqual(try XCTUnwrap(columns[1][0,0].complexValue).real, 1)
        XCTAssertEqual(try XCTUnwrap(columns[1][1,0].complexValue).real, Double.leastNonzeroMagnitude)
    }

    func testUnrequestedVectorUnderflowDoesNotHideRepresentableEigenvalues() throws {
        let source = "matrix([[i,2^1076],[0,1+i]])"
        XCTAssertEqual(try roots(engine(), source),
                       [ComplexNumber(real: 0, imaginary: 1), ComplexNumber(real: 1, imaginary: 1)])
        XCTAssertThrowsError(try vectors(engine(), source)) { error in
            guard case MathError.unsupported(let message) = error else {
                return XCTFail("Expected a required binary64 vector range error, received \(error)")
            }
            XCTAssertTrue(message.contains("binary64"))
        }
    }

    func testNonzeroRootsNeverSilentlyUnderflowOrOverflow() throws {
        for source in ["matrix([[(1-1/(2^1076)),i],[-i,(1-1/(2^1076))]])",
                       "matrix([[i,2^1024],[2^1024,i]])"] {
            XCTAssertThrowsError(try roots(engine(), source)) { error in
                guard case MathError.unsupported(let message) = error else {
                    return XCTFail("Expected a binary64 eigenvalue range error, received \(error)")
                }
                XCTAssertTrue(message.contains("binary64"))
            }
        }
    }

    func testDistinctExactEigenvaluesCannotCollapseIntoFalseMultiplicity() throws {
        XCTAssertThrowsError(try roots(engine(), "matrix([[1+i,1/(2^100)],[1/(2^100),1+i]])")) { error in
            guard case MathError.nonConvergence(let message) = error else {
                return XCTFail("Expected an explicitly unresolved eigenvalue projection collision, received \(error)")
            }
            XCTAssertTrue(message.contains("distinct"))
        }
    }

    func testRequestedToleranceDoesNotBecomeAFloatingPointFloor() throws {
        let source = "matrix([[i,0],[0,1/3]])"
        XCTAssertEqual(try roots(engine(), source).last?.real, 1.0 / 3.0)
        XCTAssertThrowsError(try roots(engine(), source, tolerance: 1e-20)) { error in
            guard case MathError.nonConvergence = error else {
                return XCTFail("Expected the actual exact-to-binary64 projection error, received \(error)")
            }
        }
        let columns = try vectors(engine(), "matrix([[i,1],[0,2*i]])", tolerance: 1e-20)
        XCTAssertEqual(columns.count, 2)
    }

    func testNonsquareAndBoundedDenseWorkRemainDistinctErrors() throws {
        XCTAssertThrowsError(try roots(engine(), "matrix([[i,0],[0,1],[1,1]])")) { error in
            guard case MathError.dimensionMismatch = error else { return XCTFail("Unexpected \(error)") }
        }
        XCTAssertThrowsError(try roots(engine(), "matrix([[i,1,0,0,0],[0,i,1,0,0],[0,0,i,1,0],[0,0,0,i,1],[1,0,0,0,i]])")) { error in
            guard case MathError.resourceLimit = error else { return XCTFail("Unexpected \(error)") }
        }
    }

    func testUserFunctionBuiltinQualificationAndUnselectedBranches() throws {
        var e = engine(installed: true)
        try e.define(name: "eigenvalues", parameters: ["M"], expression: "99")
        XCTAssertEqual(try e.evaluate("eigenvalues(matrix([[i]]))"), .integer(99))
        XCTAssertEqual(try e.evaluate("if(1=0,eigenvalues(matrix([[1/0,i]])),7)"), .integer(7))
        let values = try e.evaluate("builtin(eigenvalues,matrix([[i,1],[1,-i]]))").requireList()
        XCTAssertEqual(values.count, 2)
        XCTAssertTrue(values.allSatisfy { $0.complexValue == ComplexNumber(real: 0, imaginary: 0) })
    }

    func testRealEigenBackendAndExactMatrixArithmeticRemainUnchanged() throws {
        let e = engine(installed: true)
        let values = try roots(e, "matrix([[0,-1],[1,0]])")
        XCTAssertEqual(Set(values.map(\.imaginary)), Set([-1.0,1.0]))
        XCTAssertEqual(values.map(\.real), [0,0])
        XCTAssertEqual(try e.evaluate("det(matrix([[1/3,0],[0,3]]))"), .integer(1))
    }

    func testCancellationIsNotReplacedByNumericalFailure() async {
        let result = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try MathEngine().evaluate("eigenvalues(matrix([[i,1],[1,-i]]))")
                return false
            } catch is CancellationError { return true }
            catch { return false }
        }.value
        XCTAssertTrue(result)
    }
}
