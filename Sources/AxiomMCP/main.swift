import Foundation
import AxiomAutomation
import AxiomVersion
#if canImport(Darwin)
import Darwin
#elseif os(Windows)
import ucrt
#else
import Glibc
#endif

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--version"] {
    print(ReleaseVersion.current.semver)
    exit(0)
}
var root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
if !arguments.isEmpty {
    guard arguments.count == 2, arguments[0] == "--root" else {
        FileHandle.standardError.write(Data("Usage: axiom-mcp [--root DIRECTORY]\n".utf8)); exit(2)
    }
    root = URL(fileURLWithPath: arguments[1], isDirectory: true)
}
let server = MCPServer(service: AutomationService(rootURL: root, sessions: WorkspaceSessionRegistry())) { response in
    do { FileHandle.standardOutput.write(Data((try response.json() + "\n").utf8)) }
    catch { FileHandle.standardOutput.write(Data("{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"Response encoding failed\"}}\n".utf8)) }
}
// Blocking input is kept off the main actor so native asynchronous operations
// remain free to use the system's main run loop when required.
let reader = Task.detached {
    while let line = readLine() {
        do { await server.receive(try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))) }
        catch { await server.parseError() }
    }
    await server.finishPendingRequests()
}
await reader.value
