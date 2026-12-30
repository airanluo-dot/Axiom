import Foundation

public struct ToolDescriptor: Codable, Sendable {
    public var name: String
    public var title: String
    public var description: String
    public var inputSchema: JSONValue
    public var annotations: JSONValue
    public init(name: String, title: String, description: String, inputSchema: JSONValue, annotations: JSONValue = .object([:])) {
        self.name = name; self.title = title; self.description = description; self.inputSchema = inputSchema; self.annotations = annotations
    }
}

public enum ToolRegistry {
    static let string: JSONValue = .object(["type": .string("string")])
    static let number: JSONValue = .object(["type": .string("number")])
    static let boolean: JSONValue = .object(["type": .string("boolean")])
    static let object: JSONValue = .object(["type": .string("object")])
    static let numbers: JSONValue = .object(["type": .string("array"), "items": number])
    static let strings: JSONValue = .object(["type": .string("array"), "items": string])
    static let matrix: JSONValue = .object(["type": .string("array"), "items": numbers])
    static func enumeration(_ values: [String]) -> JSONValue { .object(["type": .string("string"), "enum": .array(values.map(JSONValue.string))]) }
    static func schema(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        .object(["type": .string("object"), "properties": .object(properties), "required": .array(required.map(JSONValue.string)), "additionalProperties": .bool(false)])
    }
    static let common: [String: JSONValue] = ["expression": string, "variable": string, "variables": .object(["type": .string("object"), "additionalProperties": number]), "angleMode": enumeration(["radians", "degrees"]), "document": object, "functions": .object(["type": .string("array"), "items": object]), "plugins": .object(["type": .string("array"), "items": object])]
    static func tool(_ name: String, _ description: String, properties: [String: JSONValue] = [:], required: [String] = [], math: Bool = false, writes: Bool = false) -> ToolDescriptor {
        var p = math ? common : [:]; p.merge(properties) { _, new in new }
        return .init(name: name, title: "Axiom · " + name, description: description, inputSchema: schema(p, required: required), annotations: .object(["readOnlyHint": .bool(!writes), "destructiveHint": .bool(writes), "idempotentHint": .bool(!writes), "openWorldHint": .bool(false)]))
    }
    public static let tools: [ToolDescriptor] = [
        tool("version", "Read the single-source Axiom release and build metadata."),
        tool("schema", "Read a complete bundled JSON Schema offline, matching the canonical open document, geometry, stroke or function-plugin format.", properties: ["name": enumeration(["workspace", "geometry", "strokes", "function-plugin"])]),
        tool("capabilities", "List real operations, input schemas and precision semantics."),
        tool("evaluate", "Evaluate exact rational/complex functions, or supply digits=1...256 for actual arbitrary-decimal scalar computation. Decimal definitions retain source precision across dependencies.", properties: ["digits": number, "displayPrecision": number, "decimalBindings": object, "definitions": object], required: ["expression"], math: true),
        tool("parse", "Parse supported Unicode/LaTeX to a serializable expression AST with errors located in the source.", required: ["expression"], math: true),
        tool("simplify", "Simplify using implemented algebraic rules, preserving undefined subexpressions.", required: ["expression"], math: true),
        tool("expand", "Distribute products and bounded nonnegative integer powers.", required: ["expression"], math: true),
        tool("factor", "Factor supported univariate polynomials using exact arithmetic; unsupported forms produce a diagnostic.", required: ["expression"], math: true),
        tool("differentiate", "Symbolically differentiate supported elementary expressions.", required: ["expression"], math: true),
        tool("explain.differentiate", "Return actual symbolic differentiation rules, subexpression locations and Chinese/English explanations from the same mathematical engine.", required: ["expression"], math: true),
        tool("explain.algebra", "Trace actual simplification, distribution or rational-root factorization steps with Chinese/English rules and preserved domain restrictions.", properties: ["op": enumeration(["simplify", "expand", "factor"])], required: ["expression"], math: true),
        tool("explain.solve", "Explain exact real linear/quadratic equation transformations, then verify the shared solver's candidates in the original domain and requested interval.", properties: ["lower": number, "upper": number], required: ["expression"], math: true),
        tool("integrate", "Find a supported antiderivative or use adaptive numerical integration when lower/upper are supplied.", properties: ["lower": number, "upper": number, "tolerance": number], required: ["expression"], math: true),
        tool("solve", "Solve supported polynomial equations exactly or find validated numerical candidates within a finite interval. An undetermined result is not proof of no solutions.", properties: ["lower": number, "upper": number], required: ["expression"], math: true),
        tool("solve.system", "Solve structurally affine real equation systems with exact rational or scaled numerical row reduction. Nonlinear systems require initial values and return only a checked local candidate or undetermined result.", properties: ["equations": strings, "unknowns": strings, "initial": numbers, "tolerance": number, "maxIterations": number], required: ["equations", "unknowns"], math: true),
        tool("limit", "Estimate a finite one-sided or two-sided limit; numerical convergence is not a proof.", properties: ["point": number, "side": enumeration(["left", "right", "both"]), "tolerance": number], required: ["expression", "point"], math: true),
        tool("series", "Build a finite Taylor polynomial from symbolic derivatives.", properties: ["point": number, "order": number], required: ["expression"], math: true),
        tool("ode", "Solve a scalar initial-value ODE dy/dx=f(x,y) with RK4.", properties: ["x0": number, "y0": number, "upper": number, "steps": number], required: ["expression", "y0", "upper"], math: true),
        tool("analyze", "Return structural domain conditions, interval root and stationary candidates, and diagnostics without claiming completeness.", properties: ["lower": number, "upper": number], required: ["expression"], math: true),
        tool("matrix", "Typed matrix expressions preserve exact rationals for arithmetic, inverse, row reduction and linear systems. Numerical decompositions identify binary64 conversion. Legacy values input is binary64.", properties: ["op": enumeration(["identity", "determinant", "det", "inverse", "transpose", "rref", "rank", "solve", "nullspace", "eigen", "eigenSymmetric", "svd", "pseudoinverse", "leastSquares", "add", "subtract", "multiply", "scale", "power", "trace"]), "values": matrix, "other": matrix, "rhs": numbers, "scalar": number, "otherExpression": string, "scalarExpression": string, "rhsExpression": string, "exponent": number, "size": number, "tolerance": number], math: true),
        tool("statistics", "Descriptive statistics, plots, regressions-independent inference, Wilson intervals and chi-square tests. See API documentation for statistical assumptions.", properties: ["op": string, "data": numbers, "x": numbers, "y": numbers, "values": matrix, "expected": numbers, "sample": boolean, "probability": number, "bins": number, "binWidth": number, "alignment": enumeration(["center", "left"]), "scale": enumeration(["count", "relative", "density"]), "position": enumeration(["exact", "binned"]), "excludeOutliers": boolean, "verticalOffset": number, "boxHeight": number, "null": number, "sigma": number, "sigmaX": number, "sigmaY": number, "confidence": number, "alternative": enumeration(["twoSided", "less", "greater"]), "equalVariances": boolean, "successes": number, "trials": number, "successesX": number, "trialsX": number, "successesY": number, "trialsY": number, "estimatedParameters": number]),
        tool("statistics.chart", "Calculate a persisted table chart using the same histogram, dot-plot and Moore–McCabe box-plot data as native editing and exports.", properties: ["table": object, "document": object, "path": string, "blockID": string]),
        tool("distribution", "Evaluate probability density/mass, CDF, quantile, interval probability or deterministic seeded samples.", properties: ["name": enumeration(["normal", "t", "chiSquare", "uniform", "binomial", "poisson", "geometric", "exponential", "gamma", "beta", "f", "discrete"]), "op": enumeration(["pdf", "pmf", "cdf", "quantile", "inversecdf", "probability", "sample", "summary"]), "x": number, "p": number, "mean": number, "sd": number, "df": number, "shift": number, "scale": number, "df1": number, "df2": number, "minimum": number, "maximum": number, "trials": number, "probability": number, "rate": number, "shape": number, "alpha": number, "beta": number, "values": numbers, "weights": numbers, "lower": number, "upper": number, "seed": number, "count": number], required: ["name"]),
        tool("regression", "Fit linear/polynomial models using QR, or a custom model using local Levenberg-Marquardt. Custom convergence is local.", properties: ["op": enumeration(["linear", "polynomial", "custom"]), "x": numbers, "y": numbers, "degree": number, "parameters": strings, "initial": numbers], required: ["x", "y"], math: true),
        tool("plot2d", "Sample shared explicit, polar, parametric, implicit or inequality algorithms. Segments preserve detected discontinuities.", properties: ["bounds": object, "samples": number, "resolution": number], required: ["expression"], math: true),
        tool("plot3d", "Build actual 3D mesh, curve, spatial region, tangent plane, cross-section or surface of revolution.", properties: ["kind": enumeration(["surface", "implicit", "parametric", "curve", "region", "tangent", "section", "revolution"]), "bounds": object, "samples": number, "resolution": number, "lower": number, "upper": number, "x": number, "y": number, "z": number, "axis": enumeration(["x", "y", "z"]), "value": number], required: ["expression"], math: true),
        tool("geometry", "Evaluate/measure dynamic constructions, intersect objects, move/append nodes or solve constraints. conicIntersections accepts first/second conics and returns numerical residuals; other operations require geometry.", properties: ["geometry": object, "op": enumeration(["evaluate", "measure", "intersections", "conicIntersections", "constraints", "residuals", "move", "append"]), "node": object, "id": string, "firstID": string, "secondID": string, "first": object, "second": object, "measurement": enumeration(["area", "length", "perimeter"]), "x": number, "y": number, "iterations": number, "tolerance": number]),
        tool("convert", "Convert dimensionally compatible named units, including affine temperature units.", properties: ["value": number, "from": string, "to": string], required: ["value", "from", "to"]),
        tool("document.create", "Create a versioned, editable JSON math document; optionally save a new file without overwriting.", properties: ["title": string, "path": string, "blocks": .object(["type": .string("array"), "items": object])], writes: true),
        tool("document.open", "Read and validate an Axiom document.", properties: ["path": string], required: ["path"]),
        tool("document.save", "Atomically save a document, requiring expectedRevision to replace an existing file.", properties: ["path": string, "document": object, "expectedRevision": string], required: ["path", "document"], writes: true),
        tool("document.edit", "Append/replace/remove/reorder blocks, rename, change settings or set variables using the shared document model.", properties: ["path": string, "document": object, "expectedRevision": string, "action": enumeration(["append", "replace", "remove", "move", "rename", "setVariable", "settings"]), "block": object, "id": string, "from": number, "to": number, "title": string, "name": string, "value": number, "settings": object], required: ["action"], writes: true),
        tool("document.action", "Perform simultaneous variable updates such as a -> a+1; b -> 2*a using the current workspace.", properties: ["path": string, "document": object, "expression": string, "expectedRevision": string], required: ["expression"], writes: true),
        tool("document.evaluate", "Recalculate the shared variable/function dependency graph and expressions.", properties: ["path": string, "document": object]),
        tool("document.search", "Search notes, expression source and table contents.", properties: ["path": string, "document": object, "query": string], required: ["query"]),
        tool("document.list", "List Axiom files under the requested directory.", properties: ["path": string]),
        tool("import", "Import complete editable documents, local function manifests, or an installed data importer; image/PDF assets remain rendered material. Does not imply OCR of arbitrary files.", properties: ["path": string, "text": string, "format": string, "importer": string, "title": string, "destination": string], writes: true),
        tool("export", "Export editable or presentation formats; PNG/PDF/SVG are rendered results. Existing destinations require overwrite=true.", properties: ["path": string, "document": object, "destination": string, "format": string, "overwrite": boolean, "blockID": string, "expression": string, "bounds": object], required: ["destination", "format"], writes: true),
        tool("natural", "Interpret documented Chinese/English offline command phrases, then execute with verified math.", properties: ["text": string], required: ["text"]),
        tool("batch", "Run up to 1000 requests in order and return independent successes/errors. Batch is not a filesystem transaction.", properties: ["requests": .object(["type": .string("array"), "maxItems": .number(1000), "items": object])], required: ["requests"], writes: true)
    ]
    /// Only long-lived hosts advertise process-local history and live timer tools.
    public static let sessionTools: [ToolDescriptor] = [
        tool("session.open", "Open a process-local editable workspace from a file or document. Sessions survive requests within axiom serve or one MCP process; save before closing the host.", properties: ["path": string, "document": object, "title": string], writes: true),
        tool("session.list", "List currently open Agent workspaces with document, timer, revision and undo state."),
        tool("session.get", "Read a live Agent workspace and its current timer state.", properties: ["id": string], required: ["id"]),
        tool("session.edit", "Edit the shared document with undo history. The edit stops its active timer. expectedRevision can enforce an optimistic state precondition.", properties: ["id": string, "expectedRevision": string, "action": enumeration(["append", "replace", "remove", "move", "rename", "setVariable", "settings"]), "block": object, "from": number, "to": number, "title": string, "name": string, "value": number, "settings": object, "blockID": string], required: ["id", "action"], writes: true),
        tool("session.action", "Perform a simultaneous action using the same workspace engine and record undo history.", properties: ["id": string, "expectedRevision": string, "expression": string], required: ["id", "expression"], writes: true),
        tool("session.undo", "Undo one workspace edit or one complete timer run; stop the timer before undoing.", properties: ["id": string], required: ["id"], writes: true),
        tool("session.redo", "Redo the most recently undone workspace edit or timer run.", properties: ["id": string], required: ["id"], writes: true),
        tool("session.save", "Save atomically with the last observed disk revision. A new workspace requires path; expectedDiskRevision explicitly selects the revision for Save As over an existing file.", properties: ["id": string, "path": string, "expectedDiskRevision": string], required: ["id"], writes: true),
        tool("session.close", "Close the Agent workspace, stopping its timer. Unsaved edits require save or explicit discardUnsaved=true.", properties: ["id": string, "discardUnsaved": boolean], required: ["id"], writes: true),
        tool("session.timer.start", "Execute the same action periodically in the live workspace. Stops on a computation error or maximumTicks, and forms one undo transaction. Changes remain in memory until session.save.", properties: ["id": string, "expression": string, "interval": number, "maximumTicks": number], required: ["id", "expression"], writes: true),
        tool("session.timer.stop", "Stop an Agent workspace timer and return its final document and actual tick count.", properties: ["id": string], required: ["id"], writes: true)
    ]
    public static let recognitionTools: [ToolDescriptor] = [
        tool("recognize", "Recognize an image with native Vision, or open JSON handwriting strokes with macOS 27 PencilKit. Returns unverified text, available confidence/provenance and review information; recognition does not certify mathematical correctness.", properties: ["path": string, "imageBase64": string, "drawing": object, "languages": strings])
    ]
}
