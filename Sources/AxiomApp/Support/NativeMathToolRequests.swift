#if os(macOS)
import AxiomAutomation

enum NativeMathToolRequests {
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
#endif
