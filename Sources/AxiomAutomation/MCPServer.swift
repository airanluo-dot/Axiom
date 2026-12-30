import Foundation

/// Serializes protocol output while independent tool requests run concurrently.
/// The MCP cancellation notification can arrive while a numerical worker runs.
public actor MCPServer {
    private struct Running {
        let token: UUID
        let task: Task<Void, Never>
        var cancelled: Bool
    }
    private let connection: MCPConnection
    private let output: @Sendable (JSONValue) -> Void
    private var running: [String: Running] = [:]

    public init(service: AutomationService = .init(sessions: WorkspaceSessionRegistry()), output: @escaping @Sendable (JSONValue) -> Void) {
        connection = MCPConnection(service: service)
        self.output = output
    }

    public func receive(_ request: JSONValue) {
        if request["jsonrpc"] == .string("2.0"), request.objectValue?["id"] == nil,
           request["method"] == .string("notifications/cancelled") {
            if let id = request["params"].objectValue?["requestId"], let key = Self.key(id), var item = running[key] {
                item.cancelled = true
                running[key] = item
                item.task.cancel()
            }
            return
        }
        // Validate lifecycle in arrival order, before detaching computation.
        let id: JSONValue, operation: AutomationRequest
        switch connection.route(request) {
        case .immediate(let response):
            if let response { output(response) }; return
        case .tool(let responseID, let tool): id = responseID; operation = tool
        }
        guard let key = Self.key(id) else { return }
        guard running[key] == nil else {
            output(MCPConnection.error(id: id, code: -32600, message: "Request id is already in progress"))
            return
        }
        let token = UUID(), connection = connection
        let worker = Task.detached {
            let response = await connection.executeTool(id: id, operation: operation)
            await self.finish(key: key, token: token, response: response)
        }
        running[key] = Running(token: token, task: worker, cancelled: false)
    }

    public func parseError() { output(MCPConnection.error(code: -32700, message: "Parse error")) }

    /// Allows piped requests to finish after input EOF, before the host exits.
    public func finishPendingRequests() async {
        while let task = running.values.first?.task { await task.value }
    }

    private func finish(key: String, token: UUID, response: JSONValue?) {
        guard let item = running[key], item.token == token else { return }
        running.removeValue(forKey: key)
        // The MCP specification recommends no response after cancellation.
        if !item.cancelled, let response { output(response) }
    }

    private static func key(_ id: JSONValue) -> String? {
        switch id {
        case .string, .number, .null: return try? id.json()
        default: return nil
        }
    }
}
