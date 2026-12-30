import Foundation
import AxiomAutomation
import AxiomDocument
import AxiomMath

struct NativeMathToolResult: Sendable {
    let value: JSONValue
    let request: AutomationRequest
    let derivationUnavailableReason: String?
}

enum NativeMathToolRequests {
    /// Optional learning steps must not hide an available shared solution.
    /// Keep the result and actual request unchanged; absence of a derivation is
    /// separate presentation metadata, never an invented equation proof.
    static func execute(_ request: AutomationRequest,
                        using execute: (AutomationRequest) throws -> JSONValue = { try AutomationService().execute($0) }) throws -> NativeMathToolResult {
        try Task.checkCancellation()
        do {
            let value = try execute(request)
            try Task.checkCancellation()
            return NativeMathToolResult(value: value, request: request, derivationUnavailableReason: nil)
        } catch MathError.unsupported(let reason) where request.operation == "explain.solve" {
            try Task.checkCancellation()
            let solver = AutomationRequest(operation: "solve", arguments: request.arguments)
            let value = try execute(solver)
            try Task.checkCancellation()
            return NativeMathToolResult(value: value, request: solver, derivationUnavailableReason: reason)
        }
    }

    static func calculusEndpoint(_ source: String, workspace: WorkspaceDocument) throws -> JSONValue {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "−", with: "-")
        switch text {
        case "inf", "+inf", "infinity", "+infinity", "∞", "+∞", "\\infty", "+\\infty":
            return .object(["kind": .string("positiveInfinity")])
        case "-inf", "-infinity", "-∞", "-\\infty":
            return .object(["kind": .string("negativeInfinity")])
        default:
            let value = try WorkspaceEvaluator.makeEngine(workspace).0.evaluateReal(source)
            guard value.isFinite else { throw AutomationError.invalidArgument("请输入有限表达式，或明确的 +∞ / −∞。") }
            return .number(value)
        }
    }
    /// An explicitly supplied system must survive the scalar editor's stale
    /// draft. Conflicting caller inputs remain errors instead of being erased.
    static func odeArguments(_ input: [String: JSONValue], scalarSource: String, systemSelected: Bool) throws -> [String: JSONValue] {
        var result = input
        if result["expressions"] != nil {
            guard result["expression"] == nil else { throw AutomationError.invalidArgument("ODE 系统使用 expressions；不能同时填写单个 expression。") }
        } else {
            guard !systemSelected else { throw AutomationError.invalidArgument("请在参数中填写 expressions、stateNames 和 initialState。") }
            result["expression"] = .string(scalarSource)
        }
        return result
    }
}
