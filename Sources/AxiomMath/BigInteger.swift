import Foundation
import CNativeMath

/// Signed arbitrary-size integer backed by GMP's native exact arithmetic.
/// Decimal serialization is intentionally independent of internal limb layout.
public struct BigInteger: Sendable, Hashable, Comparable, Codable, CustomStringConvertible, ExpressibleByIntegerLiteral {
    /// The C ABI exposes only immutable values. Swift reference counting owns
    /// each handle; sharing this storage across tasks never mutates GMP limbs.
    private final class Storage: @unchecked Sendable {
        let handle: OpaquePointer
        init(_ handle: OpaquePointer) { self.handle = handle }
        deinit { axiom_bigint_destroy(handle) }
    }
    private let storage: Storage
    private init(adopting handle: OpaquePointer) { storage = Storage(handle) }

    public init(integerLiteral value: Int64) { self.init(value) }
    public init(_ value: Int64) {
        self = Self.make("create integer") { axiom_bigint_create_i64(value, $0) }
    }
    public init(_ text: String) throws {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var pointer: OpaquePointer?
        let status = value.utf8CString.withUnsafeBufferPointer { bytes in
            axiom_bigint_create_decimal(bytes.baseAddress, bytes.count - 1, &pointer)
        }
        if status == AXIOM_NATIVE_INVALID_ARGUMENT { throw MathError.invalidNumber(text) }
        try Self.check(status, operation: "parse exact integer")
        guard let pointer else { throw MathError.nonConvergence("Native integer construction returned no value") }
        self.init(adopting: pointer)
    }

    public static let zero = BigInteger(0)
    public static let one = BigInteger(1)
    private var sign: Int32 {
        var result: Int32 = 0
        Self.require(axiom_bigint_sign(storage.handle, &result), operation: "integer sign")
        return result
    }
    public var isZero: Bool { sign == 0 }
    public var isNegative: Bool { sign < 0 }
    public var magnitude: BigInteger {
        if !isNegative { return self }
        return Self.make("integer magnitude") { axiom_bigint_absolute(storage.handle, $0) }
    }
    // Preserve the standard library's correctly rounded decimal conversion.
    // GMP mpz_get_d truncates toward zero and is deliberately not substituted.
    public var int64Value: Int64? { Int64(description) }
    public var doubleValue: Double { Double(description) ?? (isNegative ? -.infinity : .infinity) }
    public var decimalDigitCount: Int {
        var digits = 0
        Self.require(axiom_bigint_decimal_digits(storage.handle, &digits), operation: "integer digit count")
        return digits
    }
    public var description: String {
        var pointer: UnsafeMutablePointer<CChar>?
        var length = 0
        Self.require(axiom_bigint_copy_decimal(storage.handle, &pointer, &length), operation: "format exact integer")
        guard let pointer else { preconditionFailure("Native integer formatting returned no buffer") }
        defer { axiom_native_free(pointer) }
        return String(cString: pointer)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = try BigInteger(container.decode(String.self))
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
    public func hash(into hasher: inout Hasher) { hasher.combine(description) }
    public static func == (a: BigInteger, b: BigInteger) -> Bool { compare(a, b) == 0 }
    public static func < (a: BigInteger, b: BigInteger) -> Bool { compare(a, b) < 0 }
    private static func compare(_ a: BigInteger, _ b: BigInteger) -> Int32 {
        if a.storage === b.storage { return 0 }
        var order: Int32 = 0
        require(axiom_bigint_compare(a.storage.handle, b.storage.handle, &order), operation: "compare integers")
        return order
    }
    public static prefix func - (value: BigInteger) -> BigInteger {
        if value.isZero { return value }
        return make("negate integer") { axiom_bigint_negate(value.storage.handle, $0) }
    }
    public static func + (a: BigInteger, b: BigInteger) -> BigInteger {
        if a.isZero { return b }; if b.isZero { return a }
        return make("add integers") { axiom_bigint_add(a.storage.handle, b.storage.handle, $0) }
    }
    public static func - (a: BigInteger, b: BigInteger) -> BigInteger {
        if b.isZero { return a }
        return make("subtract integers") { axiom_bigint_subtract(a.storage.handle, b.storage.handle, $0) }
    }
    public static func * (a: BigInteger, b: BigInteger) -> BigInteger {
        if a.isZero || b.isZero { return .zero }
        return make("multiply integers") { axiom_bigint_multiply(a.storage.handle, b.storage.handle, $0) }
    }
    public func quotientAndRemainder(dividingBy divisor: BigInteger) throws -> (quotient: BigInteger, remainder: BigInteger) {
        guard !divisor.isZero else { throw MathError.divisionByZero }
        var quotient: OpaquePointer?
        var remainder: OpaquePointer?
        let status = axiom_bigint_divrem(storage.handle, divisor.storage.handle, &quotient, &remainder)
        try Self.check(status, operation: "divide exact integers")
        guard let quotient, let remainder else { throw MathError.nonConvergence("Native integer division returned incomplete output") }
        let result = (quotient: BigInteger(adopting: quotient), remainder: BigInteger(adopting: remainder))
        return result
    }
    public static func gcd(_ a: BigInteger, _ b: BigInteger) -> BigInteger {
        make("integer greatest common divisor") { axiom_bigint_gcd(a.storage.handle, b.storage.handle, $0) }
    }
    public func power(_ exponent: Int) throws -> BigInteger {
        try Task.checkCancellation()
        guard exponent >= 0, exponent <= 100_000 else { throw MathError.resourceLimit("Integer exponent must be in 0...100000") }
        var pointer: OpaquePointer?
        let status = axiom_bigint_power(storage.handle, UInt32(exponent), 100_000, &pointer)
        if status == AXIOM_NATIVE_RESOURCE_LIMIT { throw MathError.resourceLimit("Exact integer result exceeds 100000 digits") }
        try Self.check(status, operation: "exact integer power")
        guard let pointer else { throw MathError.nonConvergence("Native integer power returned no value") }
        let result = BigInteger(adopting: pointer)
        try Task.checkCancellation()
        return result
    }
    public func squareRoot() throws -> (root: BigInteger, remainder: BigInteger) {
        try Task.checkCancellation()
        guard !isNegative else { throw MathError.domain("Integer square root requires a nonnegative integer") }
        var root: OpaquePointer?
        var remainder: OpaquePointer?
        let status = axiom_bigint_sqrtrem(storage.handle, &root, &remainder)
        try Self.check(status, operation: "exact integer square root")
        guard let root, let remainder else { throw MathError.nonConvergence("Native integer square root returned incomplete output") }
        let result = (root: BigInteger(adopting: root), remainder: BigInteger(adopting: remainder))
        try Task.checkCancellation()
        return result
    }

    /// Nonnegative floor root with the exact difference from its nth power.
    /// Perfect rational roots use this GMP result to preserve exact provenance.
    public func nthRoot(_ degree: Int) throws -> (root: BigInteger, remainder: BigInteger) {
        try Task.checkCancellation()
        guard !isNegative, degree > 0 else { throw MathError.domain("Integer root requires a nonnegative radicand and positive degree") }
        guard degree <= 100_000 else { throw MathError.resourceLimit("Integer root degree must not exceed 100000") }
        var root: OpaquePointer?, remainder: OpaquePointer?
        let status = axiom_bigint_rootrem(storage.handle, UInt32(degree), &root, &remainder)
        try Self.check(status, operation: "exact integer nth root")
        guard let root, let remainder else { throw MathError.nonConvergence("Native integer root returned incomplete output") }
        let result = (root: BigInteger(adopting: root), remainder: BigInteger(adopting: remainder))
        try Task.checkCancellation()
        return result
    }

    /// Existing arithmetic operators are nonthrowing. A valid immutable input
    /// cannot produce a domain failure in these operations. Allocation failure
    /// remains fail-fast, as with Swift allocations and GMP's default allocator;
    /// a failed native call must never be replaced by a fabricated numeric zero.
    private static func make(_ operation: String,
                             _ body: (UnsafeMutablePointer<OpaquePointer?>) -> AxiomNativeStatus) -> BigInteger {
        var pointer: OpaquePointer?
        require(body(&pointer), operation: operation)
        guard let pointer else { preconditionFailure("Native \(operation) returned no value") }
        return BigInteger(adopting: pointer)
    }
    private static func require(_ status: AxiomNativeStatus, operation: String) {
        precondition(status == AXIOM_NATIVE_SUCCESS, "Native \(operation) failed (status \(status.rawValue))")
    }
    private static func check(_ status: AxiomNativeStatus, operation: String) throws {
        switch status {
        case AXIOM_NATIVE_SUCCESS: return
        case AXIOM_NATIVE_RESOURCE_LIMIT, AXIOM_NATIVE_ALLOCATION_FAILURE:
            throw MathError.resourceLimit("Native \(operation) exceeded available resources")
        case AXIOM_NATIVE_DOMAIN, AXIOM_NATIVE_INVALID_ARGUMENT:
            throw MathError.domain("Invalid input for native \(operation)")
        case AXIOM_NATIVE_UNSUPPORTED:
            throw MathError.unsupported("Native \(operation) is unsupported")
        default:
            throw MathError.nonConvergence("Native \(operation) failed (status \(status.rawValue))")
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
    /// Legacy nonthrowing approximate view, retained for source compatibility.
    /// Numeric computations use binary64() to round the entire rational once.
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
        let result = try binary64(squareRoot: true)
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
