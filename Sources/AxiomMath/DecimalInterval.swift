import Foundation
import CNativeMath

struct DecimalPrecisionAmbiguity: Error {
    let message: String
}

/// Bounds are integers divided by the evaluator's fixed decimal scale.
/// Exact rational and rational-multiple-of-pi provenance prevent an enclosure
/// that straddles a known exact boundary from erasing that mathematical fact.
enum DecimalIdentity: Equatable {
    case elementary(String, Rational)
    case elementaryPi(String, Rational)
    case root(Int, Rational)
}

struct DecimalInterval {
    let lower: BigInteger
    let upper: BigInteger
    let exact: Rational?
    let piMultiple: Rational?
    let identity: DecimalIdentity?
    init(lower: BigInteger, upper: BigInteger, exact: Rational?, piMultiple: Rational?, identity: DecimalIdentity? = nil) {
        self.lower = lower; self.upper = upper; self.exact = exact; self.piMultiple = piMultiple; self.identity = identity
    }
}

final class DecimalArithmetic {
    let digits: Int
    let requestedDigits: Int
    let scale: BigInteger
    private(set) var requiredWorkingDigits: Int
    private var operations = 0
    init(digits: Int, requestedDigits: Int) throws {
        self.digits = digits; self.requestedDigits = requestedDigits
        scale = try BigInteger(10).power(digits)
        requiredWorkingDigits = requestedDigits + 24
    }

    private func checkpoint() throws {
        operations += 1
        if operations == 1 || operations & 63 == 0 { try Task.checkCancellation() }
    }
    func floorQuotient(_ numerator: BigInteger, _ denominator: BigInteger) throws -> BigInteger {
        let division = try numerator.quotientAndRemainder(dividingBy: denominator)
        return !division.remainder.isZero && numerator.isNegative != denominator.isNegative ? division.quotient - .one : division.quotient
    }
    func ceilQuotient(_ numerator: BigInteger, _ denominator: BigInteger) throws -> BigInteger {
        let division = try numerator.quotientAndRemainder(dividingBy: denominator)
        return !division.remainder.isZero && numerator.isNegative == denominator.isNegative ? division.quotient + .one : division.quotient
    }
    func observe(_ value: DecimalInterval) throws -> DecimalInterval {
        try checkpoint()
        let magnitude = max(value.lower.magnitude, value.upper.magnitude)
        if !magnitude.isZero {
            let integerDigits = max(0, magnitude.decimalDigitCount - digits)
            guard integerDigits <= 10_000 else { throw MathError.resourceLimit("High-precision result exceeds 10000 integer digits") }
            requiredWorkingDigits = max(requiredWorkingDigits, requestedDigits + 24 + integerDigits)
        }
        return value
    }
    func make(_ lower: BigInteger, _ upper: BigInteger, exact: Rational? = nil, piMultiple: Rational? = nil, identity: DecimalIdentity? = nil) throws -> DecimalInterval {
        guard lower <= upper else { throw MathError.nonConvergence("Invalid outward-rounded decimal enclosure") }
        let known = try exact ?? (lower == upper ? Rational(lower, scale) : nil)
        return try observe(DecimalInterval(lower: lower, upper: upper, exact: known, piMultiple: piMultiple, identity: identity))
    }
    func from(_ value: Rational) throws -> DecimalInterval {
        if !value.isZero && value.numerator.magnitude < value.denominator {
            let fractionalMagnitude = max(0, value.denominator.decimalDigitCount - value.numerator.decimalDigitCount + 1)
            requiredWorkingDigits = max(requiredWorkingDigits, requestedDigits + 24 + fractionalMagnitude)
        }
        let numerator = value.numerator * scale
        return try make(floorQuotient(numerator, value.denominator), ceilQuotient(numerator, value.denominator), exact: value)
    }
    func integer(_ value: Int64) throws -> DecimalInterval { try from(Rational(value)) }
    func exactIntegerValue(_ value: BigInteger) throws -> DecimalInterval { try from(Rational(value)) }
    var one: DecimalInterval { DecimalInterval(lower: scale, upper: scale, exact: 1, piMultiple: nil) }
    var zero: DecimalInterval { DecimalInterval(lower: .zero, upper: .zero, exact: 0, piMultiple: 0) }

    private func inexpensive(_ a: Rational, _ b: Rational) -> Bool {
        a.numerator.decimalDigitCount + a.denominator.decimalDigitCount
        + b.numerator.decimalDigitCount + b.denominator.decimalDigitCount <= 30_000
    }
    func negate(_ value: DecimalInterval) throws -> DecimalInterval {
        try make(-value.upper, -value.lower, exact: value.exact.map { -$0 }, piMultiple: value.piMultiple.map { -$0 })
    }
    func add(_ a: DecimalInterval, _ b: DecimalInterval) throws -> DecimalInterval {
        if a.exact?.isZero == true { return b }
        if b.exact?.isZero == true { return a }
        if let a = a.exact, let b = b.exact, inexpensive(a, b) { return try from(a + b) }
        let multiple = a.piMultiple.flatMap { x in b.piMultiple.map { x + $0 } }
        if multiple?.isZero == true { return zero }
        return try make(a.lower + b.lower, a.upper + b.upper, piMultiple: multiple)
    }
    func subtract(_ a: DecimalInterval, _ b: DecimalInterval) throws -> DecimalInterval {
        if let identity = a.identity, identity == b.identity { return zero }
        return try add(a, negate(b))
    }
    func absolute(_ value: DecimalInterval) throws -> DecimalInterval {
        if let exact = value.exact { return try from(exact.numerator.isNegative ? -exact : exact) }
        if value.lower >= .zero { return value }
        if value.upper <= .zero { return try negate(value) }
        return try make(.zero, max(-value.lower, value.upper))
    }
    func multiply(_ a: DecimalInterval, _ b: DecimalInterval) throws -> DecimalInterval {
        if a.exact?.isZero == true || b.exact?.isZero == true { return zero }
        if let identity = a.identity, identity == b.identity, case .elementary("sqrt", let radicand) = identity {
            return try from(radicand)
        }
        if let a = a.exact, let b = b.exact, inexpensive(a, b) { return try from(a * b) }
        let products = [a.lower * b.lower, a.lower * b.upper, a.upper * b.lower, a.upper * b.upper]
        var multiple: Rational?
        if let p = a.piMultiple, let exact = b.exact { multiple = p * exact }
        else if let p = b.piMultiple, let exact = a.exact { multiple = p * exact }
        return try make(floorQuotient(products.min()!, scale), ceilQuotient(products.max()!, scale), piMultiple: multiple)
    }
    func multiplyInteger(_ a: DecimalInterval, _ n: Int64) throws -> DecimalInterval { try multiply(a, integer(n)) }
    func divide(_ a: DecimalInterval, _ b: DecimalInterval) throws -> DecimalInterval {
        if b.exact?.isZero == true { throw MathError.divisionByZero }
        if let numerator = a.piMultiple, let denominator = b.piMultiple, !denominator.isZero {
            return try from(numerator.divided(by: denominator))
        }
        if let a = a.exact, let b = b.exact, inexpensive(a, b) { return try from(a.divided(by: b)) }
        if b.lower <= .zero && b.upper >= .zero {
            throw DecimalPrecisionAmbiguity(message: "The divisor enclosure contains zero; its exact sign is unresolved")
        }
        if let identity = a.identity, identity == b.identity { return one }
        if a.exact?.isZero == true { return zero }
        var lower: [BigInteger] = [], upper: [BigInteger] = []
        for numerator in [a.lower, a.upper] { for denominator in [b.lower, b.upper] {
            lower.append(try floorQuotient(numerator * scale, denominator))
            upper.append(try ceilQuotient(numerator * scale, denominator))
        } }
        let multiple = try a.piMultiple.flatMap { p in try b.exact.map { try p.divided(by: $0) } }
        return try make(lower.min()!, upper.max()!, piMultiple: multiple)
    }
    func divideInteger(_ a: DecimalInterval, _ n: Int64) throws -> DecimalInterval { try divide(a, integer(n)) }
    func power(_ base: DecimalInterval, _ exponent: Int) throws -> DecimalInterval {
        guard (-100_000...100_000).contains(exponent) else { throw MathError.resourceLimit("High-precision integer exponent is too large") }
        if base.exact?.isZero == true && exponent <= 0 { throw MathError.domain("Zero to a nonpositive power is undefined") }
        if exponent == 0 {
            if base.exact != nil || base.lower > .zero || base.upper < .zero { return one }
            throw DecimalPrecisionAmbiguity(message: "The base may be zero, so the zero power's domain is unresolved")
        }
        if exponent % 2 == 0, case .elementary("sqrt", let radicand)? = base.identity {
            return try power(from(radicand), exponent / 2)
        }
        if case .root(let degree, let radicand)? = base.identity, exponent % degree == 0 {
            return try power(from(radicand), exponent / degree)
        }
        if let exact = base.exact {
            let size = exact.numerator.decimalDigitCount + exact.denominator.decimalDigitCount
            if abs(exponent) <= 30_000 / max(1, size) { return try from(exact.power(exponent)) }
        }
        var n = abs(exponent), value = base, result = one
        while n > 0 {
            try checkpoint()
            if n % 2 == 1 { result = try multiply(result, value) }
            n /= 2
            if n > 0 { value = try multiply(value, value) }
        }
        return exponent < 0 ? try divide(one, result) : result
    }
    func compare(_ operation: String, _ a: DecimalInterval, _ b: DecimalInterval) throws -> Bool {
        if let identity = a.identity, identity == b.identity {
            switch operation { case "=", "<=", ">=": return true; case "!=", "<", ">": return false; default: break }
        }
        if let x = a.piMultiple, let y = b.piMultiple {
            switch operation { case "=": return x == y; case "!=": return x != y; case "<": return x < y; case ">": return x > y; case "<=": return x <= y; case ">=": return x >= y; default: break }
        }
        if let x = a.exact, let y = b.exact {
            switch operation { case "=": return x == y; case "!=": return x != y; case "<": return x < y; case ">": return x > y; case "<=": return x <= y; case ">=": return x >= y; default: break }
        }
        let lower = a.lower - b.upper, upper = a.upper - b.lower
        switch operation {
        case "=", "!=":
            if lower == .zero && upper == .zero { return operation == "=" }
            if lower > .zero || upper < .zero { return operation == "!=" }
        case "<": if upper < .zero { return true }; if lower >= .zero { return false }
        case ">": if lower > .zero { return true }; if upper <= .zero { return false }
        case "<=": if upper <= .zero { return true }; if lower > .zero { return false }
        case ">=": if lower >= .zero { return true }; if upper < .zero { return false }
        default: throw MathError.domain("Unsupported decimal comparison")
        }
        throw DecimalPrecisionAmbiguity(message: "Overlapping decimal enclosures cannot determine the comparison")
    }
    func exactInteger(_ value: DecimalInterval) -> Int64? {
        guard let exact = value.exact, exact.isInteger else { return nil }
        return exact.numerator.int64Value
    }
    func requireInteger(_ value: DecimalInterval) throws -> Int64 {
        if let exact = value.exact {
            guard exact.isInteger, let result = exact.numerator.int64Value else { throw MathError.domain("An exactly integral decimal value is required") }
            return result
        }
        if try ceilQuotient(value.lower, scale) > floorQuotient(value.upper, scale) {
            throw MathError.domain("The decimal value is not an integer")
        }
        throw DecimalPrecisionAmbiguity(message: "The enclosure intersects an integer but does not establish exact integrality")
    }
    func rounded(_ value: DecimalInterval, operation: String) throws -> DecimalInterval {
        func integerResult(_ value: Rational) throws -> BigInteger {
            if operation == "round" { return try value.rounded().numerator }
            if operation == "floor" { return try floorQuotient(value.numerator, value.denominator) }
            if operation == "ceil" { return try ceilQuotient(value.numerator, value.denominator) }
            return try value.numerator.quotientAndRemainder(dividingBy: value.denominator).quotient
        }
        if let exact = value.exact { return try exactIntegerValue(integerResult(exact)) }
        let lower = try integerResult(Rational(value.lower, scale)), upper = try integerResult(Rational(value.upper, scale))
        guard lower == upper else { throw DecimalPrecisionAmbiguity(message: "The decimal enclosure crosses a rounding boundary") }
        return try exactIntegerValue(lower)
    }
    func pi() throws -> DecimalInterval {
        let result = try native("pi", zero)
        return try make(result.lower, result.upper, piMultiple: 1)
    }
    func root(_ value: DecimalInterval, degree: Int64) throws -> DecimalInterval {
        guard degree != 0 else { throw MathError.domain("Zeroth root is undefined") }
        guard (-100_000...100_000).contains(degree) else { throw MathError.resourceLimit("High-precision integer root degree must have magnitude at most 100000") }
        if degree < 0 {
            if value.exact?.isZero == true { throw MathError.domain("Zero to a negative root degree is undefined") }
            return try divide(one, root(value, degree: -degree))
        }
        if degree == 1 { return value }
        if degree == 2 { return try elementary("sqrt", value) }
        if let exact = value.exact {
            guard exact >= 0 || degree % 2 == 1 else { throw MathError.domain("An even real root requires a nonnegative argument") }
            let numerator = try exact.numerator.magnitude.nthRoot(Int(degree))
            let denominator = try exact.denominator.nthRoot(Int(degree))
            if numerator.remainder.isZero && denominator.remainder.isZero {
                return try from(Rational(exact.numerator.isNegative ? -numerator.root : numerator.root, denominator.root))
            }
        }
        return try native("root", value, rootDegree: Int(degree))
    }
    func elementary(_ operation: String, _ value: DecimalInterval) throws -> DecimalInterval {
        if let exact = value.exact {
            if operation == "sqrt" {
                guard exact >= 0 else { throw MathError.domain("High-precision real square root requires a nonnegative argument") }
                let n = try exact.numerator.squareRoot(), d = try exact.denominator.squareRoot()
                if n.remainder.isZero && d.remainder.isZero { return try from(Rational(n.root, d.root)) }
            }
            if operation == "log" && exact <= 0 { throw MathError.domain("High-precision real logarithm requires x > 0") }
            if ["asin", "acos"].contains(operation) && (exact < -1 || exact > 1) { throw MathError.domain("Inverse sine/cosine requires x in [-1,1]") }
            if operation == "acosh" && exact < 1 { throw MathError.domain("Inverse hyperbolic cosine requires x >= 1") }
            if operation == "atanh" && (exact <= -1 || exact >= 1) { throw MathError.domain("Inverse hyperbolic tangent requires -1 < x < 1") }
            if ["csch", "coth"].contains(operation) && exact.isZero { throw MathError.divisionByZero }
            if exact.isZero {
                if ["sin", "atan", "asin", "sinh", "tanh", "asinh", "atanh", "sqrt"].contains(operation) { return zero }
                if ["cos", "exp", "cosh", "sech"].contains(operation) { return one }
                if operation == "acos" { return try divideInteger(pi(), 2) }
            }
            if exact == 1 {
                if operation == "log" || operation == "acos" || operation == "acosh" { return zero }
                if operation == "asin" { return try divideInteger(pi(), 2) }
                if operation == "atan" { return try divideInteger(pi(), 4) }
            }
            if exact == -1 {
                if operation == "asin" { return try negate(divideInteger(pi(), 2)) }
                if operation == "acos" { return try pi() }
                if operation == "atan" { return try negate(divideInteger(pi(), 4)) }
            }
        }
        if ["sin", "cos"].contains(operation), let multiple = value.piMultiple {
            let doubled = multiple * 2
            if doubled.isInteger {
                let remainder = try doubled.numerator.quotientAndRemainder(dividingBy: 4).remainder
                if let index = remainder.int64Value {
                    let normalized = (index % 4 + 4) % 4
                    let sine: [Int64] = [0, 1, 0, -1], cosine: [Int64] = [1, 0, -1, 0]
                    return try integer((operation == "sin" ? sine : cosine)[Int(normalized)])
                }
            }
            let sixths = multiple * 6
            if sixths.isInteger, let remainder = try sixths.numerator.quotientAndRemainder(dividingBy: 12).remainder.int64Value {
                let index = (remainder % 12 + 12) % 12
                if operation == "sin" {
                    if [1, 5].contains(index) { return try from(Rational(1, 2)) }
                    if [7, 11].contains(index) { return try from(Rational(-1, 2)) }
                } else {
                    if [2, 10].contains(index) { return try from(Rational(1, 2)) }
                    if [4, 8].contains(index) { return try from(Rational(-1, 2)) }
                }
            }
        }
        return try native(operation, value)
    }
    private func native(_ operation: String, _ value: DecimalInterval, rootDegree: Int? = nil) throws -> DecimalInterval {
        try Task.checkCancellation()
        var lower: UnsafeMutablePointer<CChar>?, upper: UnsafeMutablePointer<CChar>?
        let status = operation.withCString { name in
            value.lower.description.utf8CString.withUnsafeBufferPointer { left in
                value.upper.description.utf8CString.withUnsafeBufferPointer { right in
                    if let rootDegree {
                        return axiom_decimal_root_interval(UInt32(rootDegree), left.baseAddress, left.count - 1,
                            right.baseAddress, right.count - 1, UInt32(digits), &lower, &upper)
                    }
                    return axiom_decimal_interval(name, left.baseAddress, left.count - 1, right.baseAddress, right.count - 1,
                                                  UInt32(digits), &lower, &upper)
                }
            }
        }
        guard status == AXIOM_NATIVE_SUCCESS else {
            if status == AXIOM_NATIVE_INDETERMINATE { throw DecimalPrecisionAmbiguity(message: "The \(operation) input enclosure crosses a domain boundary") }
            if status == AXIOM_NATIVE_DOMAIN { throw MathError.domain("Invalid real domain for high-precision \(operation)") }
            if status == AXIOM_NATIVE_RESOURCE_LIMIT || status == AXIOM_NATIVE_ALLOCATION_FAILURE { throw MathError.resourceLimit("Native high-precision \(operation) exceeds the precision or size budget") }
            if status == AXIOM_NATIVE_UNSUPPORTED { throw MathError.unsupported("Native high-precision \(operation) is unavailable") }
            throw MathError.nonConvergence("Native high-precision interval operation failed")
        }
        guard let lower, let upper else { throw MathError.nonConvergence("Missing native decimal interval bounds") }
        defer { axiom_native_free(lower); axiom_native_free(upper) }
        let identity: DecimalIdentity?
        if let exact = value.exact, let rootDegree { identity = .root(rootDegree, exact) }
        else {
            identity = value.exact.map { DecimalIdentity.elementary(operation, $0) }
                ?? value.piMultiple.map { DecimalIdentity.elementaryPi(operation, $0) }
        }
        let result = try make(BigInteger(String(cString: lower)), BigInteger(String(cString: upper)),
                              identity: identity)
        try Task.checkCancellation()
        return result
    }
}
