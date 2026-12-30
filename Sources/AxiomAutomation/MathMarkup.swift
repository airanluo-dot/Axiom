import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import AxiomMath

public enum MathMarkup {
    /// Presentation chooses mathematical glyphs; interchange retains explicit
    /// binding/alias identity even when standard notation alone cannot carry it.
    public enum Purpose: Equatable, Sendable { case interchange, presentation }
    public static func escapeXML(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&apos;")
    }
    public static func latex(_ expression: MathExpression, customFunctions: Set<String> = [], purpose: Purpose = .interchange) -> String {
        func render(_ value: MathExpression) -> String { latex(value, customFunctions: customFunctions, purpose: purpose) }
        switch expression {
        case .number(let value):
            let pieces = value.description.split(separator: "/")
            return pieces.count == 2 ? "\\frac{\(pieces[0])}{\(pieces[1])}" : value.description
        case .real(let value): return String(value)
        case .symbol(let name):
            if let greek = ["pi": "\\pi", "theta": "\\theta", "phi": "\\phi", "rho": "\\rho", "tau": "\\tau"][name] { return greek }
            if let split = name.firstIndex(of: "_"), split != name.startIndex {
                let base = String(name[..<split]), subscriptText = String(name[name.index(after: split)...])
                return base + "_{" + subscriptText.replacingOccurrences(of: "_", with: "\\_") + "}"
            }
            return name.replacingOccurrences(of: "_", with: "\\_")
        case .unary(let op, let e): return op == "!" || op == "%" ? "\\left(\(render(e))\\right)\(op == "%" ? "\\%" : op)" : "\(op)\\left(\(render(e))\\right)"
        case .binary("/", let a, let b): return "\\frac{\(render(a))}{\(render(b))}"
        case .binary("^", let a, let b):
            // TeX braces only group tokens; they do not draw parentheses. A
            // negative base or an already powered base needs visible grouping
            // so (-2)^2 and (x^y)^z cannot be displayed as -2^2 or x^y^z.
            let base = render(a)
            let grouped = needsVisiblePowerGrouping(a) ? "\\left(\(base)\\right)" : base
            // Every compound base already has a complete TeX boundary (a
            // fraction, root, delimited expression, matrix/cases or call).
            // Extra {base} braces would reimport as Axiom's piecewise syntax.
            return "\(grouped)^{\(render(b))}"
        case .binary(let op, let a, let b): return "\\left(\(render(a))\(["*": "\\cdot ", "<=": "\\le ", ">=": "\\ge ", "!=": "\\ne ", "and": "\\land ", "or": "\\lor "][op] ?? op)\(render(b))\\right)"
        case .call("builtin", let args) where purpose == .presentation && builtinName(args) != nil:
            return latexCall(builtinName(args)!, Array(args.dropFirst()), customFunctions: customFunctions, purpose: purpose, forceBuiltin: true)
        case .call(let name, let args):
            return latexCall(name, args, customFunctions: customFunctions, purpose: purpose, forceBuiltin: false)
        case .list(let values): return "\\left[\(values.map(render).joined(separator: ","))\\right]"
        case .piecewise(let branches, let otherwise):
            var rows = branches.map { "\(render($0.value)) & \(render($0.condition))" }
            if let otherwise { rows.append("\(render(otherwise)) & \\text{otherwise}") }
            return "\\begin{cases}" + rows.joined(separator: "\\\\") + "\\end{cases}"
        }
    }
    private static func builtinName(_ arguments: [MathExpression]) -> String? {
        guard let first = arguments.first, case .symbol(let name) = first else { return nil }
        return name
    }
    private static func latexCall(_ name: String, _ args: [MathExpression], customFunctions: Set<String>, purpose: Purpose, forceBuiltin: Bool) -> String {
        // Force only this call. Its operands still use the document's original
        // dispatch context, including same-named user/native overrides.
        func render(_ value: MathExpression) -> String { latex(value, customFunctions: customFunctions, purpose: purpose) }
        if forceBuiltin || !customFunctions.contains(name) {
            if name == "sqrt", args.count == 1 { return "\\sqrt{\(render(args[0]))}" }
            if ["root", "nthroot"].contains(name), args.count == 2 { return "\\sqrt[\(render(args[1]))]{\(render(args[0]))}" }
            if name == "matrix", args.count == 1, let rows = matrixRows(args[0]) {
                return "\\begin{bmatrix}" + rows.map { $0.map(render).joined(separator: " & ") }.joined(separator: "\\\\") + "\\end{bmatrix}"
            }
            if forceBuiltin, name == "abs", args.count == 1 { return "\\left|" + render(args[0]) + "\\right|" }
        }
        let displayedName = forceBuiltin ? "builtin" : name
        let displayedArguments = forceBuiltin ? [MathExpression.symbol(name)] + args : args
        return "\\operatorname{\(displayedName)}\\left(\(displayedArguments.map(render).joined(separator: ","))\\right)"
    }
    private static func needsVisiblePowerGrouping(_ expression: MathExpression) -> Bool {
        switch expression {
        case .number(let value): return value.numerator.isNegative
        case .real(let value): return value.sign == .minus
        case .unary: return true
        case .binary("^", _, _): return true
        default: return false
        }
    }
    public static func mathML(_ expression: MathExpression, annotationJSON: String? = nil, customFunctions: Set<String> = [], purpose: Purpose = .interchange) -> String {
        mathMLBody(content(expression, customFunctions: customFunctions, purpose: purpose), annotationJSON: annotationJSON)
    }
    static func mathMLDocument(_ expressions: [(expression: MathExpression, customFunctions: Set<String>)], annotationJSON: String) -> String {
        let representations = expressions.map { content($0.expression, customFunctions: $0.customFunctions) }
        let primary = representations.count == 1 ? representations[0] : "<list>" + representations.joined() + "</list>"
        return mathMLBody(primary, annotationJSON: annotationJSON)
    }
    private static func mathMLBody(_ primary: String, annotationJSON: String?) -> String {
        let body: String
        if let annotationJSON { body = "<semantics>" + primary + "<annotation encoding=\"application/vnd.axiom+json\">" + escapeXML(annotationJSON) + "</annotation></semantics>" }
        else { body = primary }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<math xmlns=\"http://www.w3.org/1998/Math/MathML\">" + body + "</math>"
    }
    private static func content(_ expression: MathExpression, customFunctions: Set<String>, purpose: Purpose = .interchange) -> String {
        func render(_ value: MathExpression) -> String { content(value, customFunctions: customFunctions, purpose: purpose) }
        func apply(_ op: String, _ values: [MathExpression]) -> String { "<apply><\(op)/>" + values.map(render).joined() + "</apply>" }
        switch expression {
        case .number(let r):
            let pieces = r.description.split(separator: "/")
            return pieces.count == 2 ? "<apply><divide/><cn>\(pieces[0])</cn><cn>\(pieces[1])</cn></apply>" : "<cn>\(r)</cn>"
        case .real(let n): return "<cn>\(n)</cn>"
        case .symbol(let name): return name == "pi" ? "<pi/>" : name == "e" ? "<exponentiale/>" : "<ci>\(escapeXML(name))</ci>"
        case .unary("%", let e): return "<apply><divide/>" + render(e) + "<cn>100</cn></apply>"
        case .unary(let op, let e):
            if let name = ["-": "minus", "+": "plus", "!": "factorial", "not": "not"][op] { return apply(name, [e]) }
            return "<apply><ci>" + escapeXML(op) + "</ci>" + render(e) + "</apply>"
        case .binary(let op, let a, let b):
            if let name = ["+": "plus", "-": "minus", "*": "times", "/": "divide", "^": "power", "=": "eq", "==": "eq", "<": "lt", ">": "gt", "<=": "leq", ">=": "geq", "!=": "neq", "and": "and", "or": "or"][op] { return apply(name, [a,b]) }
            return "<apply><ci>" + escapeXML(op) + "</ci>" + render(a) + render(b) + "</apply>"
        case .call("builtin", let args) where purpose == .presentation && builtinName(args) != nil:
            return contentCall(builtinName(args)!, Array(args.dropFirst()), customFunctions: customFunctions, purpose: purpose, forceBuiltin: true)
        case .call(let name, let args):
            return contentCall(name, args, customFunctions: customFunctions, purpose: purpose, forceBuiltin: false)
        case .list(let values): return "<list>" + values.map(render).joined() + "</list>"
        case .piecewise(let branches, let otherwise):
            return "<piecewise>" + branches.map { "<piece>\(render($0.value))\(render($0.condition))</piece>" }.joined() + (otherwise.map { "<otherwise>\(render($0))</otherwise>" } ?? "") + "</piecewise>"
        }
    }
    private static func contentCall(_ name: String, _ args: [MathExpression], customFunctions: Set<String>, purpose: Purpose, forceBuiltin: Bool) -> String {
        func render(_ value: MathExpression) -> String { content(value, customFunctions: customFunctions, purpose: purpose) }
        func apply(_ operation: String) -> String { "<apply><" + operation + "/>" + args.map(render).joined() + "</apply>" }
        if forceBuiltin || !customFunctions.contains(name) {
            if name == "sqrt", args.count == 1 { return apply("root") }
            if name == "matrix", args.count == 1, let rows = matrixRows(args[0]) {
                return "<matrix>" + rows.map { "<matrixrow>" + $0.map(render).joined() + "</matrixrow>" }.joined() + "</matrix>"
            }
            if ["root", "nthroot"].contains(name), args.count == 2 {
                return "<apply><root/><degree>" + render(args[1]) + "</degree>" + render(args[0]) + "</apply>"
            }
            if name == "log", args.count == 2 {
                return "<apply><log/><logbase>" + render(args[1]) + "</logbase>" + render(args[0]) + "</apply>"
            }
            if name == "ceil" { return apply("ceiling") }
            let standard: Set<String> = ["sin", "cos", "tan", "sec", "csc", "cot", "sinh", "cosh", "tanh", "exp", "ln", "log", "abs", "floor", "ceiling", "factorial"]
            if standard.contains(name) { return apply(name) }
        }
        let displayedName = forceBuiltin ? "builtin" : name
        let displayedArguments = forceBuiltin ? [MathExpression.symbol(name)] + args : args
        return "<apply><ci>" + escapeXML(displayedName) + "</ci>" + displayedArguments.map(render).joined() + "</apply>"
    }
    private static func matrixRows(_ expression: MathExpression) -> [[MathExpression]]? {
        guard case .list(let rows) = expression, !rows.isEmpty else { return nil }
        var result: [[MathExpression]] = []
        for row in rows {
            guard case .list(let values) = row, !values.isEmpty else { return nil }
            if let first = result.first, first.count != values.count { return nil }
            result.append(values)
        }
        return result
    }
    private static func parsedRoot(_ text: String, knownFunctions: Set<String>? = nil, customFunctions: Set<String> = []) throws -> MathMLNode {
        guard text.utf8.count <= 32_000_000 else { throw AutomationError.invalidArgument("MathML input exceeds 32 MB") }
        guard !text.contains("<!DOCTYPE") else { throw AutomationError.notSupported("MathML imports must be self-contained XML without a document type or external entities") }
        var engine = MathEngine(); NumericalFunctionBridge.install(into: &engine)
        let delegate = MathMLReader(knownFunctions: knownFunctions ?? engine.functionNames, customFunctions: customFunctions); let parser = XMLParser(data: Data(text.utf8))
        parser.shouldResolveExternalEntities = false; parser.shouldProcessNamespaces = true; parser.delegate = delegate
        guard parser.parse(), delegate.failure == nil, let root = delegate.root, root.name == "math" else { throw AutomationError.invalidArgument("Invalid MathML XML: \(delegate.failure ?? parser.parserError?.localizedDescription ?? "expected a math root")") }
        return root
    }
    public static func parseMathML(_ text: String, knownFunctions: Set<String>? = nil, customFunctions: Set<String> = []) throws -> String { try parsedRoot(text, knownFunctions: knownFunctions, customFunctions: customFunctions).expression() }
    public static func embeddedAxiomJSON(in text: String) throws -> String? {
        let root = try parsedRoot(text)
        let matches = root.descendants.filter { $0.name == "annotation" && $0.attributes["encoding"] == "application/vnd.axiom+json" }
        guard matches.count <= 1 else { throw AutomationError.invalidArgument("MathML contains conflicting Axiom document annotations") }
        return matches.first?.text
    }
}

private final class MathMLNode {
    let name: String
    let attributes: [String: String]
    let knownFunctions: Set<String>
    let customFunctions: Set<String>
    var text = ""
    var children: [MathMLNode] = []
    var descendants: [MathMLNode] { children + children.flatMap(\.descendants) }
    init(_ name: String, attributes: [String: String] = [:], knownFunctions: Set<String>, customFunctions: Set<String>) { self.name = name; self.attributes = attributes; self.knownFunctions = knownFunctions; self.customFunctions = customFunctions }
    private func standardCall(_ name: String, _ arguments: [String]) -> String {
        let prefix = customFunctions.contains(name) ? "builtin(\(name)," : "\(name)("
        return prefix + arguments.joined(separator: ",") + ")"
    }
    private func requireIdentifier(_ text: String) throws -> String {
        guard let first = text.first, first.isLetter || first == "_", text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "'" }) else { throw AutomationError.notSupported("MathML identifier cannot be represented without changing its meaning: \(text)") }
        return text
    }
    private func requireNumber(_ text: String) throws -> String {
        guard text.range(of: #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil else { throw AutomationError.invalidArgument("Invalid MathML number: \(text)") }
        return text
    }
    func expression() throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "math":
            guard !children.isEmpty else { throw AutomationError.invalidArgument("Empty MathML") }
            if children.count == 1 { return try children[0].expression() }
            guard children.allSatisfy({ ["mi","mn","mo","mrow","mfrac","msup","msub","msqrt","mroot","mfenced","mtable"].contains($0.name) }) else { throw AutomationError.invalidArgument("Multiple Content MathML expressions require an explicit list; no expressions were discarded") }
            return (try children.map { try $0.expression() }).joined(separator: " ")
        case "semantics":
            let representations = children.filter { !["annotation","annotation-xml"].contains($0.name) }
            guard representations.count == 1 else { throw AutomationError.invalidArgument("MathML semantics must have one primary representation") }
            return try representations[0].expression()
        case "ci", "mi":
            guard children.isEmpty else { throw AutomationError.notSupported("Structured MathML identifiers are not supported") }
            return try requireIdentifier(text)
        case "mn": return try requireNumber(text)
        case "cn":
            guard attributes["base"] == nil || attributes["base"] == "10" else { throw AutomationError.notSupported("Only decimal MathML numeric literals are currently supported") }
            let type = attributes["type"] ?? "real"
            if ["rational","e-notation","complex-cartesian"].contains(type) {
                let parts = text.components(separatedBy: "\u{1F}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 2, children.count == 1, children[0].name == "sep" else { throw AutomationError.invalidArgument("MathML \(type) numbers require exactly one sep element") }
                let first = try requireNumber(parts[0]), second = try requireNumber(parts[1])
                if type == "rational" { return "(\(first))/(\(second))" }
                if type == "e-notation" { return "(\(first))*10^(\(second))" }
                return "(\(first))+(\(second))*i"
            }
            guard ["real","integer","double"].contains(type), children.isEmpty else { throw AutomationError.notSupported("Unsupported MathML numeric type: \(type)") }
            return try requireNumber(text)
        case "pi": return "pi"
        case "exponentiale": return "e"
        case "true", "false": return name
        case "apply":
            guard let operation = children.first else { throw AutomationError.invalidArgument("Empty MathML apply") }
            guard operation.children.isEmpty, operation.name == "ci" || operation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AutomationError.invalidArgument("A MathML operator cannot contain ignored text or nested operands") }
            let operands = Array(children.dropFirst())
            if operation.name == "root" || operation.name == "log" {
                let qualifierName = operation.name == "root" ? "degree" : "logbase"
                let qualifiers = operands.filter { $0.name == qualifierName }, values = operands.filter { $0.name != qualifierName }
                guard qualifiers.count <= 1, values.count == 1 else { throw AutomationError.invalidArgument("MathML root/log needs one value and at most one qualifier") }
                let value = try values[0].expression()
                if let qualifier = qualifiers.first {
                    guard qualifier.children.count == 1 else { throw AutomationError.invalidArgument("MathML degree/logbase needs one expression") }
                    return try standardCall(operation.name == "root" ? "root" : "log", [value, qualifier.children[0].expression()])
                }
                return standardCall(operation.name == "root" ? "sqrt" : "log", [value])
            }
            let args = try operands.map { try $0.expression() }
            if let op = ["plus": "+", "minus": "-", "times": "*", "divide": "/", "power": "^", "eq": "=", "lt": "<", "gt": ">", "leq": "<=", "geq": ">=", "neq": "!=", "and": "and", "or": "or"][operation.name] {
                if args.isEmpty, op == "+" || op == "*" { return op == "+" ? "0" : "1" }
                guard !args.isEmpty else { throw AutomationError.invalidArgument("MathML operator has no arguments") }
                if ["/","^","!="].contains(op), args.count != 2 { throw AutomationError.invalidArgument("MathML \(operation.name) needs exactly two arguments") }
                if op == "-", args.count > 2 { throw AutomationError.invalidArgument("MathML minus needs one or two arguments") }
                if ["=","<",">","<=",">="].contains(op) {
                    guard args.count >= 2 else { throw AutomationError.invalidArgument("MathML relation needs at least two operands") }
                    return (0..<(args.count - 1)).map { "(\(args[$0]) \(op) \(args[$0 + 1]))" }.joined(separator: " and ")
                }
                return args.count == 1 && op == "-" ? "-(\(args[0]))" : "(" + args.joined(separator: " \(op) ") + ")"
            }
            if operation.name == "not" { guard args.count == 1 else { throw AutomationError.invalidArgument("MathML not needs one operand") }; return "not (\(args[0]))" }
            let aliases = ["ceiling": "ceil", "conjugate": "conj", "imaginary": "imag"]
            let function = operation.name == "ci" ? try requireIdentifier(operation.text.trimmingCharacters(in: .whitespacesAndNewlines)) : aliases[operation.name] ?? operation.name
            let standardFunctions: Set<String> = ["sin", "cos", "tan", "sec", "csc", "cot", "sinh", "cosh", "tanh", "sech", "csch", "coth", "arcsin", "arccos", "arctan", "arcsec", "arccsc", "arccot", "arcsinh", "arccosh", "arctanh", "exp", "ln", "abs", "floor", "ceiling", "factorial", "max", "min", "conjugate", "real", "imaginary", "gcd", "lcm"]
            guard operation.name == "ci" || standardFunctions.contains(operation.name) else { throw AutomationError.notSupported("Unsupported MathML operator: \(operation.name)") }
            guard knownFunctions.contains(function) else { throw AutomationError.notSupported("MathML function \(function) is not registered. Define or install it before importing; it will not be reinterpreted as multiplication.") }
            return operation.name == "ci" ? function + "(" + args.joined(separator: ",") + ")" : standardCall(function, args)
        case "list": return "[" + (try children.map { try $0.expression() }).joined(separator: ",") + "]"
        case "matrix", "mtable":
            guard !children.isEmpty, children.allSatisfy({ $0.name == "matrixrow" || $0.name == "mtr" }), let columns = children.first?.children.count,
                  columns > 0, children.allSatisfy({ $0.children.count == columns }) else { throw AutomationError.invalidArgument("A matrix must contain nonempty rows of equal length") }
            return standardCall("matrix", ["[" + (try children.map { try $0.expression() }).joined(separator:",") + "]"])
        case "matrixrow", "mtr": return "[" + (try children.map { try $0.expression() }).joined(separator:",") + "]"
        case "mtd":
            guard !children.isEmpty else { throw AutomationError.invalidArgument("Empty MathML table cell") }
            return (try children.map { try $0.expression() }).joined(separator:" ")
        case "mfrac": guard children.count == 2 else { throw AutomationError.invalidArgument("mfrac needs two children") }; return try "(\(children[0].expression()))/(\(children[1].expression()))"
        case "msup": guard children.count == 2 else { throw AutomationError.invalidArgument("msup needs two children") }; return try "(\(children[0].expression()))^(\(children[1].expression()))"
        case "msqrt":
            guard !children.isEmpty else { throw AutomationError.invalidArgument("msqrt cannot be empty") }
            return standardCall("sqrt", [(try children.map { try $0.expression() }).joined(separator:" ")])
        case "mroot": guard children.count == 2 else { throw AutomationError.invalidArgument("mroot needs two children") }; return try standardCall("root", [children[0].expression(), children[1].expression()])
        case "msub":
            guard children.count == 2 else { throw AutomationError.invalidArgument("msub needs two children") }
            return try requireIdentifier(children[0].expression() + "_" + children[1].expression())
        case "mfenced":
            let open = attributes["open"] ?? "(", close = attributes["close"] ?? ")", separator = attributes["separators"] ?? ","
            guard separator == ",", (open == "(" && close == ")") || (open == "[" && close == "]") else { throw AutomationError.notSupported("Unsupported mfenced delimiters") }
            let contents = try children.map { try $0.expression() }
            if children.count == 1, children[0].name == "mtable" { return contents[0] }
            if open == "[" { return "[" + contents.joined(separator:",") + "]" }
            guard contents.count == 1 else { throw AutomationError.notSupported("Parenthesized MathML tuples are not scalar expressions; use a list") }
            return "(" + contents[0] + ")"
        case "mrow":
            if children.count == 3, children[0].name == "mo", children[1].name == "mtable", children[2].name == "mo" {
                let open = children[0].text.trimmingCharacters(in: .whitespacesAndNewlines), close = children[2].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if (open == "[" && close == "]") || (open == "(" && close == ")") { return try children[1].expression() }
            }
            return (try children.map { try $0.expression() }).joined(separator: " ")
        case "mo":
            if text == "\u{2062}" { return "*" }; if text == "\u{2061}" { return "" }
            guard ["+","-","−","*","×","·","/","÷","^","=","<",">","≤","≥","!=","≠","(",")","[","]",",","!","%"].contains(text) else { throw AutomationError.notSupported("Unsupported MathML operator: \(text)") }
            return text
        case "piecewise":
            guard children.filter({ $0.name == "otherwise" }).count <= 1, !children.dropLast().contains(where: { $0.name == "otherwise" }) else { throw AutomationError.invalidArgument("MathML piecewise may have one otherwise branch, at the end") }
            return "{" + (try children.map { node in
                if node.name == "otherwise", node.children.count == 1, let child = node.children.first { return try child.expression() }
                guard node.name == "piece", node.children.count == 2 else { throw AutomationError.invalidArgument("Invalid MathML piece") }
                return try "\(node.children[1].expression()):\(node.children[0].expression())"
            }).joined(separator: ",") + "}"
        default: throw AutomationError.notSupported("MathML element \(name) is not supported by this importer")
        }
    }
}
private final class MathMLReader: NSObject, XMLParserDelegate {
    var stack: [MathMLNode] = []; var root: MathMLNode?
    var failure: String?
    private var nodeCount = 0
    private var textBytes = 0
    private let knownFunctions: Set<String>
    private let customFunctions: Set<String>
    init(knownFunctions: Set<String>, customFunctions: Set<String>) { self.knownFunctions = knownFunctions; self.customFunctions = customFunctions; super.init() }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        nodeCount += 1
        guard stack.count < 256, nodeCount <= 100_000 else { failure = "MathML structure exceeds the supported size or nesting depth"; parser.abortParsing(); return }
        guard namespaceURI == nil || namespaceURI == "" || namespaceURI == "http://www.w3.org/1998/Math/MathML" else { failure = "Unexpected namespace in MathML"; parser.abortParsing(); return }
        let node = MathMLNode(elementName.components(separatedBy: ":").last ?? elementName, attributes: attributeDict, knownFunctions: knownFunctions, customFunctions: customFunctions)
        if node.name == "sep" { stack.last?.text += "\u{1F}" }
        if let parent = stack.last { parent.children.append(node) } else { root = node }; stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBytes += string.utf8.count
        guard textBytes <= 32_000_000 else { failure = "Expanded MathML text exceeds 32 MB"; parser.abortParsing(); return }
        stack.last?.text += string
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let text = String(data: CDATABlock, encoding: .utf8) else { failure = "MathML CDATA is not UTF-8"; parser.abortParsing(); return }
        self.parser(parser, foundCharacters: text)
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if let node = stack.last, !["ci", "mi", "cn", "mn", "mo", "annotation", "mtext"].contains(node.name), !node.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            failure = "Unexpected text in MathML \(node.name)"; parser.abortParsing()
        }
        _ = stack.popLast()
    }
}
