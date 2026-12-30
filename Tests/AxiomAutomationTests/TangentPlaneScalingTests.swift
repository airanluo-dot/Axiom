import XCTest
import AxiomMath
import AxiomPlot
import AxiomDocument
@testable import AxiomAutomation

final class TangentPlaneScalingTests: XCTestCase {
    private let origin = Point3D(x: 0, y: 0, z: 0)

    private func plane(_ source: String, at point: Point3D,
                       extra: [String: JSONValue] = [:]) throws -> TangentPlane {
        var arguments = extra
        arguments["kind"] = .string("tangent")
        arguments["expression"] = .string(source)
        arguments["x"] = .number(point.x)
        arguments["y"] = .number(point.y)
        arguments["z"] = .number(point.z)
        return try AutomationService().execute(.init(operation: "plot3d", arguments: arguments)).decode(TangentPlane.self)
    }

    private func assertDirection(_ plane: TangentPlane, _ expected: Point3D,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(plane.normal.x, expected.x, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.normal.y, expected.y, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.normal.z, expected.z, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.normal.length, 1, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.basisU.length, 1, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.basisV.length, 1, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.normal.dot(plane.basisU), 0, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.normal.dot(plane.basisV), 0, accuracy: 2e-14, file: file, line: line)
        XCTAssertEqual(plane.basisU.dot(plane.basisV), 0, accuracy: 2e-14, file: file, line: line)
    }

    func testScaledPlaneKeepsMembershipAndNormalAcrossTheBinary64Range() throws {
        let onSurface = Point3D(x: 0, y: 0, z: 1)
        // The two 1e±1000 coefficients are exact source literals. Their raw
        // gradients cannot be represented by binary64, but their direction can.
        for coefficient in ["1", "-1", "1e-8", "1e-20", "1e-300", "-1e-1000", "1e300", "1e1000"] {
            let source = "\(coefficient)*(z-1)=0"
            let result = try plane(source, at: onSurface)
            XCTAssertEqual(result.point, onSurface)
            assertDirection(result, Point3D(x: 0, y: 0, z: coefficient.hasPrefix("-") ? -1 : 1))
            XCTAssertThrowsError(try plane(source, at: origin), source) { error in
                guard case AutomationError.invalidArgument(let message) = error else {
                    return XCTFail("An off-surface point must be rejected, received \(error)")
                }
                XCTAssertTrue(message.contains("does not satisfy"))
            }
        }
    }

    func testObliqueAndCurvedSurfacesHaveAnalyticalNormalsAtEveryScale() throws {
        let oblique = Point3D(x: 2, y: 1, z: 1)
        for coefficient in ["1e-300", "1e300", "-1e-20"] {
            let sign = coefficient.hasPrefix("-") ? -1.0 : 1.0
            let result = try plane("\(coefficient)*(2*x-3*y+6*z-7)=0", at: oblique)
            // (2,-3,6) has length exactly 7; the chosen point has dot product 7.
            assertDirection(result, Point3D(x: sign * 2 / 7, y: -sign * 3 / 7, z: sign * 6 / 7))
            XCTAssertEqual(result.offset, sign, accuracy: 2e-14)
            XCTAssertThrowsError(try plane("\(coefficient)*(2*x-3*y+6*z-7)=0", at: Point3D(x: 2, y: 1, z: 0)))
            let sphere = try plane("\(coefficient)*(x^2+y^2+z^2-1)=0", at: Point3D(x: 1, y: 0, z: 0))
            assertDirection(sphere, Point3D(x: sign, y: 0, z: 0))
        }
        let sine = try plane("1e-300*(z-sin(x))=0", at: origin)
        let reciprocalRootTwo = 1 / sqrt(2.0)
        assertDirection(sine, Point3D(x: -reciprocalRootTwo, y: 0, z: reciprocalRootTwo))
    }

    func testRepresentableSmallNormalComponentsSurviveSignificantDigitProjection() throws {
        for (coefficient, small) in [("1", "1e-30"), ("1", "1e-300"), ("1e-300", "1e-300"),
                                     ("1e300", "1e-300"), ("sin(1)", "1e-300")] {
            let result = try plane("\(coefficient)*(z+\(small)*x)=0", at: origin)
            let expected = try XCTUnwrap(Double(small))
            // The exact x coordinate is a/sqrt(1+a²); its relative difference
            // from a is below 1e-60. An absolute tolerance would accept zero.
            XCTAssertGreaterThan(result.normal.x, 0)
            XCTAssertEqual(result.normal.x / expected, 1, accuracy: 2e-14)
            XCTAssertEqual(result.normal.y, 0)
            XCTAssertEqual(result.normal.z, 1, accuracy: 2e-14)
        }
    }

    func testNegativePowerBasesKeepTheirOriginalSurfaceDuringVerification() throws {
        let point = Point3D(x: 0, y: 0, z: 1)
        for source in ["(-z)^2-1=0", "(-1)^2*(z-1)=0"] {
            assertDirection(try plane(source, at: point), Point3D(x: 0, y: 0, z: 1))
            XCTAssertThrowsError(try plane(source, at: origin), source)
        }
    }

    func testZeroGradientsAndNondifferentiablePointsAreNotCertified() throws {
        for source in ["z^2=0", "1e-20*z^2=0", "1e300*(x^2+y^2-z^2)=0", "0*(z-1)=0"] {
            XCTAssertThrowsError(try plane(source, at: origin), source) { error in
                guard case AutomationError.invalidArgument(let message) = error else {
                    return XCTFail("Expected unresolved zero-gradient geometry, received \(error)")
                }
                XCTAssertTrue(message.contains("zero gradient"))
                XCTAssertTrue(message.contains("cannot certify"))
            }
        }
        // z=|x| has different limiting normals on the two sides of x=0.
        XCTAssertThrowsError(try plane("z-abs(x)=0", at: origin)) { error in
            XCTAssertEqual((error as? MathError)?.code, "domain_error")
        }
    }

    func testOriginalDomainAndEagerUnusedFunctionArgumentsArePreserved() throws {
        XCTAssertThrowsError(try plane("(z-1)/(x-1)=0", at: Point3D(x: 1, y: 0, z: 1))) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
        let valid = try plane("(z-1)/(x-1)=0", at: Point3D(x: 2, y: 0, z: 1))
        assertDirection(valid, Point3D(x: 0, y: 0, z: 1))
        XCTAssertThrowsError(try plane("z+0*(1/x)=0", at: origin)) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
        let functions = try JSONValue.from([UserFunctionSource(name: "f", parameters: ["t"], expression: "z-1")])
        XCTAssertThrowsError(try plane("f(1/x)=0", at: Point3D(x: 0, y: 0, z: 1), extra: ["functions": functions])) { error in
            XCTAssertEqual((error as? MathError)?.code, "division_by_zero")
        }
        assertDirection(try plane("f(1/x)=0", at: Point3D(x: 2, y: 0, z: 1), extra: ["functions": functions]), Point3D(x: 0, y: 0, z: 1))
    }

    func testExactPointCoordinatesAndSmallNonzeroResidualsAreNotProjected() throws {
        let third = 1.0 / 3.0
        // The supplied binary64 third is strictly below the exact rational 1/3.
        XCTAssertThrowsError(try plane("3*z=1", at: Point3D(x: 0, y: 0, z: third)))
        let sameBinding = try plane("z-a=0", at: Point3D(x: 0, y: 0, z: third), extra: ["variables": .object(["a": .number(third)])])
        assertDirection(sameBinding, Point3D(x: 0, y: 0, z: 1))
        for source in ["1e-1000*(z-1+1e-1000)=0", "(z-2)^100000=0"] {
            XCTAssertThrowsError(try plane(source, at: Point3D(x: 0, y: 0, z: 1)), source)
        }
        // 1-cos(t)=2*sin(t/2)^2 is positive for nonzero t=1e-100.
        XCTAssertThrowsError(try plane("1e-20*(z+1-cos(1e-100))=0", at: origin)) { error in
            guard case AutomationError.invalidArgument = error else {
                return XCTFail("A resolved positive residual must reject membership, received \(error)")
            }
        }
    }

    func testUserOverridesAndAngleModeRetainTheirDispatchSemantics() throws {
        let functions = try JSONValue.from([UserFunctionSource(name: "sqrt", parameters: ["t"], expression: "-t")])
        let custom = try plane("sqrt(z)+1=0", at: Point3D(x: 0, y: 0, z: 1), extra: ["functions": functions])
        // The user's function belongs to the equation, while the norm's square
        // root is an explicit builtin and cannot reverse this orientation.
        assertDirection(custom, Point3D(x: 0, y: 0, z: -1))
        let degrees = try plane("z-sin(x)=0", at: origin, extra: ["angleMode": .string("degrees")])
        let slope = Double.pi / 180, length = hypot(slope, 1)
        assertDirection(degrees, Point3D(x: -slope / length, y: 0, z: 1 / length))
    }

    func testPrecisionBudgetsAndCancellationAreNotConvertedToGeometry() async throws {
        XCTAssertThrowsError(try plane("z+exp(10001)-exp(10001)=0", at: origin)) { error in
            XCTAssertEqual((error as? MathError)?.code, "resource_limit")
        }
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try AutomationService().execute(.init(operation: "plot3d", arguments: [
                "kind": .string("tangent"), "expression": .string("z-1=0"),
                "x": .number(0), "y": .number(0), "z": .number(1)
            ]))
        }
        do { _ = try await task.value; XCTFail("Cancelled tangent construction must stop") }
        catch is CancellationError { }
    }
}
