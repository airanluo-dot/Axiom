import Foundation
import AxiomMath

/// Source-level native extension interfaces: no UI or transport-specific engine.
public protocol MathFunctionModule: Sendable {
    var identifier: String { get }
    func install(into engine: inout MathEngine) throws
}
public protocol AlgorithmModule: Sendable {
    var descriptor: ToolDescriptor { get }
    func execute(arguments: [String: JSONValue]) throws -> JSONValue
}
public protocol DataImporterModule: Sendable {
    var identifier: String { get }
    var supportedExtensions: Set<String> { get }
    func importData(_ data: Data) throws -> JSONValue
}

public struct FunctionPluginManifest: Codable, Sendable {
    public struct Function: Codable, Sendable {
        public var name: String
        public var parameters: [String]
        public var expression: String
        public init(name: String, parameters: [String], expression: String) { self.name = name; self.parameters = parameters; self.expression = expression }
    }
    public var schemaVersion: Int
    public var identifier: String
    public var version: String
    public var license: String
    public var functions: [Function]
    public init(schemaVersion: Int = 1, identifier: String, version: String, license: String, functions: [Function]) {
        self.schemaVersion = schemaVersion; self.identifier = identifier; self.version = version; self.license = license; self.functions = functions
    }
    public func install(into engine: inout MathEngine) throws {
        try engine.defineAll(validatedFunctions())
    }
    public func validatedFunctions() throws -> [UserFunctionSource] {
        guard schemaVersion == 1, !identifier.isEmpty, !license.isEmpty, Set(functions.map(\.name)).count == functions.count else { throw AutomationError.invalidArgument("Invalid function plug-in manifest") }
        return functions.map { UserFunctionSource(name: $0.name, parameters: $0.parameters, expression: $0.expression) }
    }
}
