import Foundation
import AxiomDocument
import AxiomMath

/// Keeps incomplete advanced input with the operation that owns it. A hidden
/// draft is never decoded on behalf of a different operation.
public struct MathToolParameterDrafts: Equatable, Sendable {
    private var sources: [String: String] = [:]

    public init() {}

    public subscript(operation: String) -> String {
        get { sources[operation] ?? "{}" }
        set { sources[operation] = newValue }
    }

    public static func acceptsParameters(_ operation: String) -> Bool {
        ["matrix", "regression", "regression.fit", "convert", "ode", "solve.system",
         "integrate", "limit", "series.analyze", "statistics", "distribution"].contains(operation)
    }

    public func arguments(for operation: String) throws -> [String: JSONValue] {
        guard Self.acceptsParameters(operation) else { return [:] }
        return try JSONDecoder().decode([String: JSONValue].self, from: Data(self[operation].utf8))
    }
}

public enum EquationSystemInputMode: String, CaseIterable, Sendable {
    case form, json
}

public struct EquationSystemInputRow: Equatable, Identifiable, Sendable {
    public let id: UUID
    public var source: String

    public init(id: UUID = UUID(), source: String = "") {
        self.id = id
        self.source = source
    }
}

/// Platform-independent state and request preparation used by the native sheet.
/// This is an input adapter for solve.system, not another equation solver.
public struct EquationSystemDraft: Equatable, Sendable {
    public var equations: [EquationSystemInputRow]
    public var automaticallyDetectUnknowns: Bool
    public var unknowns: String
    public var initialValues: String

    public init(equations: [String] = ["", ""], automaticallyDetectUnknowns: Bool = true,
                unknowns: String = "", initialValues: String = "") {
        self.equations = equations.map { EquationSystemInputRow(source: $0) }
        self.automaticallyDetectUnknowns = automaticallyDetectUnknowns
        self.unknowns = unknowns
        self.initialValues = initialValues
    }

    public mutating func addEquation() {
        guard equations.count < 256 else { return }
        equations.append(EquationSystemInputRow())
    }

    public mutating func removeEquation(id: UUID) {
        guard equations.count > 1 else { return }
        equations.removeAll { $0.id == id }
    }

    /// Native editors and their retained undo callbacks address a row by its
    /// stable identity. Removing an earlier row must not redirect a later edit.
    public func equationSource(id: UUID) -> String? {
        equations.first { $0.id == id }?.source
    }

    @discardableResult
    public mutating func setEquationSource(_ source: String, id: UUID) -> Bool {
        guard let index = equations.firstIndex(where: { $0.id == id }) else { return false }
        equations[index].source = source
        return true
    }

    /// Detect names syntactically: typing into a form must not evaluate the
    /// document, consume random values, or start a regression. Function globals
    /// are included, while lexical binders, constants and document parameters
    /// are excluded. Manual names always remain available for ambiguous cases.
    public func detectedUnknowns(in workspace: WorkspaceDocument) throws -> [String] {
        try Task.checkCancellation()
        var engine = MathEngine()
        NumericalFunctionBridge.install(into: &engine)
        let declarations = workspace.blocks.filter(\.enabled).compactMap(WorkspaceEvaluator.definition)
        let functions = Dictionary(grouping: declarations.filter { $0.parameters != nil }, by: \.name)
        let parser = MathParser(knownFunctions: engine.functionNames.union(functions.keys),
                                customFunctions: engine.customFunctionNames.union(functions.keys))
        var expressions: [MathExpression] = []
        for (index, row) in equations.enumerated() {
            try Task.checkCancellation()
            let source = row.source.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !source.isEmpty else { continue }
            do {
                expressions.append(try parser.parse(source))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw AutomationError.invalidArgument("第 \(index + 1) 行：\(error.localizedDescription)")
            }
        }

        // Prepare declarations only for reachable calls. Registering every body
        // would make an unrelated unfinished function break the form. Native
        // dispatch and special forms must not acquire a shadowed user's body.
        let nativeNames = engine.nativeFunctionNames
        func referencedFunction(_ rawName: String) -> String? {
            let name = MathEngine.canonicalIdentifier(rawName)
            guard !nativeNames.contains(name) else { return nil }
            if functions[name] != nil { return name }
            var base = name
            while base.last == "'" {
                base.removeLast()
                guard !nativeNames.contains(base) else { return nil }
                if functions[base] != nil { return base }
                if MathEngine.builtinFunctionNames.contains(base) || MathEngine.builtinFunctionNames.contains(base.lowercased()) { return nil }
            }
            return nil
        }
        var pending = expressions
        var visited = Set<String>()
        var reachable: [UserFunctionSource] = []
        var remaining = 100_000
        while let expression = pending.popLast() {
            try Task.checkCancellation()
            remaining -= 1
            guard remaining > 0 else { throw AutomationError.invalidArgument("自动识别涉及过多表达式，请手动填写未知数。") }
            switch expression {
            case .number, .real, .symbol: break
            case .unary(_, let value): pending.append(value)
            case .binary(_, let left, let right): pending.append(contentsOf: [left, right])
            case .list(let values): pending.append(contentsOf: values)
            case .piecewise(let branches, let otherwise):
                for branch in branches { pending.append(contentsOf: [branch.condition, branch.value]) }
                if let otherwise { pending.append(otherwise) }
            case .call(let rawName, let arguments):
                let name = MathEngine.canonicalIdentifier(rawName)
                if name == "builtin" { pending.append(contentsOf: arguments.dropFirst()) }
                else if name == "member", arguments.count >= 2 { pending.append(arguments[0]); pending.append(contentsOf: arguments.dropFirst(2)) }
                else { pending.append(contentsOf: arguments) }
                guard !MathEngine.dependencySpecialCall(name, count: arguments.count),
                      let reference = referencedFunction(name), visited.insert(reference).inserted,
                      let candidates = functions[reference], candidates.count == 1,
                      let function = candidates.first, let parameters = function.parameters else { continue }
                guard visited.count <= 256 else { throw AutomationError.invalidArgument("自动识别涉及过多函数，请手动填写未知数。") }
                reachable.append(UserFunctionSource(name: function.name, parameters: parameters, expression: function.expression))
                pending.append(try parser.parse(function.expression))
            }
        }
        try engine.defineAll(reachable)
        var symbols = Set<String>()
        for expression in expressions {
            try Task.checkCancellation()
            // The shared walker keeps each call site's with globals separate
            // from ordinary locals and from the callee's own formal parameters.
            symbols.formUnion(try engine.regressionDependencies(expression, parameters: []))
        }
        var known = MathEngine.builtinConstantNames
        known.formUnion(try WorkspaceEvaluator.declaredValueNames(in: workspace))
        return symbols.subtracting(known).sorted()
    }

    public func selectedUnknowns(in workspace: WorkspaceDocument) throws -> [String] {
        let names: [String]
        if automaticallyDetectUnknowns { names = try detectedUnknowns(in: workspace) }
        else {
            let parts = unknowns.split { $0.isWhitespace || $0 == "," || $0 == "，" || $0 == ";" || $0 == "；" }
            names = try parts.map { try MathEngine.validatedIdentifier(String($0)) }
        }
        guard !names.isEmpty, names.count <= 64 else {
            throw AutomationError.invalidArgument("请指定 1 到 64 个未知数；已在文档中定义的参数不会自动列为未知数。")
        }
        guard Set(names).count == names.count, names.allSatisfy({ !MathEngine.builtinConstantNames.contains($0) }) else {
            throw AutomationError.invalidArgument("未知数不能重复（包括 θ / theta 等别名），也不能使用内置常量。")
        }
        return names
    }

    public func request(in workspace: WorkspaceDocument) throws -> AutomationRequest {
        guard equations.count <= 256 else { throw AutomationError.invalidArgument("最多输入 256 行方程。") }
        let sources = equations.map { $0.source.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !sources.isEmpty else { throw AutomationError.invalidArgument("请至少输入一个方程。") }
        let names = try selectedUnknowns(in: workspace)
        var arguments: [String: JSONValue] = ["equations": try .from(sources), "unknowns": try .from(names),
                                              "document": try .from(workspace)]
        if !initialValues.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let engine = try WorkspaceEvaluator.makeEngine(workspace).0
            let initial = try engine.evaluate("[" + initialValues + "]").requireList().map { try $0.requireReal() }
            guard initial.count == names.count, initial.allSatisfy(\.isFinite) else {
                throw AutomationError.invalidArgument("初值数量必须与未知数一致，并且每个初值必须是有限实数。")
            }
            arguments["initial"] = try .from(initial)
        }
        return AutomationRequest(operation: "solve.system", arguments: arguments)
    }
}

/// Presentation claims follow the shared solver's completeness and verification
/// fields. Numerical failure is never relabelled as a proof of no solution.
public struct EquationSystemResultPresentation: Sendable {
    public let title: String
    public let solutionLabel: String
    public let solution: [String]
    public let residuals: [String]
    public let reducedMatrix: String?
    public let complete: Bool

    public init(_ result: JSONValue) {
        complete = result["isComplete"].boolValue == true
        let status = result["status"].stringValue
        switch status {
        case "unique": title = complete ? "唯一解" : "数值解（未证明唯一性）"
        case "none": title = complete ? "无解" : "未找到数值解（未证明无解）"
        case "infinite": title = complete ? "无穷多解" : "数值退化系统（未证明完整解集）"
        case "conditional": title = "带定义域条件的解集"
        case "candidate": title = "局部数值候选"
        default: title = "未能确定解集"
        }
        solutionLabel = status == "infinite" ? "一组特解" : status == "undetermined" ? "最后一次迭代值（未通过验算）" : "解或候选值"
        let values = result["solution"].objectValue ?? [:]
        let order = (try? result["unknowns"].decode([String].self)) ?? values.keys.sorted()
        solution = order.compactMap { name in
            guard let value = values[name], let text = Self.scalar(value) else { return nil }
            return "\(name) = \(text)"
        }
        residuals = (result["residuals"].arrayValue ?? []).enumerated().compactMap { index, value in
            guard let text = Self.scalar(value) else { return nil }
            return "第 \(index + 1) 式：左端 − 右端 = \(text)"
        }
        reducedMatrix = (try? result["rref"].decode(MathValue.self))?.description
    }

    private static func scalar(_ value: JSONValue) -> String? {
        if let exact = try? value.decode(MathValue.self) { return exact.description }
        if let number = value.numberValue, number.isFinite { return String(number) }
        return nil
    }
}
