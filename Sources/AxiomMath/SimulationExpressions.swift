import Foundation

/// Stable simulation seeds use explicit byte arithmetic, never Swift's
/// process-randomized Hasher. This is not a cryptographic primitive.
enum SimulationSeed {
    static func derive(_ seed: UInt64, components: [String]) -> UInt64 {
        var state = seed ^ 0xcbf29ce484222325
        for component in components {
            for byte in component.utf8 { state = (state ^ UInt64(byte)) &* 0x100000001b3 }
            state = (state ^ 0xff) &* 0x100000001b3
        }
        return state
    }

    static func key(_ value: MathValue) throws -> String {
        try Task.checkCancellation()
        switch value {
        case .exact(let number): return "n:" + number.description
        case .real(let number): return "n:" + (try Rational(decimal: String(number))).description
        case .complex(let number):
            if number.imaginary == 0 { return try key(.real(number.real)) }
            return "c:" + (try key(.real(number.real))) + ":" + (try key(.real(number.imaginary)))
        case .boolean(let value): return value ? "b:1" : "b:0"
        case .list(let values): return "l:[" + (try values.map(key)).joined(separator: ";") + "]"
        case .matrix(let matrix): return "m:[" + (try matrix.values.map { try $0.map(key).joined(separator: ";") }).joined(separator: "/") + "]"
        case .point(let point): return "p:(" + (try point.coordinates.map(key)).joined(separator: ";") + ")"
        case .regressionParameter(let parameter): return try key(.real(parameter.estimate))
        case .spatial, .geometry, .color, .tone, .statisticalPlot, .regression, .distribution, .inferenceTest, .confidenceInterval:
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            if case .distribution(let law) = value {
                return String(decoding: try encoder.encode(MathValue.distribution(law.simulationIdentity())), as: UTF8.self)
            }
            return String(decoding: try encoder.encode(value), as: UTF8.self)
        }
    }

    static func validateExtraSeed(_ value: MathValue) throws {
        switch value {
        case .exact: _ = try checked(value)
        case .real(let number) where number.isFinite: break
        case .complex(let number) where number.isFinite && number.imaginary == 0: break
        case .regressionParameter: _ = try checked(value)
        default: throw MathError.domain("An additional random seed must be a finite real number")
        }
    }
}

/// SplitMix64 supplies reproducible list sampling and uniform simulation.
/// Distribution sampling is delegated to the installed numerical backend.
private struct SimulationSequence {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }
    mutating func uniform() -> Double { Double(next() >> 11) / 9_007_199_254_740_992.0 }
    mutating func index(upperBound: Int) -> Int {
        let bound = UInt64(upperBound), threshold = (0 &- bound) % bound
        while true {
            let value = next()
            if value >= threshold { return Int(value % bound) }
        }
    }
}

enum SimulationExpressions {
    static func sample(receiver: MathValue?, count: Int, seed: UInt64, engine: MathEngine) throws -> [MathValue] {
        try Task.checkCancellation()
        guard (0...100_000).contains(count) else { throw MathError.resourceLimit("Random sample count must be in 0...100000") }
        var generator = SimulationSequence(state: seed)
        if let receiver {
            switch receiver {
            case .list(let values):
                guard count == 0 || !values.isEmpty else { throw MathError.domain("Cannot sample from an empty list") }
                return try (0..<count).map { index in
                    if index & 255 == 0 { try Task.checkCancellation() }
                    return values[generator.index(upperBound: values.count)]
                }
            case .distribution(let distribution):
                let resolvedSeed = try Rational(BigInteger(String(seed)))
                return try engine.distributionOperation(.random, distribution: distribution, arguments: [.integer(Int64(count)), .exact(resolvedSeed)]).requireList()
            default: throw MathError.domain(".random requires a list or a probability distribution")
            }
        }
        return try (0..<count).map { index in
            if index & 255 == 0 { try Task.checkCancellation() }
            return .real(generator.uniform())
        }
    }

    static func shuffle(_ receiver: MathValue, seed: UInt64) throws -> MathValue {
        try Task.checkCancellation()
        var values = try receiver.requireList(), generator = SimulationSequence(state: seed)
        guard values.count <= 100_000 else { throw MathError.resourceLimit("Shuffle list exceeds 100000 elements") }
        if values.count > 1 {
            for index in stride(from: values.count - 1, through: 1, by: -1) {
                if index & 255 == 0 { try Task.checkCancellation() }
                values.swapAt(index, generator.index(upperBound: index + 1))
            }
        }
        return .list(values)
    }
}
