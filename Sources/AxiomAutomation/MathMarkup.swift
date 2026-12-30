import Foundation
import FoundationXML
import AxiomMath

public enum MathMarkup {
    public static func escapeXML(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&apos;")
    }
    public static func latex(_ expression: MathExpression) -> String {
        switch expression {
        case .number(let value):
            let pieces = value.description.split(separator: "/")
            return pieces.count == 2 ? "\\frac{\(pieces[0])}{\(pieces[1])}" : value.description
        case .real(let value): return String(value)
        case .symbol(let name): return ["pi": "\\pi", "theta": "\\theta", "phi": "\\phi", "rho": "\\rho", "tau": "\\tau"][name] ?? name.replacingOccurrences(of: "_", with: "\\_")
        case .unary(let op, let e): return op == "!" || op == "%" ? "\\left(\(latex(e))\\right)\(op == "%" ? "\\%" : op)" : "\(op)\\left(\(latex(e))\\right)"
        case .binary("/", let a, let b): return "\\frac{\(latex(a))}{\(latex(b))}"
        case .binary("^", let a, let b): return "{\(latex(a))}^{\(latex(b))}"
        case .binary(let op, let a, let b): return "\\left(\(latex(a))\(["*": "\\cdot ", "<=": "\\le ", ">=": "\\ge ", "!=": "\\ne ", "and": "\\land ", "or": "\\lor "][op] ?? op)\(latex(b))\\right)"
        case .call("sqrt", let args) where args.count == 1: return "\\sqrt{\(latex(args[0]))}"
        case .call(let name, let args): return "\\operatorname{\(name)}\\left(\(args.map(latex).joined(separator: ","))\\right)"
        case .list(let values): return "\\left[\(values.map(latex).joined(separator: ","))\\right]"
        case .piecewise(let branches, let otherwise):
            var rows = branches.map { "\(latex($0.value)) & \(latex($0.condition))" }
            if let otherwise { rows.append("\(latex(otherwise)) & \\text{otherwise}") }
            return "\\begin{cases}" + rows.joined(separator: "\\\\") + "\\end{cases}"
        }
    }
    public static func mathML(_ expression: MathExpression) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<math xmlns=\"http://www.w3.org/1998/Math/MathML\">" + content(expression) + "</math>"
    }
    private static func content(_ expression: MathExpression) -> String {
        func apply(_ op: String, _ values: [MathExpression]) -> String { "<apply><\(op)/>" + values.map(content).joined() + "</apply>" }
        switch expression {
        case .number(let r):
            let pieces = r.description.split(separator: "/")
            return pieces.count == 2 ? "<apply><divide/><cn>\(pieces[0])</cn><cn>\(pieces[1])</cn></apply>" : "<cn>\(r)</cn>"
        case .real(let n): return "<cn>\(n)</cn>"
        case .symbol(let name): return name == "pi" ? "<pi/>" : name == "e" ? "<exponentiale/>" : "<ci>\(escapeXML(name))</ci>"
        case .unary(let op, let e): return apply(["-": "minus", "+": "plus", "!": "factorial", "not": "not"][op] ?? "ci", [e])
        case .binary(let op, let a, let b): return apply(["+": "plus", "-": "minus", "*": "times", "/": "divide", "^": "power", "=": "eq", "==": "eq", "<": "lt", ">": "gt", "<=": "leq", ">=": "geq", "!=": "neq", "and": "and", "or": "or"][op] ?? "ci", [a, b])
        case .call(let name, let args):
            let standard = Set(["sin", "cos", "tan", "sec", "csc", "cot", "sinh", "cosh", "tanh", "exp", "ln", "log", "abs", "floor", "ceiling", "factorial"])
            return "<apply>" + (standard.contains(name) ? "<\(name)/>" : "<ci>\(escapeXML(name))</ci>") + args.map(content).joined() + "</apply>"
        case .list(let values): return "<list>" + values.map(content).joined() + "</list>"
        case .piecewise(let branches, let otherwise):
            return "<piecewise>" + branches.map { "<piece>\(content($0.value))\(content($0.condition))</piece>" }.joined() + (otherwise.map { "<otherwise>\(content($0))</otherwise>" } ?? "") + "</piecewise>"
        }
    }
    public static func parseMathML(_ text: String) throws -> String {
        let delegate = MathMLReader(); let parser = XMLParser(data: Data(text.utf8))
        parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else { throw AutomationError.invalidArgument("Invalid MathML XML: \(parser.parserError?.localizedDescription ?? "missing root")") }
        return try root.expression()
    }
}

private final class MathMLNode {
    let name: String; var text = ""; var children: [MathMLNode] = []
    init(_ name: String) { self.name = name }
    func expression() throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "math", "semantics": guard let first = children.first else { throw AutomationError.invalidArgument("Empty MathML") }; return try first.expression()
        case "cn", "ci", "mn", "mi": return text
        case "pi": return "pi"
        case "exponentiale": return "e"
        case "true", "false": return name
        case "apply":
            guard let operation = children.first else { throw AutomationError.invalidArgument("Empty MathML apply") }
            let args = try children.dropFirst().map { try $0.expression() }
            if let op = ["plus": "+", "minus": "-", "times": "*", "divide": "/", "power": "^", "eq": "=", "lt": "<", "gt": ">", "leq": "<=", "geq": ">=", "neq": "!=", "and": "and", "or": "or"][operation.name] {
                guard !args.isEmpty else { throw AutomationError.invalidArgument("MathML operator has no arguments") }
                return args.count == 1 && op == "-" ? "-(\(args[0]))" : "(" + args.joined(separator: " \(op) ") + ")"
            }
            let function = operation.name == "ci" ? operation.text : operation.name == "root" ? "sqrt" : operation.name
            return function + "(" + args.joined(separator: ",") + ")"
        case "list": return "[" + (try children.map { try $0.expression() }).joined(separator: ",") + "]"
        case "mfrac": guard children.count == 2 else { throw AutomationError.invalidArgument("mfrac needs two children") }; return try "(\(children[0].expression()))/(\(children[1].expression()))"
        case "msup": guard children.count == 2 else { throw AutomationError.invalidArgument("msup needs two children") }; return try "(\(children[0].expression()))^(\(children[1].expression()))"
        case "msqrt": return "sqrt(" + (try children.map { try $0.expression() }).joined() + ")"
        case "mrow": return (try children.map { try $0.expression() }).joined(separator: " ")
        case "mo": return text
        case "piecewise":
            return "{" + (try children.map { node in
                if node.name == "otherwise", let child = node.children.first { return try child.expression() }
                guard node.name == "piece", node.children.count == 2 else { throw AutomationError.invalidArgument("Invalid MathML piece") }
                return try "\(node.children[1].expression()):\(node.children[0].expression())"
            }).joined(separator: ",") + "}"
        default: throw AutomationError.notSupported("MathML element \(name) is not supported by this importer")
        }
    }
}
private final class MathMLReader: NSObject, XMLParserDelegate {
    var stack: [MathMLNode] = []; var root: MathMLNode?
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let node = MathMLNode(elementName.components(separatedBy: ":").last ?? elementName)
        if let parent = stack.last { parent.children.append(node) } else { root = node }; stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { _ = stack.popLast() }
}
