import Foundation
import AxiomMath

/// A presentation tree. It serializes to the shared parser's input; it never evaluates mathematics.
struct FormulaTree: Equatable, Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case atom, row, fraction, root, indexedRoot, power, subscripted, matrix, cases }
    var id = UUID()
    var kind: Kind
    var text = ""
    var children: [FormulaTree] = []
    /// Structured notation must retain its original dispatch identity when a
    /// document defines a function with the same name as a standard operation.
    var functionName: String? = nil
    var isBuiltinCall = false

    static func atom(_ text: String = "") -> FormulaTree { FormulaTree(kind: .atom, text: text) }
    static func template(_ kind: Kind, customFunctions: Set<String> = []) -> FormulaTree {
        let function = [Kind.root: "sqrt", .indexedRoot: "root", .matrix: "matrix"][kind]
        var result = unqualifiedTemplate(kind)
        result.isBuiltinCall = function.map(customFunctions.contains) ?? false
        return result
    }
    private static func unqualifiedTemplate(_ kind: Kind) -> FormulaTree {
        switch kind {
        case .atom: return .atom()
        case .row: return FormulaTree(kind: .row, children: [.atom(), .atom()])
        case .fraction, .power, .subscripted, .indexedRoot: return FormulaTree(kind: kind, children: [.atom(), .atom()])
        case .root: return FormulaTree(kind: .root, children: [.atom()])
        case .matrix: return FormulaTree(kind: .matrix, children: (0..<2).map { _ in FormulaTree(kind: .row, children: [.atom(), .atom()]) })
        case .cases: return FormulaTree(kind: .cases, children: (0..<2).map { _ in FormulaTree(kind: .row, children: [.atom(), .atom()]) })
        }
    }

    var source: String {
        switch kind {
        case .atom: return text
        case .row:
            var output = ""
            appendRow(to: &output)
            return output
        case .fraction: return "((\(child(0)))/(\(child(1))))"
        case .root: return call(functionName ?? "sqrt", [child(0)])
        case .indexedRoot: return call(functionName ?? "root", [child(0), child(1)])
        case .power: return "((\(child(0)))^(\(child(1))))"
        case .subscripted: return "{\(child(0))}_{\(child(1))}"
        case .matrix: return call("matrix", ["[" + children.map { "[" + $0.children.map(\.source).joined(separator: ",") + "]" }.joined(separator: ",") + "]"])
        case .cases: return "{" + children.map { $0.children.count == 1 ? $0.child(0) : "\($0.child(1)):\($0.child(0))" }.joined(separator: ",") + "}"
        }
    }

    /// A structural operand carries a token boundary that juxtaposed text
    /// alone cannot express. Revisit it on each serialization: an empty
    /// insertion edge can become a variable long after the template was made.
    /// Flatten only layout rows, retaining the parser's delimiters inside
    /// fractions, calls, matrix cells and piecewise branches.
    private func appendRow(to output: inout String) {
        if kind == .row {
            for child in children { child.appendRow(to: &output) }
            return
        }
        if kind != .atom {
            func namePart(_ value: Character) -> Bool {
                value.isLetter || value.isNumber || value == "_" || value == "'"
            }
            let end = output.reversed().drop(while: { $0.isWhitespace })
            // Grouped subscripts end in a brace before normalization.
            // The same lexer maps prime glyphs and infinity to identifier
            // characters. Preserve the boundary before that conversion.
            if let last = end.first, "}′″‴∞".contains(last) {
                output.append("*")
            } else if let last = end.first, namePart(last) {
                let word = String(end.prefix(while: namePart).reversed())
                if ["and", "or", "not", "for", "with"].contains(word) {
                    if output.last?.isWhitespace == false { output.append(" ") }
                } else {
                    output.append("*")
                }
            }
        }
        output += source
    }

    private func child(_ index: Int) -> String { children.indices.contains(index) ? children[index].source : "" }
    private func call(_ name: String, _ arguments: [String]) -> String {
        (isBuiltinCall ? "builtin(\(name)," : "\(name)(") + arguments.joined(separator: ",") + ")"
    }

    mutating func replace(id: UUID?, with replacement: FormulaTree) -> Bool {
        if id == self.id || id == nil {
            self = replacement
            return true
        }
        for index in children.indices {
            if children[index].replace(id: id, with: replacement) { return true }
        }
        return false
    }

    var firstAtomID: UUID? { kind == .atom ? id : children.compactMap(\.firstAtomID).first }
    var firstEmptyAtomID: UUID? {
        if kind == .atom { return text.isEmpty ? id : nil }
        return children.compactMap(\.firstEmptyAtomID).first
    }

    /// Inserting a structure retains the current operand instead of deleting its contents.
    mutating func wrap(id target: UUID?, kind: Kind, customFunctions: Set<String> = []) -> UUID? {
        if target == nil || target == id {
            let previous = self
            self = .template(kind, customFunctions: customFunctions)
            if !previous.source.isEmpty {
                switch kind {
                case .atom: self = previous
                case .matrix, .cases: children[0].children[0] = previous
                default: children[0] = previous
                }
            }
            return firstEmptyAtomID ?? firstAtomID
        }
        for index in children.indices {
            if let focus = children[index].wrap(id: target, kind: kind, customFunctions: customFunctions) { return focus }
        }
        return nil
    }

    /// The layout parser only restructures written notation. It never resolves
    /// function calls or evaluates a value, and unsupported text stays intact.
    static func fromSource(_ source: String, knownFunctions: Set<String> = MathEngine.builtinFunctionNames,
                           customFunctions: Set<String> = []) -> FormulaTree {
        FormulaPresentationParser.parse(source, knownFunctions: knownFunctions, customFunctions: customFunctions)
    }

    /// Blank edge slots let the caret leave a complete fraction/matrix/root
    /// and insert following text without opening the source editor.
    var withInsertionEdges: FormulaTree {
        guard kind != .atom else { return self }
        return FormulaTree(kind: .row, children: [.atom(), self, .atom()])
    }
}
