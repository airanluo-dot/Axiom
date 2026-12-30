import Foundation
import AxiomVersion

/// MCP 2025-11-25 JSON-RPC lifecycle on newline-delimited stdio.
public struct MCPConnection: Sendable {
    public static let protocolVersion = "2025-11-25"
    private var initialized = false
    private var ready = false
    private let service: AutomationService
    public init(service: AutomationService = .init(sessions: WorkspaceSessionRegistry())) { self.service = service }

    public mutating func handle(_ request: JSONValue) -> JSONValue? {
        let id = request.objectValue?["id"]
        guard let object = request.objectValue, object["jsonrpc"]?.stringValue == "2.0", let method = object["method"]?.stringValue else {
            return Self.error(id: id ?? .null, code: -32600, message: "Invalid JSON-RPC request")
        }
        if let id, id.stringValue == nil && id.numberValue == nil && id != .null { return Self.error(id: .null, code: -32600, message: "Invalid request id") }
        let params = object["params"]?.objectValue ?? [:]
        if id == nil {
            if method == "notifications/initialized" && initialized { ready = true }
            return nil
        }
        let responseID = id ?? .null
        func result(_ value: JSONValue) -> JSONValue { .object(["jsonrpc": .string("2.0"), "id": responseID, "result": value]) }
        if method == "ping" { return result(.object([:])) }
        if method == "initialize" {
            guard !initialized else { return Self.error(id: responseID, code: -32600, message: "Already initialized") }
            guard params["protocolVersion"]?.stringValue != nil, params["clientInfo"]?.objectValue != nil, params["capabilities"]?.objectValue != nil else {
                return Self.error(id: responseID, code: -32602, message: "initialize requires protocolVersion, clientInfo and capabilities")
            }
            initialized = true
            return result(.object([
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
                "serverInfo": .object(["name": .string("axiom-mcp"), "title": .string("Axiom"), "version": .string(ReleaseVersion.current.semver)]),
                "instructions": .string("Offline math and editable documents through Axiom's shared engine. Inspect returned convergence, residuals, domains and diagnostics. Rendered images are not editable documents. Existing file saves require revision preconditions.")
            ]))
        }
        guard initialized && ready else { return Self.error(id: responseID, code: -32002, message: "Initialize and send notifications/initialized first") }
        switch method {
        case "tools/list":
            if params["cursor"] != nil { return Self.error(id: responseID, code: -32602, message: "This server returns the complete list without pagination") }
            do { return result(.object(["tools": try .from(service.toolDescriptors)])) }
            catch { return Self.error(id: responseID, code: -32603, message: "Tool description encoding failed") }
        case "tools/call":
            guard let name = params["name"]?.stringValue, service.toolDescriptors.contains(where: { $0.name == name }) else {
                return Self.error(id: responseID, code: -32602, message: "Unknown tool")
            }
            guard params["arguments"] == nil || params["arguments"]?.objectValue != nil else { return Self.error(id: responseID, code: -32602, message: "arguments must be an object") }
            do {
                let output = try service.execute(.init(operation: name, arguments: params["arguments"]?.objectValue ?? [:]))
                let structured = output.objectValue != nil ? output : .object(["result": output])
                return result(.object(["content": .array([.object(["type": .string("text"), "text": .string(try output.json())])]), "structuredContent": structured, "isError": .bool(false)]))
            } catch {
                let detail = AutomationService.errorValue(error)
                return result(.object(["content": .array([.object(["type": .string("text"), "text": .string((try? detail.json()) ?? "Operation failed")])]), "structuredContent": .object(["error": detail]), "isError": .bool(true)]))
            }
        default: return Self.error(id: responseID, code: -32601, message: "Method not found")
        }
    }
    public static func error(id: JSONValue = .null, code: Int, message: String) -> JSONValue {
        .object(["jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .number(Double(code)), "message": .string(message)])])
    }
}

