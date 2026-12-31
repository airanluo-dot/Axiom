import Foundation
import AxiomMath
import AxiomNumerics
import AxiomPlot
import AxiomGeometry
import AxiomDocument
import AxiomRecognition
import AxiomVersion

public struct AutomationRequest: Codable, Sendable {
    public var operation: String
    public var arguments: [String: JSONValue]
    public init(operation: String, arguments: [String: JSONValue] = [:]) { self.operation = operation; self.arguments = arguments }
}

/// All external adapters call this dispatcher; no UI-only mathematics exists.
public struct AutomationService: Sendable {
    public let rootURL: URL?
    private let selectedRoot: URL?
    private let modules: [String: any AlgorithmModule]
    private let plotModules: [String: any PlotAlgorithmModule]
    let importers: [String: any DataImporterModule]
    let mathModules: [any MathFunctionModule]
    let sessions: WorkspaceSessionRegistry?
    public init(rootURL: URL? = nil, modules: [any AlgorithmModule] = [], mathModules: [any MathFunctionModule] = [], plotModules: [any PlotAlgorithmModule] = [], importers: [any DataImporterModule] = [], sessions: WorkspaceSessionRegistry? = nil) {
        self.selectedRoot = rootURL?.absoluteURL
        self.rootURL = rootURL?.standardizedFileURL.resolvingSymlinksInPath()
        self.modules = Dictionary(modules.map { ($0.descriptor.name, $0) }, uniquingKeysWith: { _, last in last })
        self.mathModules = mathModules
        self.plotModules = Dictionary(plotModules.map { ($0.descriptor.name, $0) }, uniquingKeysWith: { _, last in last })
        self.importers = Dictionary(importers.map { ($0.identifier, $0) }, uniquingKeysWith: { _, last in last })
        self.sessions = sessions
    }
    public var toolDescriptors: [ToolDescriptor] {
        let names = Set(modules.keys).union(plotModules.keys)
        let builtins = ToolRegistry.tools + (sessions == nil ? [] : ToolRegistry.sessionTools) + (AxiomRecognitionEngine.isAvailable ? ToolRegistry.recognitionTools : [])
        var custom = plotModules.mapValues(\.descriptor)
        custom.merge(modules.mapValues(\.descriptor)) { _, algorithm in algorithm }
        return builtins.filter { !names.contains($0.name) } + custom.values.sorted { $0.name < $1.name }
    }
    /// Native recognition is asynchronous. Both the CLI/MCP adapters and native
    /// callers use this entry point when an operation can require an OS actor.
    public func executeAsync(_ request: AutomationRequest) async throws -> JSONValue {
        try Task.checkCancellation()
        if let module = modules[request.operation] { return try module.execute(arguments: request.arguments) }
        if request.operation == "recognize" { return try await recognizeOperation(request.arguments) }
        if request.operation == "batch" {
            let items = try BatchOperations.items(request.arguments)
            var results: [JSONValue] = []
            results.reserveCapacity(items.count)
            for (offset, input) in items.enumerated() {
                try Task.checkCancellation()
                do {
                    let item = try BatchOperations.decode(input)
                    results.append(BatchOperations.success(try await executeAsync(item)))
                } catch {
                    results.append(try BatchOperations.failure(error, offset: offset))
                }
            }
            return try BatchOperations.response(results)
        }
        return try execute(request)
    }
    public func execute(_ request: AutomationRequest) throws -> JSONValue {
        let a = request.arguments
        if let module = modules[request.operation] { return try module.execute(arguments: a) }
        if let module = plotModules[request.operation] {
            let document = try workspace(a)
            let context = try WorkspaceEvaluator.makeEngine(document, mathModules: mathModules).0
            return try module.plot(in: document, engine: context, arguments: a)
        }
        if request.operation.hasPrefix("session.") { return try sessionOperation(request) }
        switch request.operation {
        case "recognize": throw AutomationError.notSupported("Native recognition is asynchronous. Use executeAsync, the CLI, or MCP.")
        case "learning.terms": return try learningTerms(a)
        case "version": return try .from(ReleaseVersion.current)
        case "licenses": return .object(["text": .string(AxiomThirdPartyNotices.text)])
        case "schema":
            guard let name = DocumentSchemas.Name(rawValue: try a.string("name", default: "workspace")) else { throw AutomationError.invalidArgument("Unknown schema name") }
            return try JSONDecoder().decode(JSONValue.self, from: DocumentSchemas.data(for: name))
        case "capabilities":
            let importerDetails: [JSONValue] = importers.values.sorted { $0.identifier < $1.identifier }.map { .object(["identifier": .string($0.identifier), "extensions": .array($0.supportedExtensions.sorted().map(JSONValue.string))]) }
            return .object([
                "version": .string(ReleaseVersion.current.semver),
                "documentSchema": .number(Double(WorkspaceDocument.currentSchemaVersion)), "offline": .bool(true),
                "tools": try .from(toolDescriptors), "importers": .array(importerDetails),
                "mathFunctions": try .from(engine([:]).functionNames.sorted()),
                "nativeMath": try .from(NativeMathBackendInfo.current),
                "arithmetic": .string("GMP arbitrary-size exact rationals and typed rational matrices; MPFR elementary functions under the existing adaptive 1...256-place decimal context; SymEngine exact rational polynomial powers; IEEE 754 binary64 numerical algorithms")
            ])
        case "evaluate":
            // Only the high-precision evaluator consumes definitions as
            // source. Previews also carry digits to other operations whose
            // ordinary engines must still have the document's actual values.
            let digits = try a["digits"] == nil ? nil : a.integer("digits", range: 1...256)
            let engine = try engine(a, deferScalarDefinitions: digits != nil)
            let source = try a.string("expression")
            if let digits {
                let bindings = a["decimalBindings"]?.objectValue ?? [:]
                let decimals = try bindings.mapValues { item -> String in
                    guard let value = item.stringValue else { throw AutomationError.invalidArgument("decimalBindings values must be decimal strings") }; return value
                }
                var definitions: [String: String] = [:]
                if let document = a["document"] { definitions = WorkspaceEvaluator.sourceDefinitions(try document.decode(WorkspaceDocument.self).validated()) }
                if let supplied = a["definitions"] {
                    guard let object = supplied.objectValue else { throw AutomationError.invalidArgument("definitions must map names to expression strings") }
                    for (name, value) in object {
                        guard let expression = value.stringValue else { throw AutomationError.invalidArgument("definitions values must be expression strings") }
                        definitions[name] = expression
                    }
                }
                var structuredEngine = engine
                for (name, decimal) in decimals { structuredEngine.setVariable(name: name, value: .exact(try Rational(decimal: decimal))) }
                if let value = try WorkspaceEvaluator.structuredValue(source, engine: structuredEngine, definitions: definitions) {
                    return .object([
                        "value": try .from(value), "text": .string(WorkspaceEvaluator.display(value)), "exact": .bool(value.isExact),
                        "arithmetic": .string(value.isExact ? "exact-rational" : "binary64-real-or-complex"),
                        "notes": .array([.string("The decimal-place setting applies to scalar decimal calculations; structured values retain their declared typed arithmetic.")])
                    ])
                }
                return try .from(engine.highPrecision(source, digits: digits, bindings: decimals, definitions: definitions))
            }
            guard a["definitions"] == nil && a["decimalBindings"] == nil else { throw AutomationError.invalidArgument("Decimal bindings and definitions require digits=1...256") }
            let value = try engine.evaluate(source, variables: a.variables())
            let documentPrecision = try a["document"]?.decode(WorkspaceDocument.self).settings.precision ?? 15
            let precision = try a.integer("displayPrecision", default: min(15, documentPrecision), range: 1...15)
            let exact = value.isExact
            return .object(["value": try .from(value), "text": .string(WorkspaceEvaluator.display(value, precision: precision)), "exact": .bool(exact)])
        case "parse": return try .from(engine(a).parse(a.string("expression")))
        case "simplify": return try symbolic(engine(a).simplify(a.string("expression")))
        case "expand": return try symbolic(engine(a).expand(a.string("expression")))
        case "factor": return try symbolic(engine(a).factor(a.string("expression"), variable: a.string("variable", default: "x")))
        case "differentiate":
            return try symbolic(engine(a).derivative(a.string("expression"), variable: a.string("variable", default: "x")))
        case "explain.differentiate":
            return try .from(engine(a).explainDerivative(a.string("expression"), variable: a.string("variable", default: "x")))
        case "explain.algebra":
            return try .from(engine(a).explainAlgebra(a.string("expression"), operation: a.string("op", default: "simplify"), variable: a.string("variable", default: "x")))
        case "explain.solve":
            return try .from(engine(a).explainSolve(a.string("expression"), variable: a.string("variable", default: "x"), interval: interval(a)))
        case "integrate":
            let e = try engine(a), expression = try a.string("expression"), variable = try a.string("variable", default: "x")
            if a["lower"] != nil || a["upper"] != nil {
                let result = try e.integrateFinite(expression, variable: variable, lower: a.number("lower"), upper: a.number("upper"),
                    tolerance: a.number("tolerance", default: 1e-9),
                    maximumEvaluations: a.integer("maximumEvaluations", default: 500_000, range: 1...500_000))
                switch result {
                case .scalar(let scalar): return try .from(scalar)
                case .matrix(let matrix): return try .from(matrix)
                }
            }
            var result = try symbolic(e.integrateSymbolically(expression, variable: variable)).objectValue ?? [:]
            result["integrationConstant"] = .string("C"); return .object(result)
        case "integrate.improper": return try improperIntegralOperation(a)
        case "limit.analyze": return try limitAnalysisOperation(a)
        case "solve":
            return try .from(engine(a).solve(a.string("expression"), variable: a.string("variable", default: "x"), interval: interval(a)))
        case "solve.system": return try solveSystem(a)
        case "limit":
            guard let side = MathEngine.LimitSide(rawValue: try a.string("side", default: "both")) else { throw AutomationError.invalidArgument("side must be left, right or both") }
            return try .from(engine(a).limit(a.string("expression"), variable: a.string("variable", default: "x"), approaching: a.number("point"), side: side, tolerance: a.number("tolerance", default: 1e-8)))
        case "series":
            return try symbolic(engine(a).series(a.string("expression"), variable: a.string("variable", default: "x"), about: a.number("point", default: 0), order: a.integer("order", default: 5, range: 0...20)))
        case "series.analyze": return try seriesAnalysisOperation(a)
        case "ode": return try odeOperation(a)
        case "ode.document": return try odeDocumentOperation(a)
        case "analyze": return try analyze(a)
        case "matrix": return try matrixOperation(a)
        case "statistics": return try statisticsOperation(a)
        case "statistics.diagram": return try inferenceDiagramOperation(a)
        case "statistics.chart": return try tableChartOperation(a)
        case "distribution": return try distributionOperation(a)
        case "regression": return try regressionOperation(a)
        case "regression.fit": return try inlineRegressionOperation(a)
        case "plot2d": return try plot2DOperation(a)
        case "plot.colors": return try plotColorsOperation(a)
        case "plot.primitives": return try primitivePlotOperation(a)
        case "plot.interaction", "plot.drag", "plot.click": return try plotInteractionOperation(request)
        case "slider.resolve", "slider.advance": return try sliderOperation(request)
        case "camera.get", "camera.set", "camera.reset", "camera.move": return try cameraOperation(request)
        case "plot3d": return try plot3DOperation(a)
        case "geometry": return try geometryOperation(a)
        case "convert": return try UnitConversions.convert(a)
        case "document.move", "document.copy", "document.trash", "directory.create", "directory.list": return try fileOperation(request)
        case "document.create", "document.open", "document.save", "document.edit", "document.evaluate", "document.search", "document.list", "document.action": return try documentOperation(request)
        case "import": return try importOperation(a)
        case "export": return try exportOperation(a)
        case "natural", "natural.interpret":
            if a["digits"] != nil { _ = try a.integer("digits", range: 1...256) }
            var interpreted = try NaturalLanguageInterpreter.interpret(a.string("text"), evaluateScalar: { source in
                try engine(a).evaluateReal(source)
            })
            // Natural-language input changes the operation and its explicit
            // expression, never the document or calculation context. Parsed
            // arguments take precedence over stale input fields.
            interpreted.arguments = a.filter { $0.key != "text" }.merging(interpreted.arguments) { _, parsed in parsed }
            if request.operation == "natural.interpret" { return try .from(interpreted) }
            return try execute(interpreted)
        case "batch":
            let items = try BatchOperations.items(a)
            let results = try items.enumerated().map { offset, input -> JSONValue in
                try Task.checkCancellation()
                do { return BatchOperations.success(try execute(BatchOperations.decode(input))) }
                catch { return try BatchOperations.failure(error, offset: offset) }
            }
            return try BatchOperations.response(results)
        default: throw AutomationError.unknownOperation(request.operation)
        }
    }
    func engine(_ args: [String: JSONValue], deferScalarDefinitions: Bool = false) throws -> MathEngine {
        var engine: MathEngine
        if let document = args["document"] { engine = try WorkspaceEvaluator.makeEngine(document.decode(WorkspaceDocument.self).validated(), mathModules: mathModules, deferScalarDefinitions: deferScalarDefinitions).0 }
        else {
            let angle = try args.string("angleMode", default: "radians")
            guard ["radians", "degrees"].contains(angle) else { throw AutomationError.invalidArgument("angleMode must be radians or degrees") }
            engine = MathEngine(angleMode: angle == "degrees" ? .degrees : .radians)
            NumericalFunctionBridge.install(into: &engine)
            for module in mathModules { try module.install(into: &engine) }
        }
        for (key, value) in try WorkspaceEvaluator.canonicalVariables(args.variables()) { engine.setVariable(name: key, value: .real(value)) }
        if let input = args["randomSeed"] {
            engine.randomSeed = try Self.simulationSeed(input)
        }
        var definitions: [UserFunctionSource] = []
        if let functions = args["functions"]?.arrayValue {
            for item in functions {
                let function = try item.decode(FunctionPluginManifest.Function.self)
                definitions.append(.init(name: function.name, parameters: function.parameters, expression: function.expression))
            }
        }
        if let plugins = args["plugins"]?.arrayValue {
            for item in plugins { definitions.append(contentsOf: try item.decode(FunctionPluginManifest.self).validatedFunctions()) }
        }
        try engine.defineAll(definitions)
        return engine
    }
    static func simulationSeed(_ input: JSONValue) throws -> UInt64 {
        if let text = input.stringValue, !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), let seed = UInt64(text) { return seed }
        if let value = input.numberValue, value <= 9_007_199_254_740_991, let seed = UInt64(exactly: value) { return seed }
        throw AutomationError.invalidArgument("A simulation seed must be decimal UInt64 text or an exactly representable nonnegative JSON integer")
    }
    func interval(_ a: [String: JSONValue], defaultLower: Double = -100, defaultUpper: Double = 100) throws -> ClosedRange<Double> {
        let lower = try a.number("lower", default: defaultLower), upper = try a.number("upper", default: defaultUpper)
        guard lower < upper else { throw AutomationError.invalidArgument("lower must be less than upper") }
        return lower...upper
    }
    func symbolic(_ expression: MathExpression) throws -> JSONValue { .object(["expression": .string(expression.description), "ast": try .from(expression)]) }
    /// Never use the displayed name as authorization. A path containing ".."
    /// depends on link expansion order, so report its resolved location.
    func listingRoot(_ path: String) throws -> DirectoryListingRoot {
        let directory = try resolvedURL(path)
        #if os(Windows)
        return DirectoryListingRoot(directory: directory, requested: directory)
        #else
        let components = (path as NSString).pathComponents
        if components.contains("..") {
            return DirectoryListingRoot(directory: directory, requested: directory)
        }
        var requested: URL
        if (path as NSString).isAbsolutePath {
            requested = URL(fileURLWithPath: "/", isDirectory: true)
        } else {
            requested = selectedRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        }
        for part in components where part != "/" && part != "." && !part.isEmpty {
            requested.appendPathComponent(part, isDirectory: true)
        }
        // A selected directory link may have been retargeted since this
        // service was initialized. Never return paths below a different root.
        guard try resolvedURL(requested.path).path == directory.path else {
            throw AutomationError.invalidArgument("The selected directory changed during listing")
        }
        return DirectoryListingRoot(directory: directory, requested: requested)
        #endif
    }

    func resolvedURL(_ path: String, preserveDestinationName: Bool = false) throws -> URL {
        #if os(Windows)
        guard let url = try WindowsWorkspacePath.resolve(path, root: rootURL, preserveName: preserveDestinationName) else {
            throw AutomationError.pathOutsideRoot(path)
        }
        return url
        #else
        let baseURL = try Self.resolveSymbolicComponents(rootURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true))
        let candidate = (path as NSString).isAbsolutePath ? URL(fileURLWithPath: path) : baseURL.appendingPathComponent(path)
        let url = try Self.resolveSymbolicComponents(candidate, preserveDestinationName: preserveDestinationName)
        if rootURL != nil {
            let base = baseURL.path
            guard url.path == base || url.path.hasPrefix(base == "/" ? "/" : base + "/") else { throw AutomationError.pathOutsideRoot(path) }
        }
        return url
        #endif
    }

    /// Resolve existing symlink components even when the final file does not
    /// exist yet. Foundation's whole-path resolver can leave that prefix intact.
    private static func resolveSymbolicComponents(_ input: URL, preserveDestinationName: Bool = false) throws -> URL {
        var remaining = input.pathComponents.filter { $0 != "/" }
        var result = URL(fileURLWithPath: "/", isDirectory: true)
        var links = 0
        while !remaining.isEmpty {
            let component = remaining.removeFirst()
            if component == "." || component.isEmpty { continue }
            if component == ".." { result.deleteLastPathComponent(); continue }
            let next = result.appendingPathComponent(component)
            // A new file or directory must claim this exact directory entry.
            // Resolve its parent for root validation, but let the writer see
            // an occupied final name even when its link target is missing.
            if preserveDestinationName && remaining.isEmpty { return next }
            if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: next.path) {
                links += 1
                guard links <= 64 else { throw AutomationError.invalidArgument("Too many symbolic links in file path") }
                let target = (destination as NSString).pathComponents
                if (destination as NSString).isAbsolutePath { result = URL(fileURLWithPath: "/", isDirectory: true) }
                remaining = target.filter { $0 != "/" } + remaining
            } else { result = next }
        }
        return result
    }
    public static func errorValue(_ error: Error) -> JSONValue {
        if let failure = (error as? DocumentError) ?? DocumentCodec.versionDiagnostic(for: error) {
            switch failure {
            case .unsupportedVersion(let actual):
                return .object(["code": .string("unsupported_document_version"),
                                "message": .string(failure.localizedDescription),
                                "foundVersion": .string(String(actual)),
                                "supportedVersion": .number(Double(WorkspaceDocument.currentSchemaVersion))])
            case .invalidVersionHeader:
                return .object(["code": .string("invalid_document_version"),
                                "message": .string(failure.localizedDescription), "field": .string("schemaVersion")])
            default: break
            }
        }
        if let failure = error as? AutomationError, case .exclusiveArguments(let names) = failure {
            return .object(["code": .string("invalid_argument"), "message": .string(failure.localizedDescription),
                            "arguments": .array(names.map(JSONValue.string))])
        }
        if let e = error as? MathError {
            var value: [String: JSONValue] = ["code": .string(e.code), "message": .string(e.localizedDescription)]
            if let span = e.sourceSpan { value["sourceRange"] = .object(["start": .number(Double(span.start)), "end": .number(Double(span.end)), "unit": .string("utf8")]) }
            return .object(value)
        }
        return .object(["code": .string("operation_error"), "message": .string(error.localizedDescription)])
    }
}

