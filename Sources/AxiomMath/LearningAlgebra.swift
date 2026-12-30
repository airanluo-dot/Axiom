import Foundation

public struct EquationDerivation: Codable, Sendable, Equatable {
    public let source: String
    public let variable: String
    public let solution: EquationSolution
    public let steps: [DerivationStep]
    public let domainNotes: [String]
}

extension MathEngine {
    /// A concrete sequence of algebraic identities for exact real linear and
    /// quadratic equations. The final solution set is still the shared solver's
    /// domain-checked result in the caller's interval.
    public func explainSolve(_ source: String, variable rawVariable: String = "x", interval: ClosedRange<Double> = -100...100) throws -> EquationDerivation {
        let variable = try Self.validatedIdentifier(rawVariable)
        let original = try parse(source)
        let residual: MathExpression
        if case .binary(let operation, let left, let right) = original, ["=", "=="].contains(operation) { residual = .binary("-", left, right) }
        else { residual = original }
        guard let polynomial = try polynomial(residual, variable: variable), polynomial.degree <= 2 else {
            throw MathError.unsupported("Equation derivations currently require an exact real linear or quadratic polynomial")
        }
        let solution = try solve(source, variable: variable, interval: interval)
        var steps: [DerivationStep] = []
        func step(_ before: String, _ after: String, _ rule: String, _ english: String, _ chinese: String) {
            steps.append(.init(expression: before, result: after, rule: rule, explanationEnglish: english, explanationChinese: chinese, path: []))
        }
        let standard = polynomial.expression(variable: variable).description + " = 0"
        step(source, residual.description + " = 0", "equal-subtraction", "Subtract the right-hand side from both sides; the solution set is unchanged on the original domain.", "两边同时减去右边，在原定义域内保持解集不变。")
        step(residual.description + " = 0", standard, "collect-polynomial-terms", "Expand and collect exact rational coefficients of equal powers.", "展开并合并同次幂，系数始终保留为精确分数。")
        if polynomial.degree == 0 {
            let valid = polynomial.coefficients[0].isZero
            step(standard, valid ? "0 = 0" : polynomial.coefficients[0].description + " = 0", valid ? "identity" : "contradiction",
                 valid ? "The equality is an identity wherever its original expression is defined." : "A nonzero constant cannot equal zero.",
                 valid ? "原式有定义的范围内，该等式恒成立。" : "非零常数不可能等于零。")
        } else if polynomial.degree == 1 {
            let a = polynomial.coefficients[1], b = polynomial.coefficients[0]
            let isolated = "(\(a))*\(variable) = \(-b)"
            step(standard, isolated, "isolate-linear-term", "Subtract the constant term from both sides.", "两边同时减去常数项。")
            let answer = try (-b).divided(by: a)
            step(isolated, "\(variable) = \(answer)", "divide-nonzero-coefficient", "Divide both sides by the nonzero coefficient \(a).", "系数 \(a) 非零，两边同时除以该系数。")
        } else {
            let c = polynomial.coefficients[0], b = polynomial.coefficients[1], a = polynomial.coefficients[2]
            let half = try b.divided(by: Rational(2) * a)
            let discriminant = b * b - Rational(4) * a * c
            let square = try discriminant.divided(by: Rational(4) * a * a)
            let completed = "(\(variable) + (\(half)))^2 = \(square)"
            step(standard, completed, "complete-square",
                 "Divide by nonzero a = \(a), then add (b/(2a))² to both sides. The right-hand side is (b²−4ac)/(4a²).",
                 "先除以非零的 a = \(a)，再在两边加上 (b/(2a))² 配方；右边为 (b²−4ac)/(4a²)。")
            if discriminant < 0 {
                step(completed, "No real solution", "negative-discriminant", "A real square is nonnegative, but the right-hand side is negative.", "实数的平方不能为负，而等式右边为负，因此无实数解。")
            } else {
                let left = "(\(-b) - sqrt(\(discriminant)))/(\(Rational(2) * a))"
                let right = "(\(-b) + sqrt(\(discriminant)))/(\(Rational(2) * a))"
                let candidates = discriminant.isZero ? "\(variable) = \(right)" : "\(variable) = \(left) or \(variable) = \(right)"
                step(completed, candidates, discriminant.isZero ? "double-root" : "both-square-root-signs",
                     discriminant.isZero ? "The square root is zero, giving one repeated root." : "Retain both signs when taking a square root, then subtract b/(2a).",
                     discriminant.isZero ? "平方根为零，两种符号得到同一个重根。" : "开平方时保留正负两种符号，再移去 b/(2a)。")
            }
        }
        let final = solution.status == .finite
            ? (solution.exactRoots.isEmpty ? solution.roots.map { String($0) }.joined(separator: ", ") : solution.exactRoots.joined(separator: ", "))
            : solution.status.rawValue
        step(steps.last?.result ?? standard, final, "original-domain-and-interval-check",
             "Substitute candidates in the original expression, retain its exclusions, and restrict results to [\(interval.lowerBound), \(interval.upperBound)].",
             "把候选解代回原式，保留原定义域排除点，并筛选到区间 [\(interval.lowerBound), \(interval.upperBound)]。")
        let restrictions = try algebraicDomainRestrictions(residual).map(\.description)
        return EquationDerivation(source: source, variable: variable, solution: solution, steps: steps,
                                  domainNotes: restrictions + solution.notes + ["Real solutions are reported in the requested interval."])
    }

    /// Traces the real shared simplifier/expander at each changed subexpression.
    /// No step is produced by a language model or by an independent calculator.
    public func explainAlgebra(_ source: String, operation: String = "simplify", variable rawVariable: String = "x") throws -> SymbolicDerivation {
        guard ["simplify", "expand", "factor"].contains(operation) else { throw MathError.unsupported("Algebra explanations support simplify, expand and factor") }
        let variable = try Self.validatedIdentifier(rawVariable), original = try parse(source)
        if operation == "factor" { return try explainFactor(source, expression: original, variable: variable) }
        var steps: [DerivationStep] = []
        var visited = 0
        func transform(_ expression: MathExpression) throws -> MathExpression {
            try operation == "simplify" ? simplify(expression) : expand(expression)
        }
        func visit(_ expression: MathExpression, path: [Int]) throws {
            try Task.checkCancellation()
            visited += 1
            guard visited <= 500 else { throw MathError.resourceLimit("Algebra explanation exceeds 500 subexpressions") }
            switch expression {
            case .unary(_, let child): try visit(child, path: path + [0])
            case .binary(_, let left, let right): try visit(left, path: path + [0]); try visit(right, path: path + [1])
            case .call(_, let values), .list(let values): for (index, value) in values.enumerated() { try visit(value, path: path + [index]) }
            case .piecewise(let branches, let otherwise):
                for (index, branch) in branches.enumerated() { try visit(branch.value, path: path + [index]) }
                if let otherwise { try visit(otherwise, path: path + [branches.count]) }
            default: break
            }
            let result = try transform(expression)
            guard result != expression else { return }
            let rule: String, english: String, chinese: String
            if case .binary("*", _, _) = expression, operation == "expand" {
                rule = "distributive-law"; english = "Distribute multiplication across sums while retaining domain restrictions."; chinese = "使用乘法分配律展开，并保留定义域限制。"
            } else if case .binary("^", _, _) = expression, operation == "expand" {
                rule = "finite-integer-power"; english = "Expand the supported nonnegative integer power as a finite product."; chinese = "把支持的非负整数次幂展开为有限乘积。"
            } else {
                rule = "exact-algebraic-identity"; english = "Apply the implemented exact arithmetic and algebraic identities without removing an undefined subexpression."; chinese = "使用已实现的精确算术与代数恒等式，不删除导致原式无定义的子表达式。"
            }
            steps.append(.init(expression: expression.description, result: result.description, rule: rule, explanationEnglish: english, explanationChinese: chinese, path: path))
        }
        try visit(original, path: [])
        return .init(operation: operation, source: source, variable: variable, result: try transform(original), steps: steps,
                     domainNotes: try algebraicDomainRestrictions(original).map(\.description))
    }

    private func explainFactor(_ source: String, expression: MathExpression, variable: String) throws -> SymbolicDerivation {
        guard var remaining = try polynomial(expression, variable: variable) else { throw MathError.unsupported("Factor explanations require an exact rational polynomial") }
        var steps: [DerivationStep] = []
        while remaining.degree > 0 {
            try Task.checkCancellation()
            guard let root = try rationalRoot(remaining) else { break }
            let before = remaining.expression(variable: variable)
            guard remaining.value(at: root).isZero else { throw MathError.domain("The proposed rational factor failed exact substitution") }
            let quotient = remaining.dividedByLinearRoot(root)
            let divisor = MathExpression.binary("-", .symbol(variable), .number(root))
            let result = MathExpression.binary("*", divisor, quotient.expression(variable: variable))
            steps.append(.init(expression: before.description, result: result.description, rule: "factor-theorem-and-synthetic-division",
                               explanationEnglish: "Exact substitution gives P(\(root)) = 0. Divide by \(variable) − (\(root)); the remainder is exactly zero.",
                               explanationChinese: "精确代入得到 P(\(root)) = 0，因此可提取因式 \(variable) − (\(root))；综合除法的余数为零。", path: []))
            remaining = quotient
        }
        let result = try factor(source, variable: variable)
        var notes = try algebraicDomainRestrictions(expression).map(\.description)
        if remaining.degree > 0 { notes.append("The remaining polynomial is retained exactly. Exhausting the bounded rational-root search does not prove general irreducibility.") }
        return .init(operation: "factor", source: source, variable: variable, result: result, steps: steps, domainNotes: notes)
    }
}
