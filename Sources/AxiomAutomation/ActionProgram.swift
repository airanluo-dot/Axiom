import Foundation
import AxiomMath
import AxiomDocument

/// Actions are a small transactional language whose mathematical expressions
/// always use MathEngine. Conditions and arguments are evaluated once; branches
/// are lazy and callees see their own parameters, not their caller's locals.
/// Public behavior reference: https://help.desmos.com/hc/en-us/articles/4407725009165-Actions
struct ActionProgram {
    struct Assignment {
        let target: String
        let expression: String
        let locals: [String: EvaluatedMathValue]
        let namespace: String
    }
    private struct Argument: Encodable {
        let value: MathValue
        let origin: EvaluationOrigin?
    }
    private struct Signature { let name: String; let parameters: [String] }
    private struct Definition { let signature: Signature; let body: String }
    private struct Branch { let condition: String; let body: Node }
    private indirect enum Node {
        case assignment(String, String)
        case sequence([Node])
        case conditional([Branch], Node?)
        case invocation(String, [String])
    }
    private let root: Node
    private let definitions: [String: [Definition]]

    init(_ source: String, document: WorkspaceDocument) throws {
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("An action is limited to one megabyte of source") }
        var definitions: [String: [Definition]] = [:]
        for block in document.blocks where block.enabled && block.kind == .action {
            try Task.checkCancellation()
            guard block.source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("An action definition is limited to one megabyte of source") }
            let text = Self.normalized(block.source)
            if let declared = try Self.declaration(text) {
                definitions[declared.signature.name, default: []].append(declared)
            } else if let signature = try? Self.signature(block.title) {
                definitions[signature.name, default: []].append(.init(signature: signature, body: text))
            }
        }
        let text = Self.normalized(source)
        if let declaration = try Self.declaration(text) {
            guard declaration.signature.parameters.isEmpty else {
                throw AutomationError.invalidArgument("Call " + declaration.signature.name + " with its action arguments instead of executing a parameterized definition")
            }
            root = try Self.parse(declaration.body)
        } else { root = try Self.parse(text) }
        self.definitions = definitions
    }

    /// This performs syntax/arity checks only. Starting a timer must not evaluate
    /// a made-up first dt, draw random numbers, or mutate the document.
    func validate(using engine: MathEngine) throws {
        var visited = Set<String>(), nodes = 0
        func mathematical(_ source: String) throws { _ = try engine.parse(source) }
        func visit(_ node: Node, depth: Int) throws {
            try Task.checkCancellation(); nodes += 1
            guard depth < 64, nodes <= 4096 else { throw MathError.resourceLimit("Action syntax validation exceeded its nesting or node budget") }
            switch node {
            case .assignment(let target, let expression):
                try mathematical(target); try mathematical(expression)
            case .sequence(let children): for child in children { try visit(child, depth: depth + 1) }
            case .conditional(let branches, let fallback):
                for branch in branches { try mathematical(branch.condition); try visit(branch.body, depth: depth + 1) }
                if let fallback { try visit(fallback, depth: depth + 1) }
            case .invocation(let name, let arguments):
                let definition = try self.definition(name, argumentCount: arguments.count)
                for argument in arguments { try mathematical(argument) }
                if visited.insert(name).inserted { try visit(Self.parse(definition.body), depth: depth + 1) }
            }
        }
        try visit(root, depth: 0)
    }

    func assignments(using evaluation: ActionEventEvaluation) throws -> [Assignment] {
        var output: [Assignment] = [], parsed: [String: Node] = [:]
        var active = Set<String>(), visitedNodes = 0
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        func visit(_ node: Node, locals: [String: EvaluatedMathValue], path: String, depth: Int) throws {
            try Task.checkCancellation(); visitedNodes += 1
            guard depth < 64, visitedNodes <= 8192, output.count <= 1024 else { throw MathError.resourceLimit("Action execution exceeded 64 execution levels, 8192 nodes or 1024 assignments") }
            switch node {
            case .assignment(let target, let expression):
                guard output.count < 1024 else { throw MathError.resourceLimit("An action supports at most 1024 assignments") }
                output.append(.init(target: target, expression: expression, locals: locals, namespace: path))
            case .sequence(let children):
                for (index, child) in children.enumerated() { try visit(child, locals: locals, path: path + "/s" + String(index), depth: depth + 1) }
            case .conditional(let branches, let fallback):
                for (index, branch) in branches.enumerated() {
                    let value = try evaluation.evaluate(branch.condition, locals: locals, namespace: path + "/c" + String(index))
                    guard case .boolean(let selected) = value.value else { throw MathError.domain("An action condition must produce one Boolean value") }
                    if selected {
                        try visit(branch.body, locals: locals, path: path + "/b" + String(index), depth: depth + 1)
                        return
                    }
                }
                if let fallback { try visit(fallback, locals: locals, path: path + "/else", depth: depth + 1) }
            case .invocation(let name, let arguments):
                let definition = try self.definition(name, argumentCount: arguments.count)
                let values = try arguments.enumerated().map { index, argument in
                    try evaluation.evaluate(argument, locals: locals, namespace: path + "/arg" + String(index))
                }
                // Repeating exactly the same call without a state change cannot
                // make progress. Different arguments may recurse within budget.
                let encoded = try encoder.encode(values.map { Argument(value: $0.value, origin: $0.origin) })
                guard encoded.count <= 1_000_000 else { throw MathError.resourceLimit("Action arguments exceed the one-megabyte call-state budget") }
                let key = name + ":" + String(decoding: encoded, as: UTF8.self)
                guard active.insert(key).inserted else { throw AutomationError.invalidArgument("Named actions form a cycle at " + name) }
                defer { active.remove(key) }
                let body: Node
                if let cached = parsed[name] { body = cached }
                else { body = try Self.parse(definition.body); parsed[name] = body }
                var ownLocals: [String: EvaluatedMathValue] = [:]
                for (parameter, value) in zip(definition.signature.parameters, values) { ownLocals[parameter] = value }
                try visit(body, locals: ownLocals, path: path + "/call:" + name, depth: depth + 1)
            }
        }
        try visit(root, locals: [:], path: "root", depth: 0)
        return output
    }

    private func definition(_ name: String, argumentCount: Int) throws -> Definition {
        guard let candidates = definitions[name], candidates.count == 1, let definition = candidates.first else {
            throw AutomationError.invalidArgument("Unknown or ambiguous named action: " + name)
        }
        guard definition.signature.parameters.count == argumentCount else {
            throw MathError.functionArity(name, expected: String(definition.signature.parameters.count), actual: argumentCount)
        }
        return definition
    }

    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "→", with: "->").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func signature(_ source: String) throws -> Signature {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let opening = text.firstIndex(of: "(") else { return .init(name: try MathEngine.validatedIdentifier(text), parameters: []) }
        guard text.last == ")" else { throw AutomationError.invalidArgument("Malformed action signature") }
        let name = try MathEngine.validatedIdentifier(String(text[..<opening]))
        let inner = String(text[text.index(after: opening)..<text.index(before: text.endIndex)])
        let parameters = inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : try split(inner, separators: [","]).map(MathEngine.validatedIdentifier)
        guard parameters.count <= 64, Set(parameters).count == parameters.count else { throw AutomationError.invalidArgument("An action has at most 64 unique parameters") }
        return .init(name: name, parameters: parameters)
    }
    private static func declaration(_ source: String) throws -> Definition? {
        guard source.utf8.count <= 1_000_000 else { throw MathError.resourceLimit("An action is limited to one megabyte of source") }
        var depth = 0, scanned = 0
        for index in source.indices {
            if scanned & 1023 == 0 { try Task.checkCancellation() }; scanned += 1
            let character = source[index]
            if "([{".contains(character) { depth += 1 }
            else if ")]}".contains(character) { depth -= 1 }
            guard depth == 0 else { continue }
            let next = source.index(after: index)
            if character == "-", next < source.endIndex, source[next] == ">" { return nil }
            if character == "=" {
                let before = index == source.startIndex ? nil : source[source.index(before: index)]
                let after = next == source.endIndex ? nil : source[next]
                if before.map({ "<>=!".contains($0) }) == true || after == "=" { continue }
                let signature = try signature(String(source[..<index]))
                let body = String(source[next...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !body.isEmpty else { throw AutomationError.invalidArgument("An action definition requires a body") }
                return .init(signature: signature, body: body)
            }
        }
        return nil
    }

    private static func parse(_ source: String, depth: Int = 0) throws -> Node {
        try Task.checkCancellation()
        guard source.utf8.count <= 1_000_000, depth < 128 else { throw MathError.resourceLimit("Action source exceeds one megabyte or 128 grouping levels") }
        let text = try stripGroup(source.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty else { throw AutomationError.invalidArgument("An action may not be empty") }
        let parts = try split(text, separators: [",", ";"])
        if parts.count > 1 { return .sequence(try parts.map { try parse($0, depth: depth + 1) }) }
        if text.first == "{", text.last == "}" {
            let inner = String(text.dropFirst().dropLast())
            let pieces = try split(inner, separators: [","])
            var branches: [Branch] = [], fallback: Node?
            for (index, piece) in pieces.enumerated() {
                let fields = try split(piece, separators: [":"])
                if fields.count == 2 {
                    guard fallback == nil else { throw AutomationError.invalidArgument("A conditional action's fallback must be last") }
                    branches.append(.init(condition: fields[0], body: try parse(fields[1], depth: depth + 1)))
                } else if fields.count == 1, index == pieces.count - 1, !branches.isEmpty {
                    fallback = try parse(fields[0], depth: depth + 1)
                } else { throw AutomationError.invalidArgument("Use {condition: action, optional fallback} for a conditional action") }
            }
            guard !branches.isEmpty else { throw AutomationError.invalidArgument("A conditional action requires a condition") }
            return .conditional(branches, fallback)
        }
        if let arrow = try topLevelArrow(text) {
            let target = String(text[..<arrow.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let expression = String(text[arrow.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty, !expression.isEmpty else { throw AutomationError.invalidArgument("An action assignment requires a target and right-hand expression") }
            return .assignment(target, expression)
        }
        if let opening = text.firstIndex(of: "("), text.last == ")" {
            let name = try MathEngine.validatedIdentifier(String(text[..<opening]))
            let inner = String(text[text.index(after: opening)..<text.index(before: text.endIndex)])
            let arguments = inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : try split(inner, separators: [","])
            guard arguments.count <= 64 else { throw MathError.resourceLimit("An action call supports at most 64 arguments") }
            return .invocation(name, arguments)
        }
        return .invocation(try MathEngine.validatedIdentifier(text), [])
    }

    private static func stripGroup(_ source: String) throws -> String {
        var remaining = source
        for _ in 0..<128 {
            try Task.checkCancellation()
            guard remaining.first == "(", remaining.last == ")" else { return remaining }
            var depth = 0, complete = true
            for index in remaining.indices {
                let character = remaining[index]
                if character == "(" { depth += 1 }
                if character == ")" { depth -= 1 }
                if depth == 0, index != remaining.index(before: remaining.endIndex) { complete = false; break }
            }
            if !complete || depth != 0 { return remaining }
            remaining = String(remaining.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw MathError.resourceLimit("Action grouping exceeds 128 levels")
    }

    private static func split(_ source: String, separators: Set<Character>) throws -> [String] {
        var stack: [Character] = [], start = source.startIndex, parts: [String] = [], scanned = 0
        let pairs: [Character: Character] = [")": "(", "]": "[", "}": "{"]
        for index in source.indices {
            if scanned & 1023 == 0 { try Task.checkCancellation() }; scanned += 1
            let character = source[index]
            if "([{".contains(character) { stack.append(character) }
            else if let opening = pairs[character] {
                guard stack.popLast() == opening else { throw AutomationError.invalidArgument("Unbalanced delimiters in an action") }
            } else if stack.isEmpty, separators.contains(character) {
                parts.append(String(source[start..<index]).trimmingCharacters(in: .whitespacesAndNewlines)); start = source.index(after: index)
            }
            guard stack.count <= 128 else { throw MathError.resourceLimit("Action expression nesting exceeds 128") }
        }
        guard stack.isEmpty else { throw AutomationError.invalidArgument("Unbalanced delimiters in an action") }
        parts.append(String(source[start...]).trimmingCharacters(in: .whitespacesAndNewlines))
        guard parts.allSatisfy({ !$0.isEmpty }) else { throw AutomationError.invalidArgument("An action contains an empty clause") }
        return parts
    }

    private static func topLevelArrow(_ source: String) throws -> Range<String.Index>? {
        var depth = 0, found: Range<String.Index>?, index = source.startIndex, scanned = 0
        while index < source.endIndex {
            if scanned & 1023 == 0 { try Task.checkCancellation() }; scanned += 1
            let character = source[index], next = source.index(after: index)
            if "([{".contains(character) { depth += 1 }
            if ")]}".contains(character) { depth -= 1 }
            if depth == 0, character == "-", next < source.endIndex, source[next] == ">" {
                guard found == nil else { throw AutomationError.invalidArgument("An assignment must contain one top-level arrow") }
                found = index..<source.index(after: next)
            }
            index = next
        }
        return found
    }
}
