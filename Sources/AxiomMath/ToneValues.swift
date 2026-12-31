import Foundation

/// A pure mathematical description of a continuous sine signal. Evaluating or
/// decoding this value never creates an audio device or starts playback.
public struct MathTone: Codable, Sendable, Equatable, CustomStringConvertible {
    public let frequencySource: Rational
    public let gainSource: Rational
    public let frequency: Double
    public let gain: Double
    public let maximumGain: Double

    public init(frequency: MathValue, gain: MathValue? = nil) throws {
        func exactReal(_ value: MathValue) throws -> Rational {
            if case .exact(let rational) = value { return rational }
            return try Rational(exactBinary64: value.requireReal())
        }
        try self.init(frequencySource: exactReal(frequency),
                      gainSource: gain.map(exactReal))
    }

    public init(frequency: Double, gain: Double? = nil) throws {
        try self.init(frequency: .real(frequency), gain: gain.map(MathValue.real))
    }

    private init(frequencySource: Rational, gainSource requested: Rational?) throws {
        try Task.checkCancellation()
        guard frequencySource >= 20, frequencySource <= 20_000 else {
            throw MathError.domain("tone frequency must be between 20 and 20000 Hz")
        }
        let maximum = min(Rational(10), try Rational(660).divided(by: frequencySource))
        let sourceGain = requested ?? min(Rational(1), maximum)
        // The exact source, including a tiny displacement past an endpoint,
        // decides the domain before binary64 can round it onto that endpoint.
        guard sourceGain >= 0, sourceGain <= maximum else {
            throw MathError.domain("tone gain must be between 0 and min(10,660/frequency)")
        }
        self.frequencySource = frequencySource
        self.gainSource = sourceGain
        frequency = try MathValue.exact(frequencySource).requireReal()
        gain = try MathValue.exact(sourceGain).requireReal()
        maximumGain = try MathValue.exact(maximum).requireReal()
    }

    public var description: String {
        "tone(" + frequencySource.description + ", " + gainSource.description + ")"
    }

    private enum CodingKeys: String, CodingKey {
        case frequencySource, gainSource, frequency, gain, maximumGain
    }

    private static func rational(_ source: String) throws -> Rational {
        let parts = source.split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count) else { throw MathError.invalidNumber(source) }
        let numerator = try BigInteger(String(parts[0]))
        let denominator = try parts.count == 2 ? BigInteger(String(parts[1])) : BigInteger.one
        return try Rational(numerator, denominator)
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Projected fields are read-only caches. Recompute them from the
        // validated sources; a hand-edited cache cannot bypass the domain.
        try self.init(frequencySource: Self.rational(values.decode(String.self, forKey: .frequencySource)),
                      gainSource: Self.rational(values.decode(String.self, forKey: .gainSource)))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(frequencySource.description, forKey: .frequencySource)
        try values.encode(gainSource.description, forKey: .gainSource)
        try values.encode(frequency, forKey: .frequency)
        try values.encode(gain, forKey: .gain)
        try values.encode(maximumGain, forKey: .maximumGain)
    }
}

enum ToneFunctions {
    static func apply(_ values: [MathValue]) throws -> MathValue {
        try BuiltinFunctions.arity("tone", values, 1...2)
        return try broadcastArguments(values) { arguments in
            .tone(try MathTone(frequency: arguments[0], gain: arguments.count == 2 ? arguments[1] : nil))
        }
    }
}
