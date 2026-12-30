import Foundation

public struct DerivationStep: Codable, Sendable, Equatable {
    public var expression: String
    public var result: String
    public var rule: String
    public var explanationEnglish: String
    public var explanationChinese: String
    /// Child indices locating this expression in the original syntax tree.
    public var path: [Int]
    public init(expression: String, result: String, rule: String, explanationEnglish: String, explanationChinese: String, path: [Int]) {
        self.expression = expression; self.result = result; self.rule = rule
        self.explanationEnglish = explanationEnglish; self.explanationChinese = explanationChinese; self.path = path
    }
}

public struct SymbolicDerivation: Codable, Sendable, Equatable {
    public var operation: String
    public var source: String
    public var variable: String
    public var result: MathExpression
    public var steps: [DerivationStep]
    public var domainNotes: [String]
    public init(operation: String, source: String, variable: String, result: MathExpression, steps: [DerivationStep], domainNotes: [String]) {
        self.operation = operation; self.source = source; self.variable = variable; self.result = result; self.steps = steps; self.domainNotes = domainNotes
    }
}

extension MathEngine {
    /// Rule explanations come from the same symbolic engine as the result.
    /// No language model produces or verifies the mathematical steps.
    public func explainDerivative(_ source: String, variable rawVariable: String = "x") throws -> SymbolicDerivation {
        let variable = Self.canonicalIdentifier(rawVariable)
        let expression = try parse(source)
        var steps: [DerivationStep] = []
        func visit(_ expression: MathExpression, path: [Int]) throws {
            guard steps.count < 500 else { throw MathError.resourceLimit("Step-by-step explanation is limited to 500 subexpressions") }
            let rule: String, english: String, chinese: String
            switch expression {
            case .number, .real:
                rule = "constant"; english = "A constant has derivative zero."; chinese = "常数的导数为零。"
            case .symbol(let name):
                rule = name == variable ? "variable" : "constant-parameter"
                english = name == variable ? "The differentiation variable has derivative one." : "A parameter independent of the differentiation variable is treated as constant."
                chinese = name == variable ? "自变量对自身求导，结果为一。" : "与求导变量无关的参数按常数处理。"
            case .unary(_, let child):
                try visit(child, path: path + [0]); rule = "constant-factor"
                english = "A constant multiplier can remain outside the derivative."; chinese = "常数因子可以保留在导数外。"
            case .binary(let op, let left, let right):
                try visit(left, path: path + [0]); try visit(right, path: path + [1])
                switch op {
                case "+", "-": rule = "sum-difference"; english = "Differentiate each term and retain its sign."; chinese = "分别对各项求导，并保留原来的加减号。"
                case "*": rule = "product"; english = "For u·v, use u′·v + u·v′."; chinese = "对 u·v 使用乘积法则：u′·v + u·v′。"
                case "/": rule = "quotient"; english = "For u/v, use (u′·v − u·v′)/v² and retain v ≠ 0."; chinese = "对 u/v 使用商法则：(u′·v − u·v′)/v²，并保留 v ≠ 0 的限制。"
                case "^":
                    if right.symbols.contains(variable) { rule = "variable-power"; english = "Differentiate a variable exponent using the logarithmic power rule on its valid domain."; chinese = "指数含有自变量，使用对数求导法则，并保留适用的定义域。" }
                    else { rule = "power-chain"; english = "For uⁿ with constant n, use n·uⁿ⁻¹·u′, with the original domain retained."; chinese = "当 n 为常数时，对 uⁿ 使用 n·uⁿ⁻¹·u′，并保留原式的定义域。" }
                default: throw MathError.unsupported("A relation is not a differentiable scalar expression")
                }
            case .call(let name, let arguments):
                if name == "onDomain", arguments.count == 2 {
                    try visit(arguments[1], path: path + [1])
                    rule = "retained-domain"
                    english = "Differentiate the value while retaining the source domain. Known excluded boundaries remain excluded."
                    chinese = "对结果求导，同时保留原式的定义域；已知不可导或尚未证明可导的边界继续排除。"
                } else if name == "builtin", let first = arguments.first, case .symbol(let standardName) = first {
                    for (index, argument) in arguments.dropFirst().enumerated() { try visit(argument, path: path + [index + 1]) }
                    rule = "builtin-\(standardName)"
                    english = "Use the standard mathematical meaning of \(standardName), independently of a same-named document definition."
                    chinese = "使用 \(standardName) 的标准数学含义，不受文档中同名自定义函数或常数的影响。"
                } else {
                    for (index, argument) in arguments.enumerated() { try visit(argument, path: path + [index]) }
                    if userFunctions[name] == nil, nativeFunctions[name] == nil, primeReference(name) != nil {
                        rule = "prime-chain"
                        english = "Prime notation names a symbolic function derivative. Differentiate that verified expression and apply the chain rule to the supplied input."
                        chinese = "撇号表示函数的符号导数。对该已计算的导函数继续求导，并对传入的自变量使用链式法则。"
                    } else if userFunctions[name] == nil, nativeFunctions[name] == nil, ["floor", "ceil", "trunc", "round", "sign", "sgn"].contains(name.lowercased()) {
                        rule = "piecewise-constant"
                        english = "The derivative is zero away from jumps when the inner expression is differentiable. Jump points and unverified inner boundaries remain excluded."
                        chinese = "在避开跳跃点且内层表达式可导的区间内，导数为零；跳跃点及尚未证明可导的内层边界继续排除。"
                    } else {
                        rule = "chain-\(name)"; english = "Apply the verified derivative rule for \(name), then multiply by the derivative of its inner expression."; chinese = "使用 \(name) 的已实现求导规则，再乘以内层表达式的导数。"
                    }
                }
            case .list(let values):
                for (index, value) in values.enumerated() { try visit(value, path: path + [index]) }
                rule = "list"; english = "Differentiate each list entry independently."; chinese = "分别对列表中的每一项求导。"
            case .piecewise(let branches, let otherwise):
                for (index, branch) in branches.enumerated() { try visit(branch.value, path: path + [index]) }
                if let otherwise { try visit(otherwise, path: path + [branches.count]) }
                rule = "piecewise-interior"; english = "Differentiate inside each branch. Boundary points require a separate differentiability check and are excluded conservatively."; chinese = "在各分段内部求导。分界点需要单独检验可导性，本结果保守地排除这些点。"
            }
            let derived = try derivative(expression, variable: variable)
            steps.append(DerivationStep(expression: expression.description, result: derived.description, rule: rule, explanationEnglish: english, explanationChinese: chinese, path: path))
        }
        try visit(expression, path: [])
        return SymbolicDerivation(operation: "differentiate", source: source, variable: variable, result: try derivative(expression, variable: variable), steps: steps, domainNotes: ["Original denominator restrictions are preserved.", "Piecewise boundaries and absolute-value corners require separate differentiability checks.", "These are implemented symbolic rules, not a general proof system."])
    }
}
