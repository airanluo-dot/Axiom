import Foundation
import AxiomAutomation
import AxiomVersion
#if canImport(Darwin)
import Darwin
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
var connection = MCPConnection(service: AutomationService(rootURL: root, sessions: WorkspaceSessionRegistry()))
while let line = readLine() {
    let response: JSONValue?
    do { response = await connection.handleAsync(try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))) }
    catch { response = MCPConnection.error(code: -32700, message: "Parse error") }
    if let response {
        do { FileHandle.standardOutput.write(Data((try response.json() + "\n").utf8)) }
        catch { FileHandle.standardOutput.write(Data("{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"Response encoding failed\"}}\n".utf8)) }
    }
}
