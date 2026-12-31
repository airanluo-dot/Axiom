import Foundation

public struct EquationDerivation: Codable, Sendable, Equatable {
    public let source: String
    public let variable: String
    public let solution: EquationSolution
    public let steps: [DerivationStep]
    public let domainNotes: [String]
}

extension MathEngine {
    /// Explains actual rational-polynomial operations recorded by one execution
    /// of the shared solver. Unresolved remainders retain its incomplete result;
    /// numerical candidates are never promoted to algebraic proof steps.
    public func explainSolve(_ source: String, variable rawVariable: String = "x", interval: ClosedRange<Double> = -100...100) throws -> EquationDerivation {
        let variable = try Self.validatedIdentifier(rawVariable)
        let original = try parse(source)
        let residual: MathExpression
        if case .binary(let operation, let left, let right) = original, ["=", "=="].contains(operation) { residual = .binary("-", left, right) }
        else { residual = original }
        var events: [PolynomialSolveEvent] = []
        let solution = try solveRecordingPolynomialSteps(source, variable: variable, interval: interval,
            tolerance: 1e-9, polynomialOnly: true) { events.append($0) }
        var steps: [DerivationStep] = []
        var rationalBranches: [Rational] = []
        var multiplicities: [Rational: Int] = [:]
        var remaining: [Polynomial] = []
        var emptyRootProofs: [[Rational]] = []
        var completedBranches: [String] = []
        var pendingBranches: [String] = []
        func step(_ before: String, _ after: String, _ rule: String, _ english: String, _ chinese: String) {
            steps.append(.init(expression: before, result: after, rule: rule, explanationEnglish: english, explanationChinese: chinese, path: []))
        }
        func branches(_ remainderEquation: String?) -> String {
            var expressions = rationalBranches.map { "\(variable) = \($0)" } + completedBranches
            if let remainderEquation { expressions.append("(" + remainderEquation + ")") }
            expressions += pendingBranches.map { "(" + $0 + ")" }
            return expressions.isEmpty ? "No real candidates" : expressions.joined(separator: " or ")
        }
        for event in events {
            try Task.checkCancellation()
            switch event {
            case .emptyOriginalDomain:
                step(source, "No value in the original domain", "empty-original-domain",
                     "An eager arithmetic subexpression is undefined throughout the interval. Cancelling or inverting it cannot create a solution.",
                     "原式中必须求值的算术子表达式在整个区间都无定义；约去或取倒数不能产生解。")
            case .rationalForm(let numerator, let denominator):
                step(source, residual.description + " = 0", "equal-subtraction",
                     "Subtract the right-hand side from both sides; keep the original domain restrictions.",
                     "两边同时减去右边，并保留原式的定义域限制。")
                let standard = numerator.expression(variable: variable).description + " = 0"
                if denominator.degree == 0, denominator.coefficients[0] == 1 {
                    step(residual.description + " = 0", standard, "collect-polynomial-terms",
                         "Use the shared engine's exact identities to collect rational coefficients of equal powers.",
                         "使用共享引擎的精确恒等变换合并同次幂，系数保留为精确分数。")
                } else {
                    let quotient = "(" + numerator.expression(variable: variable).description + ")/(" + denominator.expression(variable: variable).description + ") = 0"
                    step(residual.description + " = 0", quotient, "collect-rational-terms",
                         "Write the recognized rational residual with exact polynomial numerator and denominator; original exclusions remain in force.",
                         "把已识别的有理式写成精确多项式分子与分母，原定义域排除条件仍然有效。")
                    step(quotient, standard, "clear-nonzero-denominator",
                         "On the original domain the denominator is nonzero, so the fraction is zero exactly when its numerator is zero.",
                         "在原定义域内分母非零，因此分式为零当且仅当分子为零。")
                }
            case .excludedFactor(let before, let factor, let after, let condition):
                step(before.expression(variable: variable).description + " = 0", after.expression(variable: variable).description + " = 0", "divide-domain-excluded-factor",
                     "The original domain requires (\(condition.expression(variable: variable))) ≠ 0. Its common factor (\(factor.expression(variable: variable))) cannot vanish there, so divide by that factor without adding its excluded zeros.",
                     "原定义域要求 (\(condition.expression(variable: variable))) ≠ 0，因此公因式 (\(factor.expression(variable: variable))) 在原定义域内也非零。可除去该因式，但不能把被排除的零点加入解集。")
            case .rationalFactor(let before, let root, let after):
                let factor = MathExpression.binary("-", .symbol(variable), .number(root))
                let product = MathExpression.binary("*", factor, after.expression(variable: variable))
                step(before.expression(variable: variable).description, product.description, "factor-theorem-and-synthetic-division",
                     "For the current remaining polynomial P, exact substitution gives P(\(root)) = 0. The solver's exact division by \(variable) − (\(root)) has zero remainder. Earlier solution branches remain retained.",
                     "对当前剩余多项式 P，精确代入得到 P(\(root)) = 0。求解器实际除以 \(variable) − (\(root)) 后余数为零；此前保留的解分支不被删除。")
                let beforeBranches = branches(before.expression(variable: variable).description + " = 0")
                let repeated = multiplicities[root] != nil
                let multiplicity = (multiplicities[root] ?? 0) + 1
                multiplicities[root] = multiplicity
                if !repeated { rationalBranches.append(root) }
                step(beforeBranches, branches(after.expression(variable: variable).description + " = 0"), "zero-product-branches",
                     repeated
                        ? "The repeated factor increases its multiplicity to \(multiplicity). The branch \(variable) = \(root) was already retained; it is not another distinct solution. Keep the remaining-polynomial branch as well."
                        : "The zero-product rule retains both \(variable) = \(root) and the remaining polynomial equal to zero. Do not divide away a possible solution; original-domain and interval checks follow.",
                     repeated
                        ? "该重复因式的重数增加到 \(multiplicity)。\(variable) = \(root) 分支已保留，不重复计作另一个不同的解；同时保留余式为零的分支。"
                        : "由零积法则，保留 \(variable) = \(root) 或剩余多项式为零两个分支。不能直接除去可能的解；随后还需检验原定义域与区间。")
            case .squareFreeReduction(let before, let repeated, let after):
                step(branches(before.expression(variable: variable).description + " = 0"),
                     branches(after.expression(variable: variable).description + " = 0"), "square-free-distinct-roots",
                     "The shared solver computed G = gcd(P,P′) = \(repeated.expression(variable: variable)) and divided P by G exactly. For a nonzero polynomial over the rationals, P = 0 and P/G = 0 have the same distinct real roots, with repeated multiplicities removed. This is equivalence of zero sets, not the polynomial identity P = P/G. Keep the original domain and all earlier candidate branches.",
                     "共享求解器实际计算 G = gcd(P,P′) = \(repeated.expression(variable: variable))，并将 P 精确除以 G。有理系数非零多项式的 P = 0 与 P/G = 0 具有相同的不同实根，只去掉重复重数。这是零点集合等价，不是多项式恒等式 P = P/G。原定义域及此前所有候选分支仍保留。")
            case .nativeFactorization(let before, let content, let factors):
                let terms = factors.map { factor -> MathExpression in
                    let polynomial = factor.polynomial.expression(variable: variable)
                    return factor.multiplicity == 1 ? polynomial
                        : .binary("^", polynomial, .number(Rational(Int64(factor.multiplicity))))
                }
                let product = terms.reduce(MathExpression.number(content)) { .binary("*", $0, $1) }
                step(before.expression(variable: variable).description, product.description, "native-exact-polynomial-factorization",
                     "The native exact polynomial backend returned these factors and multiplicities. The bridge verified their complete coefficientwise product against this polynomial. This step records that verified identity; it does not present the backend's internal factor-finding steps.",
                     "原生精确多项式后端返回这些因式与重数，桥接层已逐系数验证完整乘积等于此多项式。本步记录这个经过验证的恒等式，不展示或编造后端内部寻找因式的步骤。")
                let alternatives = factors.map { $0.polynomial.expression(variable: variable).description + " = 0" }.joined(separator: " or ")
                step(branches(before.expression(variable: variable).description + " = 0"), branches(alternatives), "zero-product-factor-branches",
                     "The content \(content) is nonzero. A product is zero exactly when at least one factor is zero; a repeated factor adds no distinct root. Keep every factor branch and all earlier rational candidates, then apply the original-domain and exact interval checks.",
                     "常数因子 \(content) 非零。乘积为零当且仅当至少一个因式为零，重复因式不增加不同的根。保留每个因式分支及此前的有理候选，再检验原定义域与精确区间。")
            case .remainder(let polynomial): remaining.append(polynomial)
            case .noRealRoots(let polynomial): emptyRootProofs.append(polynomial.coefficients)
            }
        }
        for (index, polynomial) in remaining.enumerated() {
            try Task.checkCancellation()
            pendingBranches = remaining.dropFirst(index + 1).map { $0.expression(variable: variable).description + " = 0" }
            let standard = polynomial.expression(variable: variable).description + " = 0"
            if emptyRootProofs.contains(where: { $0 == polynomial.coefficients }) {
                step(branches(standard), branches(nil), "native-sturm-no-real-roots",
                     "The same solve execution obtained an exact zero real-root count from the native Sturm backend for this squarefree integer polynomial. This branch has no solutions on the real line. Retain the original domain, every other factor branch and earlier candidates; no claim about complex roots is made. This records the verified count, not the backend's internal Sturm sequence.",
                     "同一次求解对该平方自由整系数多项式实际调用原生 Sturm 实根计数，精确结果为零，因此该分支在实数轴上无解。原定义域、其他因式分支及此前候选仍保留；此结论不否定复根。本步记录已验证的计数，不编造后端内部的 Sturm 序列。")
            } else if polynomial.degree == 0 {
                if polynomial.coefficients[0].isZero {
                    step(branches(standard), "0 = 0", "identity",
                         "The equality is an identity wherever its original expression is defined.",
                         "原式有定义的范围内，该等式恒成立。")
                } else {
                    step(branches(standard), branches(nil), rationalBranches.isEmpty ? "contradiction" : "discard-nonzero-remainder",
                         "This remaining nonzero constant cannot equal zero. It adds no solution; retain any root branches found earlier.",
                         "剩余的非零常数不可能等于零，该分支不增加解；此前找到的根分支仍须保留。")
                }
            } else if polynomial.degree == 1 {
                let a = polynomial.coefficients[1], b = polynomial.coefficients[0]
                let isolated = "(\(a))*\(variable) = \(-b)"
                step(branches(standard), branches(isolated), "isolate-linear-term", "Subtract the constant term on the remaining linear branch.", "在剩余一次方程分支的两边同时减去常数项。")
                let answer = try (-b).divided(by: a)
                step(branches(isolated), branches("\(variable) = \(answer)"), "divide-nonzero-coefficient", "Divide this branch by its nonzero coefficient \(a); retain earlier root branches.", "该分支的系数 \(a) 非零，两边同时除以该系数，并保留此前的根分支。")
                completedBranches.append("\(variable) = \(answer)")
            } else if polynomial.degree == 2 {
                let c = polynomial.coefficients[0], b = polynomial.coefficients[1], a = polynomial.coefficients[2]
                let half = try b.divided(by: Rational(2) * a)
                let discriminant = b * b - Rational(4) * a * c
                let square = try discriminant.divided(by: Rational(4) * a * a)
                let completed = "(\(variable) + (\(half)))^2 = \(square)"
                step(branches(standard), branches(completed), "complete-square",
                     "On the remaining quadratic branch, divide by nonzero a = \(a), then add (b/(2a))² to both sides. The right-hand side is (b²−4ac)/(4a²); earlier root branches remain.",
                     "在剩余二次方程分支中，先除以非零的 a = \(a)，再在两边加上 (b/(2a))² 配方；右边为 (b²−4ac)/(4a²)，此前的根分支仍保留。")
                if discriminant < 0 {
                    step(branches(completed), branches(nil), "negative-discriminant",
                         "A real square is nonnegative, but this branch has a negative right-hand side. This quadratic branch contributes no real root.",
                         "实数的平方不能为负，而该分支右边为负，因此这个二次分支不贡献实根。")
                } else {
                    let left = "(\(-b) - builtin(sqrt,\(discriminant)))/(\(Rational(2) * a))"
                    let right = "(\(-b) + builtin(sqrt,\(discriminant)))/(\(Rational(2) * a))"
                    let candidates = discriminant.isZero ? "\(variable) = \(right)" : "\(variable) = \(left) or \(variable) = \(right)"
                    step(branches(completed), branches(candidates), discriminant.isZero ? "double-root" : "both-square-root-signs",
                         discriminant.isZero ? "The square root is zero, giving one repeated root on this branch." : "Retain both signs of the mathematical square root, then subtract b/(2a). These remain candidates until the original-domain and exact interval checks.",
                         discriminant.isZero ? "平方根为零，此分支的两种符号得到同一个重根。" : "对数学平方根保留正负两种符号，再移去 b/(2a)。这些仍是候选根，须接受原式与精确区间检验。")
                    completedBranches.append(candidates)
                }
            } else {
                step(branches(standard), branches(standard) + "; the remaining polynomial branch is unresolved", "unresolved-polynomial-remainder",
                     "A degree \(polynomial.degree) factor branch remains beyond the implemented exact linear and quadratic root methods. Keep every other branch and earlier candidate. Rational factorization alone does not solve this real-root problem; checked numerical candidates do not establish completeness of the equation.",
                     "此 \(polynomial.degree) 次因式分支仍超出已实现的精确一次与二次求根方法。保留其他所有分支及此前的候选；有理因式分解本身不能解出这个实根问题，经过检验的数值候选也不能证明整个方程的解集完整。")
                completedBranches.append(standard)
            }
        }
        let final: String
        switch solution.status {
        case .finite:
            let exact = solution.exactRoots.isEmpty ? "none established" : solution.exactRoots.joined(separator: ", ")
            let coordinates = solution.roots.map { String($0) }.joined(separator: ", ")
            final = "Exact accepted values: [\(exact)]; display coordinates for all accepted values: [\(coordinates)]; "
                + (solution.isComplete ? "complete in the requested interval" : "completeness not established")
        case .none: final = "No real solutions in the requested interval"
        case .identity: final = "Every value in the requested interval where the original equation is defined"
        case .undetermined: final = "No solution set established; completeness remains unresolved"
        }
        step(steps.last?.result ?? source, final, "original-domain-and-interval-check",
             "Use the same solver's original-expression checks and interval [\(interval.lowerBound), \(interval.upperBound)]. The exact-value list identifies some of the same accepted roots represented by the displayed coordinates, not additional roots; different exact values may share a display coordinate. "
                + (solution.isComplete ? "The shared result establishes completeness in this interval." : "The shared result does not establish completeness; numerical candidates are not an algebraic proof."),
             "使用同一次共享求解的原式检验与区间 [\(interval.lowerBound), \(interval.upperBound)]。精确值只是全部显示坐标所表示结果的子集，不是额外的根；不同精确值也可能显示为同一个坐标。"
                + (solution.isComplete ? "共享结果已证明在该区间内完整。" : "共享结果尚未证明完整；数值候选不能充当代数证明。"))
        let restrictions = try algebraicDomainRestrictions(residual).map(\.description)
        return EquationDerivation(source: source, variable: variable, solution: solution, steps: steps,
                                  domainNotes: restrictions + solution.notes + ["Factor steps record the same solve execution. Candidate branches still require original-domain and interval validation."])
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
        if remaining.degree > 0 {
            notes.append("The displayed steps cover rational linear factors and synthetic division. The native exact polynomial backend factors the remaining part for the final result; its internal factorization steps are not included in this derivation.")
        }
        return .init(operation: "factor", source: source, variable: variable, result: result, steps: steps, domainNotes: notes)
    }
}
