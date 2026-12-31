import Foundation

/// Short, offline explanations for the inspector and the machine interfaces.
/// Illustrations are fixed teaching material, separate from computed results.
public struct LearningConcept: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let chinese: String
    public let english: String
    public let explanationChinese: String
    public let explanationEnglish: String
    public let example: String

    init(_ id: String, _ chinese: String, _ english: String, _ zh: String, _ en: String, _ example: String) {
        self.id = id
        self.chinese = chinese
        self.english = english
        self.explanationChinese = zh
        self.explanationEnglish = en
        self.example = example
    }

    public func title(bilingual: Bool) -> String {
        bilingual ? chinese + " / " + english : chinese
    }
}

public enum LearningReference {
    public static let concepts: [LearningConcept] = [
        .init("domain", "定义域", "Domain",
              "使原表达式有意义的所有输入。约分后仍须保留原式排除的值。",
              "The inputs for which the original expression is defined. Canceling a factor does not restore excluded inputs.",
              "(x²−1)/(x−1),  x ≠ 1"),
        .init("zero", "零点", "Zero",
              "在定义域内使函数值等于零的输入。",
              "An input in the domain where the function equals zero.",
              "x²−4 = 0  ⇒  x = −2, 2"),
        .init("stationary-point", "驻点", "Stationary point",
              "导数等于零的点。函数在驻点两侧仍可能沿同一方向变化。",
              "A point where the derivative is zero. The function can still increase on both sides.",
              "f(x) = x³,  f′(0) = 0"),
        .init("intersection", "交点", "Intersection",
              "同时满足两条或多条关系的点。代回各原式可以检验它。",
              "A point satisfying all of the given relations. Check it in each original relation.",
              "y = x²,  y = x  ⇒  (0, 0), (1, 1)"),
        .init("range", "值域", "Range",
              "当输入取遍定义域时，函数实际能达到的所有输出。",
              "The outputs attained as the input varies over the domain.",
              "f(x) = x²,  x ∈ ℝ  ⇒  f(x) ≥ 0"),
        .init("local-extremum", "局部极值", "Local extremum",
              "函数值在附近的定义域内最大或最小。尖点也可能产生极值。",
              "A maximum or minimum relative to nearby inputs in the domain. A corner can be an extremum.",
              "f(x) = |x|,  f(0) = 0"),
        .init("inflection", "拐点", "Inflection point",
              "曲线凹凸性发生改变的点。二阶导数为零还需要检查两侧。",
              "A point where concavity changes. When the second derivative vanishes, check both sides.",
              "f(x) = x³,  f″(x) = 6x"),
        .init("asymptote", "渐近线", "Asymptote",
              "曲线在极限过程中不断接近的直线。竖直渐近线至少一侧的函数值无界趋向正或负无穷。",
              "A line approached by a curve in a limit. At a vertical asymptote at least one one-sided limit is infinite.",
              "y = 1/x,  x = 0,  y = 0"),
        .init("hole", "可去间断点", "Removable discontinuity",
              "极限存在且有限，但函数值缺失或与极限不同。",
              "The limit exists and is finite, but the value is missing or differs from the limit.",
              "(x²−1)/(x−1) → 2  (x → 1)"),
        .init("period", "周期", "Period",
              "使定义域和函数值一起重复的正平移量。",
              "A positive shift that preserves the domain and repeats all function values.",
              "sin(x+2π) = sin(x)"),
        .init("extraneous-root", "增根", "Extraneous root",
              "变形后的方程产生、代回原式却不满足的候选解。",
              "A candidate produced by a transformation that fails the original equation.",
              "√x = −1  ⇒  x = 1,  √1 ≠ −1"),
        .init("multiplicity", "根的重数", "Root multiplicity",
              "对应的一次因式在多项式中重复出现的次数。",
              "The exponent of the corresponding linear factor after complete collection.",
              "(x−3)²(x+1) = 0"),
        .init("discriminant", "判别式", "Discriminant",
              "实系数二次方程的判别式为正、零、负时，分别有两个、一个、零个不同实根。",
              "For a real quadratic, a positive, zero or negative discriminant gives two, one or no distinct real roots.",
              "ax²+bx+c = 0,  a ≠ 0,  Δ = b²−4ac"),
        .init("complex-modulus", "复数的模", "Complex modulus",
              "复平面上表示该复数的点到原点的距离。",
              "The distance from the point representing a complex number to the origin.",
              "|3+4i| = 5"),
        .init("radian", "弧度", "Radian",
              "圆心角的弧度大小等于对应弧长除以半径。",
              "An angle in radians equals its subtended arc length divided by the circle radius.",
              "π rad = 180°"),
        .init("limit", "极限", "Limit",
              "输入趋近目标时输出趋近的值。检查双侧极限时，左右极限应一致。",
              "The value approached by the output. For a two-sided limit at an interior point, both sides must agree.",
              "lim (sin x)/x = 1  (x → 0, rad)"),
        .init("derivative", "导数", "Derivative",
              "函数的瞬时变化率。它是割线斜率在两点趋于重合时的极限。",
              "The instantaneous rate of change, obtained as the limit of secant slopes.",
              "f(x) = x²  ⇒  f′(3) = 6"),
        .init("tangent", "切线", "Tangent line",
              "在可导点，曲线的切线经过该点，斜率等于该点的导数。",
              "At a differentiable point the tangent passes through the point with slope equal to the derivative.",
              "y = x²,  (1, 1)  ⇒  y = 2x−1"),
        .init("definite-integral", "定积分", "Definite integral",
              "函数在区间上的累积量。曲线在横轴下方的部分带负号。",
              "Accumulation over an interval. Regions below the horizontal axis contribute negative signed area.",
              "∫₀¹ 2x dx = 1"),
        .init("differential-equation", "微分方程", "Differential equation",
              "包含未知函数及其导数的方程。初始条件可用于确定特定解。",
              "An equation relating an unknown function and its derivatives. Initial conditions can select a particular solution.",
              "y′ = y,  y(0) = 1  ⇒  y = eˣ"),
        .init("vector", "向量", "Vector",
              "具有大小和方向的量。终点坐标减去起点坐标得到位移分量。",
              "A quantity with magnitude and direction. Subtract the initial coordinates from the final coordinates for displacement.",
              "(4, 6) − (1, 2) = (3, 4)"),
        .init("dot-product", "点积", "Dot product",
              "将对应分量相乘后求和。两个非零实向量的点积为零时互相垂直。",
              "The sum of products of corresponding components. Two nonzero real vectors are perpendicular when the dot product is zero.",
              "(1, 2) · (2, −1) = 0"),
        .init("determinant", "行列式", "Determinant",
              "方阵对应的有向体积缩放因子。行列式非零时方阵可逆。",
              "The signed volume scale of a square matrix. A nonzero determinant implies invertibility.",
              "det([[1,2],[3,4]]) = −2"),
        .init("rank", "秩", "Rank",
              "矩阵中线性无关列的最大个数，也等于线性无关行的最大个数。",
              "The largest number of independent columns, equal to the largest number of independent rows.",
              "rank([[1,2],[2,4]]) = 1"),
        .init("eigenvalue", "特征值", "Eigenvalue",
              "矩阵作用于某个非零向量后，结果等于该向量乘以这个数。",
              "A scalar by which a matrix scales a particular nonzero vector.",
              "Av = λv,  v ≠ 0"),
        .init("arc", "圆弧", "Circular arc",
              "圆周的一段。求交点时还要检查候选点是否落在所选弧段上。",
              "Part of a circle. An intersection with the circle must also lie on the selected arc.",
              "s = rθ  (θ ≥ 0, rad)"),
        .init("midpoint", "中点", "Midpoint",
              "线段上到两个端点距离相同的点。各坐标分别取平均。",
              "The point halfway along a segment, found by averaging corresponding endpoint coordinates.",
              "A(−2, 0),  B(4, 6)  ⇒  M(1, 3)"),
        .init("median", "中位数", "Median",
              "将数据排序后取中间值。个数为偶数时取中间两数的平均值。",
              "The central ordered observation, or the average of the middle pair for an even sample.",
              "median([1,3,7,9]) = 5"),
        .init("interquartile-range", "四分位距", "Interquartile range",
              "第三四分位数与第一四分位数之差，用来描述中间一半数据的跨度。",
              "The third quartile minus the first. It describes the spread of the central half of the data.",
              "IQR = Q₃ − Q₁"),
        .init("residual", "残差", "Residual",
              "回归中的观测值减去预测值。正残差表示观测值较高。",
              "An observation minus its fitted value. A positive residual places the observation above the prediction.",
              "y = 5,  ŷ = 3  ⇒  y − ŷ = 2"),
        .init("probability-density", "概率密度", "Probability density",
              "连续分布在区间内的概率等于密度函数在该区间上的积分。",
              "The probability of an interval under a continuous density equals the integral over that interval.",
              "P(a ≤ X ≤ b) = ∫ₐᵇ f(x) dx"),
        .init("p-value", "p 值", "p-value",
              "在原假设及模型条件成立时，得到当前或更极端检验统计量的概率。",
              "Under the null hypothesis and model assumptions, the probability of a test statistic at least as extreme as the observed one.",
              "p = P(T ≥ t)  (H₁: μ > μ₀)"),
    ]

    public static func search(_ query: String) -> [LearningConcept] {
        func folded(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                         locale: Locale(identifier: "en_US_POSIX"))
        }
        let key = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty else { return concepts }
        return concepts.filter { concept in
            [concept.id, concept.chinese, concept.english, concept.explanationChinese, concept.explanationEnglish]
                .contains { folded($0).contains(key) }
        }
    }
}

extension LearningReference {
    private static let ruleNames: [String: (String, String)] = [
        "constant": ("常数求导", "Constant rule"),
        "variable": ("自变量求导", "Derivative of the independent variable"),
        "constant-parameter": ("常数参数", "Constant parameter"),
        "constant-factor": ("常数因子", "Constant multiple rule"),
        "sum-difference": ("和差法则", "Sum and difference rules"),
        "product": ("乘积法则", "Product rule"),
        "quotient": ("商法则", "Quotient rule"),
        "variable-power": ("对数求导", "Logarithmic differentiation"),
        "power-chain": ("幂函数与链式法则", "Power and chain rules"),
        "list": ("逐项求导", "Entrywise differentiation"),
        "piecewise-interior": ("分段内部求导", "Differentiate inside each branch"),
        "equal-subtraction": ("等式两边同减", "Subtract from both sides"),
        "collect-polynomial-terms": ("合并同次幂", "Collect like powers"),
        "identity": ("恒等式", "Identity"),
        "contradiction": ("矛盾等式", "Contradiction"),
        "isolate-linear-term": ("分离一次项", "Isolate the linear term"),
        "divide-nonzero-coefficient": ("除以非零系数", "Divide by the nonzero coefficient"),
        "complete-square": ("配方法", "Complete the square"),
        "negative-discriminant": ("负判别式", "Negative discriminant"),
        "double-root": ("二重根", "Double root"),
        "both-square-root-signs": ("保留正负平方根", "Keep both square root signs"),
        "original-domain-and-interval-check": ("原式与区间检验", "Check the original domain and interval"),
        "distributive-law": ("分配律", "Distributive law"),
        "finite-integer-power": ("非负整数幂展开", "Expand a nonnegative integer power"),
        "exact-algebraic-identity": ("精确代数恒等式", "Exact algebraic identity"),
        "factor-theorem-and-synthetic-division": ("因式定理与综合除法", "Factor theorem and synthetic division"),
        "empty-original-domain": ("原定义域为空", "Empty original domain"),
        "collect-rational-terms": ("整理有理式", "Collect rational terms"),
        "clear-nonzero-denominator": ("清除非零分母", "Clear a nonzero denominator"),
        "divide-domain-excluded-factor": ("除去定义域排除的因式", "Divide out a factor excluded by the domain"),
        "zero-product-branches": ("零积法则与解分支", "Zero-product rule and solution branches"),
        "discard-nonzero-remainder": ("排除非零常数余式", "Discard a nonzero constant remainder"),
        "native-sturm-no-real-roots": ("斯图姆定理判定无实根", "Sturm count of zero real roots"),
        "unresolved-polynomial-remainder": ("未解决的多项式余式", "Unresolved polynomial remainder"),
        "square-free-distinct-roots": ("去重因子并保留不同实根", "Preserve distinct roots by square-free reduction"),
        "retained-domain": ("保留原式定义域", "Original domain retained"),
        "prime-chain": ("导函数的链式法则", "Chain rule for derivative functions"),
        "piecewise-constant": ("分段常量求导", "Differentiating piecewise constants"),
        "native-exact-polynomial-factorization": ("经验证的精确因式分解恒等式", "Verified exact factorization identity"),
        "zero-product-factor-branches": ("零积法则与因式分支", "Zero-product rule and factor branches")
    ]

    public static func ruleTitle(_ id: String, bilingual: Bool) -> String {
        func title(_ zh: String, _ en: String) -> String {
            bilingual ? zh + " / " + en : zh
        }
        if let names = ruleNames[id] { return title(names.0, names.1) }
        if id.hasPrefix("chain-") { return title("链式法则", "Chain rule") + " · " + id.dropFirst(6) }
        if id.hasPrefix("builtin-") {
            return title("标准函数求导", "Differentiate a standard function") + " · " + id.dropFirst(8)
        }
        return id
    }
}

extension AutomationService {
    func learningTerms(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let query = try arguments.string("query", default: "")
        guard query.utf8.count <= 2048 else { throw AutomationError.invalidArgument("Term search is limited to 2048 UTF-8 bytes") }
        let entries = LearningReference.search(query)
        var result: [String: JSONValue] = ["concepts": try .from(entries), "count": .number(Double(entries.count))]
        if arguments["rule"] != nil {
            let rule = try arguments.string("rule")
            guard !rule.isEmpty, rule.utf8.count <= 2048 else { throw AutomationError.invalidArgument("Supply one derivation rule identifier") }
            let title = LearningReference.ruleTitle(rule, bilingual: true)
            result["rule"] = .object(["id": .string(rule), "known": .bool(title != rule),
                                       "title": .string(title), "chinese": .string(LearningReference.ruleTitle(rule, bilingual: false))])
        }
        return .object(result)
    }
}
