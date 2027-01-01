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

func write(_ value: JSONValue) throws {
    FileHandle.standardOutput.write(Data((try value.json(pretty: false) + "\n").utf8))
}
func request(_ source: String) throws -> AutomationRequest { try JSONDecoder().decode(AutomationRequest.self, from: Data(source.utf8)) }

do {
    var arguments = Array(CommandLine.arguments.dropFirst())
    var root: URL?
    if let index = arguments.firstIndex(of: "--root") {
        guard arguments.indices.contains(index + 1) else { throw AutomationError.invalidArgument("--root needs a directory") }
        root = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        arguments.removeSubrange(index...(index + 1))
    }
    let service = AutomationService(rootURL: root, sessions: arguments.first == "serve" ? WorkspaceSessionRegistry() : nil)
    guard let command = arguments.first else {
        print("""
        \(ReleaseVersion.current.displayName)
        Usage:
          axiom evaluate '1/3 + 1/6'
          axiom solve 'x^2-2=0'
          axiom request '{"operation":"evaluate","arguments":{"expression":"sin(pi/2)"}}'
          axiom matrix '{"op":"inverse","values":[[1,2],[3,4]]}'
          axiom capabilities
          axiom serve                 # newline-delimited structured requests on stdin
          axiom --root DIRECTORY ...  # optional explicit file-access scope
          axiom --version
        Native app: open Axiom.app. MCP: axiom-mcp --root DIRECTORY.
        """)
        exit(0)
    }
    if command == "--version" || command == "version" {
        try write(.object(["version": .string(ReleaseVersion.current.semver), "build": .string(ReleaseVersion.current.buildNumber), "displayName": .string(ReleaseVersion.current.displayName)]))
    } else if command == "studio" {
        let studio = try DesktopStudio(rootURL: root)
        while let line = readLine() {
            do { FileHandle.standardOutput.write(try await studio.respond(line)) }
            catch { try write(.object(["ok": .bool(false), "error": AutomationService.errorValue(error)])) }
        }
    } else if command == "serve" {
        while let line = readLine() {
            do { try write(.object(["ok": .bool(true), "result": try await service.executeAsync(request(line))])) }
            catch { try write(.object(["ok": .bool(false), "error": AutomationService.errorValue(error)])) }
        }
    } else {
        let remainder = arguments.dropFirst().joined(separator: " ")
        let operation: AutomationRequest
        if command == "request" {
            let input = remainder == "-" ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : remainder
            operation = try request(input)
        } else if remainder.hasPrefix("{") {
            let values = try JSONDecoder().decode([String: JSONValue].self, from: Data(remainder.utf8))
            operation = .init(operation: command, arguments: values)
        } else if ["evaluate", "parse", "simplify", "expand", "factor", "differentiate", "explain.differentiate", "integrate", "solve", "analyze", "plot2d", "plot3d"].contains(command) {
            operation = .init(operation: command, arguments: ["expression": .string(remainder)])
        } else if command == "natural" { operation = .init(operation: command, arguments: ["text": .string(remainder)]) }
        else { operation = .init(operation: command) }
        try write(await service.executeAsync(operation))
    }
} catch {
    let value = AutomationService.errorValue(error)
    let output = (try? value.json()) ?? "{\"code\":\"fatal\",\"message\":\"Error serialization failed\"}"
    FileHandle.standardError.write(Data((output + "\n").utf8))
    exit(1)
}

