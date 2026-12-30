import Foundation
import AxiomVersion

/// MCP 2025-11-25 JSON-RPC lifecycle on newline-delimited stdio.
/// Lifecycle state is accessed only by route(), under its lock. Tool execution
/// happens after releasing that lock, including asynchronous native operations.
public final class MCPConnection: @unchecked Sendable {
    public static let protocolVersion = "2025-11-25"
    private var initialized = false
    private var ready = false
    private let service: AutomationService
    private let lifecycleLock = NSLock()
    public init(service: AutomationService = .init(sessions: WorkspaceSessionRegistry())) { self.service = service }

    enum Route: Sendable {
        case immediate(JSONValue?)
        case tool(JSONValue, AutomationRequest)
    }

    public func handle(_ request: JSONValue) -> JSONValue? {
        switch route(request) {
        case .immediate(let response): return response
        case .tool(let id, let operation):
            do { return try Self.toolResult(id: id, output: service.execute(operation)) }
            catch { return Self.toolFailure(id: id, error: error) }
        }
    }

    /// Stdio and native callers share this path, including asynchronous OS recognition.
    public func handleAsync(_ request: JSONValue) async -> JSONValue? {
        switch route(request) {
        case .immediate(let response): return response
        case .tool(let id, let operation):
            return await executeTool(id: id, operation: operation)
        }
    }

    func executeTool(id: JSONValue, operation: AutomationRequest) async -> JSONValue {
        do { return try Self.toolResult(id: id, output: await service.executeAsync(operation)) }
        catch { return Self.toolFailure(id: id, error: error) }
    }

    func route(_ request: JSONValue) -> Route {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        let id = request.objectValue?["id"]
        guard let object = request.objectValue, object["jsonrpc"]?.stringValue == "2.0", let method = object["method"]?.stringValue else {
            return .immediate(Self.error(id: id ?? .null, code: -32600, message: "Invalid JSON-RPC request"))
        }
        if let id, id.stringValue == nil && id.numberValue == nil && id != .null {
            return .immediate(Self.error(code: -32600, message: "Invalid request id"))
        }
        guard object["params"] == nil || object["params"]?.objectValue != nil else {
            if let id { return .immediate(Self.error(id: id, code: -32602, message: "params must be an object")) }
            return .immediate(nil)
        }
        let params = object["params"]?.objectValue ?? [:]
        guard let id else {
            if method == "notifications/initialized" && initialized { ready = true }
            return .immediate(nil)
        }
        func result(_ value: JSONValue) -> Route { .immediate(Self.result(id: id, value: value)) }
        func failure(_ code: Int, _ message: String) -> Route { .immediate(Self.error(id: id, code: code, message: message)) }
        if method == "ping" { return result(.object([:])) }
        if method == "initialize" {
            guard !initialized else { return failure(-32600, "Already initialized") }
            guard params["protocolVersion"]?.stringValue != nil, params["clientInfo"]?.objectValue != nil, params["capabilities"]?.objectValue != nil else {
                return failure(-32602, "initialize requires protocolVersion, clientInfo and capabilities")
            }
            initialized = true
            return result(.object([
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
                "serverInfo": .object(["name": .string("axiom-mcp"), "title": .string("Axiom"), "version": .string(ReleaseVersion.current.semver)]),
                "instructions": .string("Offline math and editable documents through Axiom's shared engine. Inspect convergence, residuals, domains and diagnostics. Rendered images are not editable documents. Existing file saves require revision preconditions. Recognition results require review before calculation.")
            ]))
        }
        guard initialized && ready else { return failure(-32002, "Initialize and send notifications/initialized first") }
        switch method {
        case "tools/list":
            guard params["cursor"] == nil else { return failure(-32602, "This server returns the complete list without pagination") }
            do { return result(.object(["tools": try .from(service.toolDescriptors)])) }
            catch { return failure(-32603, "Tool description encoding failed") }
        case "tools/call":
            guard let name = params["name"]?.stringValue, service.toolDescriptors.contains(where: { $0.name == name }) else {
                return failure(-32602, "Unknown tool")
            }
            guard params["arguments"] == nil || params["arguments"]?.objectValue != nil else { return failure(-32602, "arguments must be an object") }
            return .tool(id, .init(operation: name, arguments: params["arguments"]?.objectValue ?? [:]))
        default: return failure(-32601, "Method not found")
        }
    }
    private static func result(id: JSONValue, value: JSONValue) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "id": id, "result": value])
    }
    private static func toolResult(id: JSONValue, output: JSONValue) throws -> JSONValue {
        let structured = output.objectValue != nil ? output : .object(["result": output])
        return result(id: id, value: .object(["content": .array([.object(["type": .string("text"), "text": .string(try output.json())])]), "structuredContent": structured, "isError": .bool(false)]))
    }
    private static func toolFailure(id: JSONValue, error: Error) -> JSONValue {
        let detail = AutomationService.errorValue(error)
        return result(id: id, value: .object(["content": .array([.object(["type": .string("text"), "text": .string((try? detail.json()) ?? "Operation failed")])]), "structuredContent": .object(["error": detail]), "isError": .bool(true)]))
    }
    public static func error(id: JSONValue = .null, code: Int, message: String) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .number(Double(code)), "message": .string(message)])])
    }
}
