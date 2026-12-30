import Foundation

struct SeriesProof {
    let convergence: SeriesConvergence
    let evidence: SeriesEvidence
    let exactSum: MathExpression?
}

struct SeriesBoundPlan { let expression: MathExpression; let rule: SeriesProofRule }

/// C * product(a^q) * r^n * product((n+s)^p) * (n+t)!^k.
/// Every original base and divisor is checked before factors can cancel.
/// Fractional powers use positive bases, so these are real identities.
struct SeriesStructure {
    var coefficient: Rational = 1
    var constantPowers: [Rational: Rational] = [:]
    var ratio: Rational = 1
    var powers: [Rational: Rational] = [:]
    var factorials: [Int: Int] = [:]
    var factorialOffset: Int = 0
    var factorialExponent: Int = 0

    var powerDegree: Rational { powers.values.reduce(0, +) }
    var absoluteRatio: Rational { seriesMagnitude(ratio) }
    var isGeometric: Bool { powers.isEmpty && factorialExponent == 0 }

    func coefficientExpression(magnitude: Bool = false) -> MathExpression {
        var value: MathExpression = .number(magnitude ? seriesMagnitude(coefficient) : coefficient)
        for base in constantPowers.keys.sorted() {
            value = .binary("*", value, .binary("^", .number(base), .number(constantPowers[base]!)))
        }
        return value
    }
    func term(_ n: MathExpression, magnitude: Bool = false) -> MathExpression {
        var value = coefficientExpression(magnitude: magnitude)
        let r = magnitude ? absoluteRatio : ratio
        if r != 1 { value = .binary("*", value, .binary("^", .number(r), n)) }
        for offset in powers.keys.sorted() {
            value = .binary("*", value, .binary("^", .binary("+", n, .number(offset)), .number(powers[offset]!)))
        }
        if factorialExponent != 0 {
            let argument = MathExpression.binary("+", n, .number(Rational(Int64(factorialOffset))))
            let factorial = MathExpression.call("builtin", [.symbol("factorial"), argument])
            value = .binary("*", value, .binary("^", factorial, .number(Rational(Int64(factorialExponent)))))
        }
        return value
    }

    func proof(from: Int) throws -> SeriesProof {
        let conclusion: SeriesConvergence, rule: SeriesProofRule, message: String, references: [String]
        if coefficient.isZero {
            conclusion = .absolute; rule = .zero
            message = "Every term is zero and every original factor is defined on the whole index range."
            references = [SeriesReferences.geometric]
        } else if factorialExponent < 0 {
            conclusion = .absolute; rule = .ratioTest
            message = "The exact factorial-power imbalance makes the limiting absolute ratio zero. Polynomial powers and the fixed geometric factor do not change absolute convergence."
            references = [SeriesReferences.ratio, SeriesReferences.exponential]
        } else if factorialExponent > 0 {
            conclusion = .divergent; rule = .ratioTest
            message = "The factorial-power imbalance makes the absolute ratio tend to infinity; the terms do not tend to zero."
            references = [SeriesReferences.ratio]
        } else if absoluteRatio < 1 {
            conclusion = .absolute; rule = isGeometric ? .geometric : .ratioTest
            message = "The limiting absolute ratio is \(absoluteRatio), strictly below one."
            references = [SeriesReferences.geometric, SeriesReferences.ratio]
        } else if absoluteRatio > 1 {
            conclusion = .divergent; rule = .ratioTest
            message = "The limiting absolute ratio is \(absoluteRatio), strictly above one."
            references = [SeriesReferences.ratio]
        } else {
            let p = -powerDegree
            if p > 1 {
                conclusion = .absolute; rule = powers.count <= 1 ? .pSeries : .comparison
                message = "The magnitude has a positive finite limit ratio to n^(-\(p)); the p-series exponent is greater than one."
                references = [SeriesReferences.integral]
            } else if ratio == -1, p > 0 {
                conclusion = .conditional; rule = .alternatingSeries
                message = "The signs alternate and the positive magnitude eventually decreases to zero. The corresponding absolute p-series comparison has exponent \(p) ≤ 1 and diverges."
                references = [SeriesReferences.alternating, SeriesReferences.integral]
            } else {
                conclusion = .divergent; rule = p <= 0 ? .termTest : .pSeries
                message = p <= 0 ? "The structurally identified terms do not tend to zero."
                    : "The terms have one sign and a positive finite limit ratio to a divergent p-series with exponent \(p)."
                references = [SeriesReferences.integral]
            }
        }
        let assumptions = ["Original denominators are nonzero and noninteger real-power bases are positive for every integer index ≥ \(from)",
                           "Only explicit arithmetic identities and unshadowed standard functions were used; no finite sample established a limiting property"]
        let exactSum = conclusion == .absolute || conclusion == .conditional ? try closedSum(from: from) : nil
        var sources = references
        if exactSum != nil, factorialExponent == -1 { sources.append(SeriesReferences.exponential) }
        if exactSum != nil, absoluteRatio == 1, powers.values.contains(-2) || powers.values.contains(-4) { sources.append(SeriesReferences.zeta) }
        return .init(convergence: conclusion, evidence: .init(kind: .proof, rule: rule, message: message,
            assumptions: assumptions, sources: Array(Set(sources)).sorted()), exactSum: exactSum)
    }

    /// Bounds use only the recognized mathematical structure. Rational ratio
    /// majorants are uniform over every future index, not fitted from samples.
    func bound(after n: Int) throws -> SeriesBoundPlan? {
        try Task.checkCancellation()
        if coefficient.isZero { return .init(expression: .number(0), rule: .zero) }
        let next = Rational(Int64(n + 1))
        if isGeometric, absoluteRatio < 1 {
            return .init(expression: .binary("/", term(.number(next), magnitude: true), .number(1 - absoluteRatio)), rule: .geometric)
        }
        if factorialExponent == 0, ratio == 1, let offset = telescopingOffset {
            return .init(expression: .binary("/", coefficientExpression(magnitude: true), .number(next + offset)), rule: .telescoping)
        }
        if factorialExponent <= 0, absoluteRatio < 1 || factorialExponent < 0 {
            var q = absoluteRatio
            for (offset, exponent) in powers where exponent > 0 {
                guard let ceiling = seriesCeiling(exponent, limit: 1024) else { return nil }
                let factor = try (next + offset + 1).divided(by: next + offset)
                q = q * (try factor.power(ceiling))
            }
            if factorialExponent < 0 {
                let divisor = Rational(Int64(n + 2 + factorialOffset))
                guard divisor >= 1 else { return nil }
                q = try q.divided(by: divisor.power(-factorialExponent))
            }
            if q < 1 {
                return .init(expression: .binary("/", term(.number(next), magnitude: true), .number(1 - q)), rule: .ratioTest)
            }
        }
        guard factorialExponent == 0, absoluteRatio == 1 else { return nil }
        let p = -powerDegree
        if ratio == -1, p > 0, try decreasingAfter(next) {
            return .init(expression: term(.number(next), magnitude: true), rule: .alternatingSeries)
        }
        guard p > 1 else { return nil }
        if powers.count == 1, let pair = powers.first {
            let start = Rational(Int64(n)) + pair.key
            guard start > 0 else { return nil }
            let integral = MathExpression.binary("/", .binary("^", .number(start), .number(1 - p)), .number(p - 1))
            return .init(expression: .binary("*", coefficientExpression(magnitude: true), integral), rule: .pSeries)
        }
        let largestShift = powers.keys.map(seriesMagnitude).max() ?? 0
        guard Rational(Int64(n)) >= 2 * largestShift, n > 0 else { return nil }
        let magnitudeDegree = powers.values.map(seriesMagnitude).reduce(0, +)
        guard let ceiling = seriesCeiling(magnitudeDegree, limit: 1024) else { return nil }
        let scale = try Rational(2).power(ceiling)
        let integral = MathExpression.binary("/", .binary("^", .number(Rational(Int64(n))), .number(1 - p)), .number(p - 1))
        let value = MathExpression.binary("*", .binary("*", coefficientExpression(magnitude: true), .number(scale)), integral)
        return .init(expression: value, rule: .comparison)
    }

    private func decreasingAfter(_ start: Rational) throws -> Bool {
        if powers.values.allSatisfy({ $0 <= 0 }) { return true }
        let degree = powerDegree
        guard degree < 0 else { return false }
        // d(log b)/dx = E/x - sum(e*s/[x*(x+s)]). For x>S,
        // the correction magnitude is at most K/[x*(x-S)].
        let s = powers.keys.map(seriesMagnitude).max() ?? 0
        let k = powers.reduce(Rational(0)) { $0 + seriesMagnitude($1.key * $1.value) }
        return start > s && (start - s) * (-degree) >= k
    }

    private var telescopingOffset: Rational? {
        guard factorialExponent == 0, powers.count == 2,
              powers.values.allSatisfy({ $0 == -1 }) else { return nil }
        let offsets = powers.keys.sorted()
        return offsets[1] - offsets[0] == 1 ? offsets[0] : nil
    }

    private func closedSum(from: Int) throws -> MathExpression? {
        if coefficient.isZero { return .number(0) }
        if isGeometric, absoluteRatio < 1 {
            return .binary("/", term(.number(Rational(Int64(from)))), .number(1 - ratio))
        }
        if factorialExponent == 0, absoluteRatio < 1, powers.count == 1,
           let degree = powers[0], degree == 1 || degree == 2 || degree == 3, from >= 1 {
            // Differentiate the geometric identity successively. These exact
            // rational identities include the entire n>=1 polynomial family.
            let r = MathExpression.number(ratio), denominator = MathExpression.number(1 - ratio)
            let numerator: MathExpression, denominatorPower: Rational
            if degree == 1 { numerator = r; denominatorPower = 2 }
            else if degree == 2 { numerator = .binary("*", r, .binary("+", .number(1), r)); denominatorPower = 3 }
            else {
                let polynomial = MathExpression.binary("+", .binary("+", .number(1), .binary("*", .number(4), r)), .binary("^", r, .number(2)))
                numerator = .binary("*", r, polynomial); denominatorPower = 4
            }
            let moment = MathExpression.binary("/", numerator, .binary("^", denominator, .number(denominatorPower)))
            return subtractPrefix(from: 1, until: from, total: .binary("*", coefficientExpression(), moment))
        }
        if factorialExponent == 0, ratio == 1, let offset = telescopingOffset {
            return .binary("/", coefficientExpression(), .number(Rational(Int64(from)) + offset))
        }
        if factorialExponent == -1, powers.isEmpty, from + factorialOffset >= 0 {
            var coefficient = coefficientExpression()
            if factorialOffset != 0 { coefficient = .binary("*", coefficient, .binary("^", .number(ratio), .number(Rational(Int64(-factorialOffset))))) }
            let total = MathExpression.binary("*", coefficient, .call("builtin", [.symbol("exp"), .number(ratio)]))
            let start = from + factorialOffset
            if start == 0 { return total }
            let variable = "_axiom_series_index", argument = MathExpression.symbol(variable)
            let numerator = MathExpression.binary("*", coefficient, .binary("^", .number(ratio), argument))
            let value = MathExpression.binary("/", numerator, .call("builtin", [.symbol("factorial"), argument]))
            return .binary("-", total, .call("sum", [value, argument, .number(0), .number(Rational(Int64(start - 1)))]))
        }
        guard factorialExponent == 0, powers.count == 1, absoluteRatio == 1,
              let pair = powers.first, pair.key.isInteger, let shift = pair.key.numerator.int64Value,
              (-10_000...10_000).contains(shift), from + Int(shift) >= 1 else { return nil }
        let p = -pair.value, start = from + Int(shift)
        let baseSum: MathExpression
        let pi = MathExpression.call("builtin", [.symbol("pi")])
        if p == 1, ratio == -1 {
            baseSum = .unary("-", .call("builtin", [.symbol("ln"), .number(2)]))
        } else if p == 2 || p == 4 {
            let denominator: Rational = p == 2 ? 6 : 90
            let zeta = MathExpression.binary("/", .binary("^", pi, .number(p)), .number(denominator))
            if ratio == 1 { baseSum = zeta }
            else {
                let factor = try Rational(2).power(1 - Int(p.numerator.int64Value!)) - 1
                baseSum = .binary("*", .number(factor), zeta)
            }
        } else { return nil }
        var shifted = self
        shifted.powers = [0: -p]
        if ratio == -1, shift % 2 != 0 { shifted.coefficient = -shifted.coefficient }
        let total = MathExpression.binary("*", shifted.coefficientExpression(), baseSum)
        return shifted.subtractPrefix(from: 1, until: start, total: total)
    }

    private func subtractPrefix(from first: Int, until end: Int, total: MathExpression) -> MathExpression {
        guard end > first else { return total }
        let variable = "_axiom_series_index"
        let prefix = MathExpression.call("sum", [term(.symbol(variable)), .symbol(variable), .number(Rational(Int64(first))), .number(Rational(Int64(end - 1)))])
        return .binary("-", total, prefix)
    }
}

struct SeriesRecognizer {
    let engine: MathEngine
    let index: String
    let from: Int
    let digitBudget: Int
    var remaining = 20_000
    var assumptions = Set<String>()

    mutating func recognize(_ expression: MathExpression) throws -> SeriesStructure? {
        guard var result = try form(expression) else { return nil }
        result.powers = result.powers.filter { !$0.value.isZero }
        result.constantPowers = result.constantPowers.filter { !$0.value.isZero }
        result.factorials = result.factorials.filter { $0.value != 0 }
        if let lowest = result.factorials.keys.min() {
            var count = 0
            for offset in result.factorials.keys.sorted() {
                let exponent = result.factorials[offset]!
                result.factorialExponent += exponent
                if offset > lowest {
                    count += offset - lowest
                    guard count <= 256 else { return nil }
                    for k in (lowest + 1)...offset { result.powers[Rational(Int64(k)), default: 0] = result.powers[Rational(Int64(k)), default: 0] + Rational(Int64(exponent)) }
                }
            }
            result.factorialOffset = lowest
            result.powers = result.powers.filter { !$0.value.isZero }
        }
        guard abs(result.factorialExponent) <= 1024 else { return nil }
        return result
    }

    private mutating func tick() throws {
        remaining -= 1
        if remaining & 255 == 0 { try Task.checkCancellation() }
        guard remaining > 0 else { throw MathError.resourceLimit("Series structure exceeds its 20000-node analysis budget") }
    }
    private func checkedConstant(_ value: Rational) throws -> Rational {
        guard max(value.numerator.decimalDigitCount, value.denominator.decimalDigitCount) <= digitBudget else { throw MathError.resourceLimit("Series proof coefficient exceeds the exact digit budget") }
        return value
    }
    private mutating func constant(_ expression: MathExpression) throws -> Rational? {
        try tick()
        switch expression {
        case .number(let value): return try checkedConstant(value)
        case .real(let value): return try checkedConstant(seriesBinaryRational(value))
        case .symbol(let spelling):
            let name = MathEngine.canonicalIdentifier(spelling)
            guard name != index, let value = MathEngine.canonicalBindings(engine.constants)[name] else { return nil }
            if case .exact(let rational) = value { return try checkedConstant(rational) }
            if let real = value.realValue, real.isFinite {
                assumptions.insert("Binding \(name) is analyzed at its supplied finite binary64 value; the proof does not remove uncertainty in that input.")
                return try checkedConstant(seriesBinaryRational(real))
            }
            return nil
        case .unary(let operation, let child):
            guard let value = try constant(child) else { return nil }
            if operation == "+" { return value }; if operation == "-" { return -value }
            if operation == "%" { return try checkedConstant(value.divided(by: 100)) }
            return nil
        case .binary(let operation, let a, let b):
            guard let left = try constant(a), let right = try constant(b) else { return nil }
            switch operation {
            case "+": return try checkedConstant(left + right)
            case "-": return try checkedConstant(left - right)
            case "*": return try checkedConstant(left * right)
            case "/": return try checkedConstant(left.divided(by: right))
            case "^":
                guard right.isInteger, let n = right.numerator.int64Value, (-1024...1024).contains(n), !(left.isZero && n <= 0) else { return nil }
                return try checkedConstant(left.power(Int(n)))
            default: return nil
            }
        default: return nil
        }
    }

    private mutating func affine(_ expression: MathExpression) throws -> (Rational, Rational)? {
        try tick()
        if case .symbol(let name) = expression, MathEngine.canonicalIdentifier(name) == index { return (1, 0) }
        if let value = try constant(expression) { return (0, value) }
        if case .unary(let operation, let child) = expression, ["+", "-"].contains(operation), let value = try affine(child) {
            return operation == "+" ? value : (-value.0, -value.1)
        }
        guard case .binary(let operation, let left, let right) = expression,
              let a = try affine(left), let b = try affine(right) else { return nil }
        switch operation {
        case "+": return (a.0 + b.0, a.1 + b.1)
        case "-": return (a.0 - b.0, a.1 - b.1)
        case "*" where a.0.isZero: return (a.1 * b.0, a.1 * b.1)
        case "*" where b.0.isZero: return (b.1 * a.0, b.1 * a.1)
        case "/" where b.0.isZero && !b.1.isZero: return try (a.0.divided(by: b.1), a.1.divided(by: b.1))
        default: return nil
        }
    }

    private mutating func linearPower(_ expression: MathExpression, exponent: Rational) throws -> SeriesStructure? {
        guard let base = try affine(expression), !base.0.isZero else { return nil }
        let offset = try base.1.divided(by: base.0)
        guard Rational(Int64(from)) + offset > 0 else { return nil }
        var result = SeriesStructure(); result.powers[offset] = exponent
        if exponent.isInteger, let n = exponent.numerator.int64Value, (-1024...1024).contains(n) {
            result.coefficient = try checkedConstant(base.0.power(Int(n)))
        } else {
            guard base.0 > 0 else { return nil }
            if base.0 != 1 { result.constantPowers[base.0] = exponent }
        }
        return result
    }

    private mutating func form(_ expression: MathExpression) throws -> SeriesStructure? {
        try tick()
        if let value = try constant(expression) { var result = SeriesStructure(); result.coefficient = value; return result }
        if let linear = try linearPower(expression, exponent: 1) { return linear }
        switch expression {
        case .unary(let operation, let child) where ["+", "-", "%"].contains(operation):
            guard var result = try form(child) else { return nil }
            if operation == "-" { result.coefficient = -result.coefficient }
            if operation == "%" { result.coefficient = try result.coefficient.divided(by: 100) }
            return result
        case .unary("!", let argument): return try factorial(argument)
        case .binary(let operation, let a, let b) where operation == "*" || operation == "/":
            guard let left = try form(a), let right = try form(b) else { return nil }
            return try combined(left, right, dividing: operation == "/")
        case .binary("^", let base, let power):
            if let exponent = try constant(power) {
                if let linear = try linearPower(base, exponent: exponent) { return linear }
                if exponent.isInteger, let n = exponent.numerator.int64Value, (-1024...1024).contains(n), let value = try form(base) {
                    return try raised(value, to: Int(n))
                }
                if let value = try constant(base), value > 0 {
                    var result = SeriesStructure(); result.constantPowers[value] = exponent; return result
                }
            }
            if let value = try constant(base), let exponent = try affine(power),
               exponent.0.isInteger, exponent.1.isInteger,
               let slope = exponent.0.numerator.int64Value, let shift = exponent.1.numerator.int64Value,
               (-1024...1024).contains(slope), (-1024...1024).contains(shift) {
                if value.isZero {
                    guard slope >= 0, exponent.0 * Rational(Int64(from)) + exponent.1 > 0 else { return nil }
                    var zero = SeriesStructure(); zero.coefficient = 0; return zero
                }
                var result = SeriesStructure()
                result.ratio = try checkedConstant(value.power(Int(slope)))
                result.coefficient = try checkedConstant(value.power(Int(shift)))
                return result
            }
            return nil
        case .call(let original, let originalArguments):
            var name = MathEngine.canonicalIdentifier(original), arguments = originalArguments, qualified = false
            if name == "builtin", let first = arguments.first, case .symbol(let function) = first {
                name = function; arguments.removeFirst(); qualified = true
            }
            guard qualified || (engine.userFunctions[name] == nil && engine.nativeFunctions[name] == nil) else { return nil }
            let normalized = name.lowercased()
            if normalized == "factorial", arguments.count == 1 { return try factorial(arguments[0]) }
            if ["sqrt", "cbrt"].contains(normalized), arguments.count == 1 {
                return try linearPower(arguments[0], exponent: Rational(1).divided(by: normalized == "sqrt" ? 2 : 3))
            }
            if ["root", "nthroot"].contains(normalized), arguments.count == 2, let root = try constant(arguments[1]), !root.isZero {
                return try linearPower(arguments[0], exponent: Rational(1).divided(by: root))
            }
            return nil
        default: return nil
        }
    }

    private mutating func factorial(_ expression: MathExpression) throws -> SeriesStructure? {
        guard let argument = try affine(expression), argument.0 == 1, argument.1.isInteger,
              let offset = argument.1.numerator.int64Value, (-10_000...10_000).contains(offset), from + Int(offset) >= 0 else { return nil }
        var result = SeriesStructure(); result.factorials[Int(offset)] = 1; return result
    }

    private func combined(_ a: SeriesStructure, _ b: SeriesStructure, dividing: Bool) throws -> SeriesStructure? {
        guard !dividing || !b.coefficient.isZero else { return nil }
        var result = a
        result.coefficient = try checkedConstant(dividing ? a.coefficient.divided(by: b.coefficient) : a.coefficient * b.coefficient)
        result.ratio = try checkedConstant(dividing ? a.ratio.divided(by: b.ratio) : a.ratio * b.ratio)
        for (base, exponent) in b.constantPowers { result.constantPowers[base, default: 0] = result.constantPowers[base, default: 0] + (dividing ? -exponent : exponent) }
        for (offset, exponent) in b.powers { result.powers[offset, default: 0] = result.powers[offset, default: 0] + (dividing ? -exponent : exponent) }
        for (offset, exponent) in b.factorials { result.factorials[offset, default: 0] += dividing ? -exponent : exponent }
        return result
    }

    private func raised(_ value: SeriesStructure, to exponent: Int) throws -> SeriesStructure? {
        guard !value.coefficient.isZero || exponent > 0 else { return nil }
        var result = value
        result.coefficient = try checkedConstant(value.coefficient.power(exponent))
        result.ratio = try checkedConstant(value.ratio.power(exponent))
        result.constantPowers = value.constantPowers.mapValues { $0 * Rational(Int64(exponent)) }
        result.powers = value.powers.mapValues { $0 * Rational(Int64(exponent)) }
        for key in value.factorials.keys {
            let product = value.factorials[key]!.multipliedReportingOverflow(by: exponent)
            guard !product.overflow, abs(product.partialValue) <= 1024 else { return nil }
            result.factorials[key] = product.partialValue
        }
        return result
    }
}

func seriesCeiling(_ value: Rational, limit: Int) -> Int? {
    guard value >= 0, value <= Rational(Int64(limit)),
          let division = try? value.numerator.quotientAndRemainder(dividingBy: value.denominator),
          let whole = division.quotient.int64Value else { return nil }
    return Int(whole) + (division.remainder.isZero ? 0 : 1)
}
