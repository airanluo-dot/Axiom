import Foundation
import AxiomDocument
import AxiomMath

public struct WorkspaceNoteValue: Equatable, Sendable {
    public var text: String
    public var isError: Bool
    public var notes: [String]

    public init(text: String, isError: Bool = false, notes: [String] = []) {
        self.text = text; self.isError = isError; self.notes = notes
    }
}

/// Dynamic note values depend on the complete document, including variables,
/// angle mode and function definitions changed by editors that keep revision.
public struct WorkspaceNoteInput: Equatable, Sendable {
    public var document: WorkspaceDocument
    public var source: String

    public init(document: WorkspaceDocument, source: String) {
        self.document = document; self.source = source
    }

    public func evaluate() throws -> WorkspaceNoteEvaluation {
        try Task.checkCancellation()
        let runs = MathNoteTokenizer.tokens(in: source)
        let expressions = Array(Set(runs.filter { $0.kind == .value }.map(\.expression))).sorted()
        let formulas = Array(Set(runs.filter { $0.kind == .inlineFormula || $0.kind == .displayedFormula }.map(\.expression))).sorted()
        var values: [String: WorkspaceNoteValue] = [:]
        var parsed: [String: MathExpression] = [:]
        if !formulas.isEmpty, let parser = try? WorkspaceEvaluator.makeEngine(document, deferScalarDefinitions: true).0 {
            for formula in formulas.prefix(128) {
                try Task.checkCancellation()
                if let expression = try? parser.parse(formula) { parsed[formula] = expression }
            }
        }
        if !expressions.isEmpty {
            do {
                let context = try JSONValue.from(document)
                let service = AutomationService()
                for (index, expression) in expressions.enumerated() {
                    try Task.checkCancellation()
                    guard index < 128 else {
                        values[expression] = .init(text: "每篇笔记最多计算 128 个不同变量标记；请拆分笔记。", isError: true)
                        continue
                    }
                    do {
                        var arguments: [String: JSONValue] = ["document": context, "expression": .string(expression)]
                        if document.mode == .professional, document.settings.precision > 15 {
                            arguments["digits"] = .number(Double(document.settings.precision))
                        }
                        let result = try service.execute(.init(operation: "evaluate", arguments: arguments))
                        let text = try result["decimal"].stringValue ?? result["text"].stringValue ?? result.json()
                        values[expression] = .init(text: text, notes: result["notes"].arrayValue?.compactMap(\.stringValue) ?? [])
                    } catch is CancellationError { throw CancellationError() }
                    catch { values[expression] = .init(text: error.localizedDescription, isError: true) }
                }
            } catch is CancellationError { throw CancellationError() }
            catch {
                for expression in expressions { values[expression] = .init(text: error.localizedDescription, isError: true) }
            }
        }
        try Task.checkCancellation()
        return .init(input: self, values: values, parsedFormulas: parsed)
    }
}

public struct WorkspaceNoteEvaluation: Sendable {
    public let input: WorkspaceNoteInput
    public let values: [String: WorkspaceNoteValue]
    public let parsedFormulas: [String: MathExpression]

    public func current(for input: WorkspaceNoteInput) -> Self? {
        self.input == input ? self : nil
    }
}
