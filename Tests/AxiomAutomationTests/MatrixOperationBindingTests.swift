import XCTest
import AxiomMath
import AxiomNumerics
@testable import AxiomAutomation

final class MatrixOperationBindingTests: XCTestCase {
    private let service = AutomationService()

    private func typed(_ op: String, _ expression: String, _ options: [String: JSONValue] = [:]) throws -> MathValue {
        var arguments = options
        arguments["op"] = .string(op)
        arguments["expression"] = .string(expression)
        let response = try service.execute(.init(operation: "matrix", arguments: arguments))
        return try response["value"].decode(MathValue.self)
    }

    func testExplicitMatrixCommandsAreIndependentOfNamedFormulaOverrides() throws {
        let source = "matrix([[2,3],[4,5]])"
        for op in ["trace", "transpose"] {
            let functions: JSONValue = .array([.object([
                "name": .string(op), "parameters": .array([.string("M")]), "expression": .string("99")
            ])])
            let direct = try service.execute(.init(operation: "evaluate", arguments: [
                "expression": .string("\(op)(\(source))"), "functions": functions
            ]))
            XCTAssertEqual(try direct["value"].decode(MathValue.self), .integer(99))
            XCTAssertEqual(try typed(op, source, ["functions": functions]), try MathEngine().evaluate("\(op)(\(source))"))
        }
        let right: [String: JSONValue] = ["variables": .object(["__axiom_matrix_left": .number(8)]),
                                        "otherExpression": .string("matrix([[__axiom_matrix_left]])")]
        XCTAssertEqual(try typed("multiply", "[[2]]", right).requireMatrix()[0, 0], .real(16))
        for value in ["matrix([[1],[2]])", "[1,2]"] {
            XCTAssertThrowsError(try typed("scale", source, ["scalarExpression": .string(value)]))
        }
    }

    func testMatrixPowerUsesTheSuppliedInverseToleranceAndTheOriginalDefault() throws {
        let source = "matrix([[1,1],[1,v]])"
        var options: [String: JSONValue] = ["variables": .object(["v": .number(1 + 0x1p-45)]), "exponent": .number(-1)]
        XCTAssertThrowsError(try typed("power", source, options))
        options["tolerance"] = .number(1e-16)
        let inverse = try typed("inverse", source, options)
        XCTAssertEqual(try typed("power", source, options), inverse)
        XCTAssertEqual(try inverse.requireMatrix()[1, 1], .real(0x1p45))
        options["tolerance"] = .number(0)
        XCTAssertThrowsError(try typed("power", source, options))
    }

    func testBasisAndExtractionAreDiscoverableInBothMatrixForms() throws {
        let source = "[[1,2,3],[2,4,6]]"
        let values: [[Double]] = [[1,2,3],[2,4,6]]
        let descriptor = try XCTUnwrap(service.toolDescriptors.first { $0.name == "matrix" })
        let operations = try XCTUnwrap(descriptor.inputSchema["properties"]["op"]["enum"].arrayValue)
        for op in ["rows", "columns", "rowspace", "columnspace", "leftnullspace", "nullspace"] {
            XCTAssertTrue(operations.contains(.string(op)), op)
            XCTAssertTrue(MathEngine.builtinFunctionNames.contains(op), op)
            let expected = try MathEngine().evaluate("\(op)(\(source))")
            XCTAssertEqual(try typed(op, source), expected)
            let direct = try service.execute(.init(operation: "matrix", arguments: [
                "op": .string(op), "values": try .from(values)
            ]))
            let exactMatrices = try expected.requireList().map { try $0.requireMatrix() }
            let coordinates = try exactMatrices.map { try $0.values.map { try $0.map { try $0.requireReal() } } }
            if ["rows", "columns"].contains(op) {
                XCTAssertEqual(try direct.decode([Matrix].self).map(\.values), coordinates)
            } else {
                XCTAssertEqual(try direct.decode([[Double]].self), coordinates.map { $0.flatMap { $0 } })
            }
            let approximate = try typed(op, "[[v,2,3],[2,4,6]]", ["variables": .object(["v": .number(1)])])
            let matrices = try approximate.requireList().map { try $0.requireMatrix() }
            let represented = try matrices.map { try $0.values.map { try $0.map { try $0.requireReal() } } }
            XCTAssertEqual(represented, coordinates)
        }
    }
}
