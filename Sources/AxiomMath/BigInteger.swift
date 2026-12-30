import Foundation

/// Signed arbitrary-size integer for exact calculator arithmetic.
/// Decimal serialization is intentionally independent of internal limb layout.
public struct BigInteger: Sendable, Hashable, Comparable, Codable, CustomStringConvertible, ExpressibleByIntegerLiteral {
    private static let base: UInt64 = 1_000_000_000
    private var sign: Int8
    private var limbs: [UInt32] // little endian, base 10^9

    public init(integerLiteral value: Int64) { self.init(value) }
    public init(_ value: Int64) {
        sign = value == 0 ? 0 : (value < 0 ? -1 : 1)
        var magnitude = value.magnitude
        var words: [UInt32] = []
        while magnitude > 0 {
            words.append(UInt32(magnitude % Self.base))
            magnitude /= Self.base
        }
        limbs = words
    }

    public init(_ text: String) throws {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var negative = false
        if value.first == "-" { negative = true; value.removeFirst() }
        else if value.first == "+" { value.removeFirst() }
        guard !value.isEmpty, value.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else {
            throw MathError.invalidNumber(text)
        }
        var words: [UInt32] = []
        while !value.isEmpty {
            let count = min(9, value.count)
            let tail = String(value.suffix(count))
            guard let word = UInt32(tail) else { throw MathError.invalidNumber(text) }
            words.append(word)
            value.removeLast(count)
        }
        self.init(sign: negative ? -1 : 1, limbs: words)
    }

    private init(sign: Int8, limbs: [UInt32]) {
        var normalized = limbs
        while normalized.last == 0 { normalized.removeLast() }
        self.limbs = normalized
        self.sign = normalized.isEmpty ? 0 : sign
    }

    public static let zero = BigInteger(0)
    public static let one = BigInteger(1)
    public var isZero: Bool { sign == 0 }
    public var isNegative: Bool { sign < 0 }
    public var magnitude: BigInteger { BigInteger(sign: isZero ? 0 : 1, limbs: limbs) }
    public var int64Value: Int64? { Int64(description) }
    public var doubleValue: Double { Double(description) ?? (isNegative ? -.infinity : .infinity) }
    public var decimalDigitCount: Int { limbs.isEmpty ? 1 : (limbs.count - 1) * 9 + String(limbs.last!).count }

    public var description: String {
        guard let last = limbs.last else { return "0" }
        let rest = limbs.dropLast().reversed().map { word in
            let s = String(word)
            return String(repeating: "0", count: 9 - s.count) + s
        }.joined()
        return (sign < 0 ? "-" : "") + String(last) + rest
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = try BigInteger(container.decode(String.self))
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public static prefix func - (value: BigInteger) -> BigInteger {
        BigInteger(sign: -value.sign, limbs: value.limbs)
    }
    private static func compareMagnitude(_ a: [UInt32], _ b: [UInt32]) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in a.indices.reversed() where a[i] != b[i] { return a[i] < b[i] ? -1 : 1 }
        return 0
    }
    public static func < (a: BigInteger, b: BigInteger) -> Bool {
        if a.sign != b.sign { return a.sign < b.sign }
        let comparison = compareMagnitude(a.limbs, b.limbs)
        return a.sign < 0 ? comparison > 0 : comparison < 0
    }
    private static func addMagnitude(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var result: [UInt32] = []
        var carry: UInt64 = 0
        for index in 0..<max(a.count, b.count) {
            let sum = UInt64(index < a.count ? a[index] : 0) + UInt64(index < b.count ? b[index] : 0) + carry
            result.append(UInt32(sum % base)); carry = sum / base
        }
        if carry > 0 { result.append(UInt32(carry)) }
        return result
    }
    /// a must have magnitude >= b.
    private static func subtractMagnitude(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var result: [UInt32] = []
        var borrow: Int64 = 0
        for index in a.indices {
            var difference = Int64(a[index]) - Int64(index < b.count ? b[index] : 0) - borrow
            if difference < 0 { difference += Int64(base); borrow = 1 } else { borrow = 0 }
            result.append(UInt32(difference))
        }
        while result.last == 0 { result.removeLast() }
        return result
    }
    public static func + (a: BigInteger, b: BigInteger) -> BigInteger {
        if a.isZero { return b }; if b.isZero { return a }
        if a.sign == b.sign { return BigInteger(sign: a.sign, limbs: addMagnitude(a.limbs, b.limbs)) }
        let comparison = compareMagnitude(a.limbs, b.limbs)
        if comparison == 0 { return .zero }
        if comparison > 0 { return BigInteger(sign: a.sign, limbs: subtractMagnitude(a.limbs, b.limbs)) }
        return BigInteger(sign: b.sign, limbs: subtractMagnitude(b.limbs, a.limbs))
    }
    public static func - (a: BigInteger, b: BigInteger) -> BigInteger { a + (-b) }
    public static func * (a: BigInteger, b: BigInteger) -> BigInteger {
        if a.isZero || b.isZero { return .zero }
        var result = Array(repeating: UInt32(0), count: a.limbs.count + b.limbs.count)
        for i in a.limbs.indices {
            var carry: UInt64 = 0
            for j in b.limbs.indices {
                let value = UInt64(a.limbs[i]) * UInt64(b.limbs[j]) + UInt64(result[i + j]) + carry
                result[i + j] = UInt32(value % base); carry = value / base
            }
            result[i + b.limbs.count] = UInt32(carry)
        }
        return BigInteger(sign: a.sign * b.sign, limbs: result)
    }
    private func multiplied(by digit: UInt32) -> BigInteger {
        if digit == 0 || isZero { return .zero }
        var result: [UInt32] = []; var carry: UInt64 = 0
        for word in limbs {
            let value = UInt64(word) * UInt64(digit) + carry
            result.append(UInt32(value % Self.base)); carry = value / Self.base
        }
        if carry > 0 { result.append(UInt32(carry)) }
        return BigInteger(sign: sign, limbs: result)
    }
    public func quotientAndRemainder(dividingBy divisor: BigInteger) throws -> (quotient: BigInteger, remainder: BigInteger) {
        guard !divisor.isZero else { throw MathError.divisionByZero }
        if Self.compareMagnitude(limbs, divisor.limbs) < 0 { return (.zero, self) }
        // Single-word denominators and decimal scale factors are common in
        // factorials, exact decimal rendering, and fixed-point arithmetic.
        if divisor.limbs.dropLast().allSatisfy({ $0 == 0 }), let word = divisor.limbs.last {
            let shift = divisor.limbs.count - 1
            let high = Array(limbs.dropFirst(shift))
            var quotient = Array(repeating: UInt32(0), count: high.count)
            var carry: UInt64 = 0
            for index in high.indices.reversed() {
                let value = carry * Self.base + UInt64(high[index])
                quotient[index] = UInt32(value / UInt64(word)); carry = value % UInt64(word)
            }
            let remainder = Array(limbs.prefix(shift)) + [UInt32(carry)]
            return (BigInteger(sign: sign * divisor.sign, limbs: quotient), BigInteger(sign: sign, limbs: remainder))
        }
        let denominator = divisor.magnitude
        var quotient = Array(repeating: UInt32(0), count: limbs.count)
        var remainder = BigInteger.zero
        for index in limbs.indices.reversed() {
            remainder = BigInteger(sign: 1, limbs: [limbs[index]] + remainder.limbs)
            var low: UInt64 = 0; var high = Self.base - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if denominator.multiplied(by: UInt32(middle)) <= remainder { low = middle } else { high = middle - 1 }
            }
            quotient[index] = UInt32(low)
            remainder = remainder - denominator.multiplied(by: UInt32(low))
        }
        return (BigInteger(sign: sign * divisor.sign, limbs: quotient), BigInteger(sign: sign, limbs: remainder.limbs))
    }
    public static func gcd(_ a: BigInteger, _ b: BigInteger) -> BigInteger {
        var x = a.magnitude; var y = b.magnitude
        while !y.isZero {
            // y was checked nonzero; division cannot fail.
            let remainder = try! x.quotientAndRemainder(dividingBy: y).remainder
            x = y; y = remainder
        }
        return x
    }
    public func power(_ exponent: Int) throws -> BigInteger {
        try Task.checkCancellation()
        guard exponent >= 0, exponent <= 100_000 else { throw MathError.resourceLimit("Integer exponent must be in 0...100000") }
        var n = exponent; var base = self; var result = BigInteger.one
        while n > 0 {
            try Task.checkCancellation()
            if n & 1 == 1 { result = result * base }
            n /= 2
            if n > 0 { base = base * base }
            guard result.decimalDigitCount <= 100_000, base.decimalDigitCount <= 100_000 else {
                throw MathError.resourceLimit("Exact integer result exceeds 100000 digits")
            }
        }
        return result
    }
    public func squareRoot() throws -> (root: BigInteger, remainder: BigInteger) {
        try Task.checkCancellation()
        guard !isNegative else { throw MathError.domain("Integer square root requires a nonnegative integer") }
        if self < BigInteger(2) { return (self, .zero) }
        var x = try BigInteger(10).power((decimalDigitCount + 1) / 2)
        while true {
            try Task.checkCancellation()
            let division = try quotientAndRemainder(dividingBy: x).quotient
            let next = try (x + division).quotientAndRemainder(dividingBy: BigInteger(2)).quotient
            if next >= x { return (x, self - x * x) }
            x = next
        }
    }
}

/// Reduced exact rational number. Denominator is always positive.
public struct Rational: Sendable, Hashable, Comparable, Codable, CustomStringConvertible, ExpressibleByIntegerLiteral {
    public let numerator: BigInteger
    public let denominator: BigInteger
    public init(integerLiteral value: Int64) { self.init(value) }
    public init(_ integer: Int64) { numerator = BigInteger(integer); denominator = .one }
    public init(_ integer: BigInteger) { numerator = integer; denominator = .one }
    public init(_ numerator: BigInteger, _ denominator: BigInteger) throws {
        guard !denominator.isZero else { throw MathError.divisionByZero }
        let factor = BigInteger.gcd(numerator, denominator)
        let n = try numerator.quotientAndRemainder(dividingBy: factor).quotient
        let d = try denominator.quotientAndRemainder(dividingBy: factor).quotient
        self.numerator = d.isNegative ? -n : n
        self.denominator = d.magnitude
    }
    public init(decimal text: String) throws {
        let scientific = text.lowercased().split(separator: "e", omittingEmptySubsequences: false)
        guard scientific.count <= 2 else { throw MathError.invalidNumber(text) }
        let exponent: Int
        if scientific.count == 2 {
            guard let value = Int(scientific[1]), (-10_000...10_000).contains(value) else { throw MathError.invalidNumber(text) }
            exponent = value
        } else { exponent = 0 }
        var mantissa = String(scientific[0]); let negative = mantissa.first == "-"
        if mantissa.first == "-" || mantissa.first == "+" { mantissa.removeFirst() }
        let parts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.contains(where: { !$0.isEmpty }) else { throw MathError.invalidNumber(text) }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        let digits = String(parts[0]) + fraction
        guard digits.count <= 100_000 else { throw MathError.resourceLimit("Numeric literal exceeds 100000 digits") }
        let integer = try BigInteger((negative ? "-" : "") + digits)
        let scale = fraction.count - exponent
        if scale > 0 { try self.init(integer, BigInteger(10).power(scale)) }
        else { self.init(try integer * BigInteger(10).power(-scale)) }
    }
    public var isInteger: Bool { denominator == .one }
    public var isZero: Bool { numerator.isZero }
    public var doubleValue: Double {
        let n = numerator.doubleValue, d = denominator.doubleValue
        if n.isFinite, d.isFinite { return n / d }
        // Avoid inf/inf for large but moderate-ratio exact fractions.
        let ns = numerator.magnitude.description, ds = denominator.description
        let leadingN = Double(ns.prefix(16)) ?? 0
        let leadingD = Double(ds.prefix(16)) ?? 1
        let scale = (ns.count - min(ns.count, 16)) - (ds.count - min(ds.count, 16))
        return (numerator.isNegative ? -1 : 1) * leadingN / leadingD * Foundation.pow(10, Double(scale))
    }
    var logarithmicMagnitude: Double {
        if numerator.isZero { return -.infinity }
        let n = numerator.magnitude.description, d = denominator.description
        let nCount = min(n.count, 16), dCount = min(d.count, 16)
        let leadingN = Double(n.prefix(nCount))!, leadingD = Double(d.prefix(dCount))!
        return log(leadingN / leadingD) + Double((n.count - nCount) - (d.count - dCount)) * log(10)
    }
    func squareRootApproximation() throws -> Double {
        guard !numerator.isNegative else { throw MathError.domain("Real square root requires a nonnegative value") }
        if isZero { return 0 }
        let value = doubleValue
        let result = value > 0 && value.isFinite ? sqrt(value) : exp(logarithmicMagnitude / 2)
        guard result.isFinite, result != 0 else { throw MathError.resourceLimit("Square root is outside binary64 range; use high-precision or exact arithmetic") }
        return result
    }
    public var description: String { isInteger ? numerator.description : "\(numerator)/\(denominator)" }
    private enum CodingKeys: String, CodingKey { case numerator, denominator }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(container.decode(BigInteger.self, forKey: .numerator), container.decode(BigInteger.self, forKey: .denominator))
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(numerator, forKey: .numerator); try container.encode(denominator, forKey: .denominator)
    }
    public static prefix func - (value: Rational) -> Rational { try! Rational(-value.numerator, value.denominator) }
    public static func + (a: Rational, b: Rational) -> Rational {
        try! Rational(a.numerator * b.denominator + b.numerator * a.denominator, a.denominator * b.denominator)
    }
    public static func - (a: Rational, b: Rational) -> Rational { a + (-b) }
    public static func * (a: Rational, b: Rational) -> Rational {
        try! Rational(a.numerator * b.numerator, a.denominator * b.denominator)
    }
    public func divided(by other: Rational) throws -> Rational {
        try Rational(numerator * other.denominator, denominator * other.numerator)
    }
    public func power(_ exponent: Int) throws -> Rational {
        guard exponent != Int.min else { throw MathError.resourceLimit("Exponent too large") }
        if exponent < 0 { return try Rational(denominator.power(-exponent), numerator.power(-exponent)) }
        return try Rational(numerator.power(exponent), denominator.power(exponent))
    }
    public static func < (a: Rational, b: Rational) -> Bool { a.numerator * b.denominator < b.numerator * a.denominator }

    /// Round to a decimal place without first converting to binary floating
    /// point. Midpoints round away from zero; negative places round to tens,
    /// hundreds, and higher powers of ten.
    public func rounded(places: Int = 0) throws -> Rational {
        guard (-10_000...10_000).contains(places) else { throw MathError.resourceLimit("Exact decimal places must be in -10000...10000") }
        let scale = try BigInteger(10).power(abs(places))
        let scaledNumerator = places >= 0 ? numerator.magnitude * scale : numerator.magnitude
        let scaledDenominator = places >= 0 ? denominator : denominator * scale
        let division = try scaledNumerator.quotientAndRemainder(dividingBy: scaledDenominator)
        var integer = division.quotient
        if division.remainder * BigInteger(2) >= scaledDenominator { integer = integer + .one }
        if numerator.isNegative { integer = -integer }
        return places >= 0 ? try Rational(integer, scale) : Rational(integer * scale)
    }

    /// Decimal rendering rounded half away from zero. Exact storage is unchanged.
    public func decimalString(places: Int = 30) throws -> String {
        guard (0...10_000).contains(places) else { throw MathError.resourceLimit("Decimal places must be in 0...10000") }
        let scaled = try numerator.magnitude * BigInteger(10).power(places)
        let division = try scaled.quotientAndRemainder(dividingBy: denominator)
        let rounded = division.quotient + (division.remainder * BigInteger(2) >= denominator ? .one : .zero)
        var digits = rounded.description
        if places > 0 {
            if digits.count <= places { digits = String(repeating: "0", count: places + 1 - digits.count) + digits }
            let point = digits.index(digits.endIndex, offsetBy: -places)
            digits.insert(".", at: point)
        }
        return (numerator.isNegative && !rounded.isZero ? "-" : "") + digits
    }
}
