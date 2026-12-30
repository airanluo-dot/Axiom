import Foundation
import AxiomAutomation
import AxiomDocument

enum NativeMathToolRequests {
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
