#if os(macOS)
import Foundation
import AxiomMath

/// A presentation tree. It serializes to the shared parser's input; it never evaluates mathematics.
struct FormulaTree: Equatable, Identifiable {
    enum Kind: String, CaseIterable { case atom, row, fraction, root, power, subscripted, matrix, cases }
    var id = UUID()
    var kind: Kind
    var text = ""
    var children: [FormulaTree] = []

    static func atom(_ text: String = "") -> FormulaTree { FormulaTree(kind: .atom, text: text) }
    static func template(_ kind: Kind) -> FormulaTree {
        switch kind {
        case .atom: return .atom()
        case .row: return FormulaTree(kind: .row, children: [.atom(), .atom()])
        case .fraction, .power, .subscripted: return FormulaTree(kind: kind, children: [.atom(), .atom()])
        case .root: return FormulaTree(kind: .root, children: [.atom()])
        case .matrix: return FormulaTree(kind: .matrix, children: (0..<2).map { _ in FormulaTree(kind: .row, children: [.atom(), .atom()]) })
        case .cases: return FormulaTree(kind: .cases, children: (0..<2).map { _ in FormulaTree(kind: .row, children: [.atom(), .atom()]) })
        }
    }

    var source: String {
        switch kind {
        case .atom: return text
        case .row: return children.map(\.source).joined()
        case .fraction: return "(\(child(0)))/(\(child(1)))"
        case .root: return "sqrt(\(child(0)))"
        case .power: return "(\(child(0)))^(\(child(1)))"
        case .subscripted: return "{\(child(0))}_{\(child(1))}"
        case .matrix: return "matrix([" + children.map { "[" + $0.children.map(\.source).joined(separator: ",") + "]" }.joined(separator: ",") + "])"
        case .cases: return "{" + children.map { "\($0.child(1)):\($0.child(0))" }.joined(separator: ",") + "}"
        }
    }

    private func child(_ index: Int) -> String { children.indices.contains(index) ? children[index].source : "" }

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
    mutating func wrap(id target: UUID?, kind: Kind) -> UUID? {
        if target == nil || target == id {
            let previous = self
            self = .template(kind)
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
            if let focus = children[index].wrap(id: target, kind: kind) { return focus }
        }
        return nil
    }

    /// Recognizes structural notation conservatively. Unknown syntax remains losslessly editable.
    static func fromSource(_ source: String) -> FormulaTree {
        let value = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("sqrt("), value.hasSuffix(")"), isWrapped(String(value.dropFirst(4))) {
            return FormulaTree(kind: .root, children: [.fromSource(String(value.dropFirst(5).dropLast()))])
        }
        if isWrapped(value) {
            let inner = String(value.dropFirst().dropLast())
            // A parenthesized tuple is a plot primitive, not redundant grouping.
            if split(inner, delimiter: ",").count > 1 { return .atom(source) }
            return .fromSource(inner)
        }
        if let (base, index) = subscriptParts(value) {
            return FormulaTree(kind: .subscripted, children: [.fromSource(base), .atom(index)])
        }
        if let position = topLevelOperator(value, character: "/") {
            return FormulaTree(kind: .fraction, children: [
                .fromSource(String(value[..<position])), .fromSource(String(value[value.index(after: position)...]))
            ])
        }
        if let position = topLevelOperator(value, character: "^") {
            return FormulaTree(kind: .power, children: [
                .fromSource(String(value[..<position])), .fromSource(String(value[value.index(after: position)...]))
            ])
        }
        if value.hasPrefix("matrix("), value.hasSuffix(")"), isWrapped(String(value.dropFirst(6))) {
            let contents = String(value.dropFirst(7).dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard contents.hasPrefix("[["), contents.hasSuffix("]]") else { return .atom(source) }
            let rows = split(String(contents.dropFirst().dropLast()), delimiter: ",")
            if rows.allSatisfy({ $0.hasPrefix("[") && $0.hasSuffix("]") }) {
                let children = rows.map {
                    FormulaTree(kind: .row, children: split(String($0.dropFirst().dropLast()), delimiter: ",").map(FormulaTree.fromSource))
                }
                guard let width = children.first?.children.count, width > 0,
                      children.allSatisfy({ $0.children.count == width }) else { return .atom(source) }
                return FormulaTree(kind: .matrix, children: children)
            }
        }
        if value.hasPrefix("{"), value.hasSuffix("}") {
            let cases = split(String(value.dropFirst().dropLast()), delimiter: ",")
            if cases.allSatisfy({ split($0, delimiter: ":").count == 2 }) {
                return FormulaTree(kind: .cases, children: cases.map {
                    let pair = split($0, delimiter: ":")
                    return FormulaTree(kind: .row, children: [.fromSource(pair[1]), .atom(pair[0])])
                })
            }
        }
        return .atom(source)
    }

    private static func isWrapped(_ value: String) -> Bool {
        guard value.first == "(", value.last == ")" else { return false }
        var depth = 0
        for (offset, character) in value.enumerated() {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            if depth == 0 && offset < value.count - 1 { return false }
        }
        return depth == 0
    }

    private static func subscriptParts(_ value: String) -> (String, String)? {
        var depth = 0
        for index in value.indices {
            let character = value[index]
            if "([{".contains(character) { depth += 1 }
            if ")]}".contains(character) { depth -= 1 }
            guard character == "_", depth == 0 else { continue }
            let base = String(value[..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(value[value.index(after: index)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let contents = bracedContents(suffix) {
                if let groupedBase = bracedContents(base) { return (groupedBase, contents) }
                if (try? MathEngine.validatedIdentifier(base)) != nil { return (base, contents) }
            } else if !suffix.isEmpty, (try? MathEngine.validatedIdentifier(value)) != nil,
                      (try? MathEngine.validatedIdentifier(base)) != nil {
                return (base, suffix)
            }
            return nil
        }
        return nil
    }

    private static func bracedContents(_ value: String) -> String? {
        guard value.first == "{", value.last == "}" else { return nil }
        var depth = 0
        for (index, character) in value.enumerated() {
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            if depth == 0, index < value.count - 1 { return nil }
        }
        return depth == 0 ? String(value.dropFirst().dropLast()) : nil
    }

    private static func topLevelOperator(_ value: String, character: Character) -> String.Index? {
        var depth = 0
        var match: String.Index?
        for index in value.indices {
            let current = value[index]
            if "([{".contains(current) { depth += 1 }
            if ")]}".contains(current) { depth -= 1 }
            if depth == 0 && "+-*/^=<>:,".contains(current) {
                // Keep unfamiliar or mixed-precedence input in a single editable field.
                // Presentation conversion must never change the expression's semantics.
                guard current == character, match == nil else { return nil }
                match = index
            }
        }
        return match
    }

    private static func split(_ value: String, delimiter: Character) -> [String] {
        var depth = 0, result: [String] = [], current = ""
        for character in value {
            if "([{".contains(character) { depth += 1 }
            if ")]}".contains(character) { depth -= 1 }
            if character == delimiter && depth == 0 { result.append(current.trimmingCharacters(in: .whitespaces)); current = "" }
            else { current.append(character) }
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }
}
#endif
