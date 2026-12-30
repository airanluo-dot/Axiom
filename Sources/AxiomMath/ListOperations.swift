import Foundation

/// Scalar native functions opt into the same list broadcasting used by core
/// operations. Data-list arguments can be excluded by selecting input indices.
public enum FunctionBroadcast: Codable, Sendable, Equatable {
    case none
    case all
    case arguments(Set<Int>)
}

func broadcastArguments(_ arguments: [MathValue], mode: FunctionBroadcast = .all, function: ([MathValue]) throws -> MathValue) throws -> MathValue {
    var remaining = 100_001
    func eligible(_ index: Int) -> Bool {
        switch mode { case .none: return false; case .all: return true; case .arguments(let indices): return indices.contains(index) }
    }
    func visit(_ values: [MathValue], depth: Int) throws -> MathValue {
        if remaining & 255 == 0 || remaining == 100_001 { try Task.checkCancellation() }
        remaining -= 1
        guard remaining >= 0, depth <= 128 else { throw MathError.resourceLimit("List broadcasting exceeded its size or nesting limit") }
        let lists = values.enumerated().compactMap { eligible($0.offset) ? $0.element.listValue : nil }
        guard let first = lists.first else { return try checked(function(values)) }
        guard lists.allSatisfy({ $0.count == first.count }) else { throw MathError.dimensionMismatch("Broadcast lists must have equal lengths") }
        return .list(try first.indices.map { index in
            let inputs = values.enumerated().map { offset, value in eligible(offset) ? (value.listValue?[index] ?? value) : value }
            return try visit(inputs, depth: depth + 1)
        })
    }
    return try visit(arguments, depth: 0)
}

enum ListOperations {
    static let names: Set<String> = ["repeat", "range", "rangepattern", "slice"]

    static func apply(_ name: String, _ values: [MathValue]) throws -> MathValue {
        try Task.checkCancellation()
        switch name {
        case "repeat":
            try BuiltinFunctions.arity(name, values, 2...2)
            if let counts = values[1].listValue {
                let elements = try values[0].requireList()
                guard elements.count == counts.count else { throw MathError.dimensionMismatch("Repeated values and frequency counts must have equal lengths") }
                let frequencies = try counts.map { try BuiltinFunctions.integer($0) }
                var total = 0
                for frequency in frequencies {
                    guard frequency >= 0, frequency <= 100_000 - total else { throw MathError.resourceLimit("Repeat frequencies must be nonnegative and total at most 100000") }
                    total += frequency
                }
                var result: [MathValue] = []; result.reserveCapacity(total)
                for (value, frequency) in zip(elements, frequencies) { result.append(contentsOf: repeatElement(value, count: frequency)) }
                return .list(result)
            }
            let count = try BuiltinFunctions.integer(values[1])
            guard (0...100_000).contains(count) else { throw MathError.resourceLimit("Repeat count must be in 0...100000") }
            return .list(Array(repeating: values[0], count: count))
        case "range":
            try BuiltinFunctions.arity(name, values, 2...3)
            return try range(first: values[0], last: values[1], step: values.count == 3 ? values[2] : .integer(1))
        case "rangepattern":
            try BuiltinFunctions.arity(name, values, 2...2)
            let prefix = try values[0].requireList()
            guard prefix.count >= 2 else { throw MathError.domain("A stepped range needs at least two initial values") }
            let step = try arithmetic("-", prefix[1], prefix[0])
            if prefix.count > 2 {
                for index in 2..<prefix.count {
                    let expected = try arithmetic("+", prefix[index - 1], step)
                    if case .exact = expected, case .exact = prefix[index] {
                        guard expected == prefix[index] else { throw MathError.domain("The initial range values must have a constant step") }
                    } else {
                        let a = try expected.requireReal(), b = try prefix[index].requireReal()
                        guard abs(a - b) <= 8 * Double.ulpOfOne * max(abs(a), abs(b), Double.leastNormalMagnitude) else { throw MathError.domain("The initial range values must have a constant step") }
                    }
                }
            }
            return try range(first: prefix[0], last: values[1], step: step)
        case "slice":
            try BuiltinFunctions.arity(name, values, 2...3)
            let list = try values[0].requireList(), first = try BuiltinFunctions.integer(values[1])
            let last = values.count == 3 ? try BuiltinFunctions.integer(values[2]) : list.count
            guard first >= 1, last >= 0, last <= list.count else { throw MathError.domain("Slice indices start at 1 and the end must not exceed the list length") }
            if first > last { return .list([]) }
            return .list(Array(list[(first - 1)..<last]))
        default: throw MathError.unknownFunction(name)
        }
    }

    private static func range(first: MathValue, last: MathValue, step: MathValue) throws -> MathValue {
        let count: Int
        if case .exact(let a) = first, case .exact(let b) = last, case .exact(let increment) = step {
            guard !increment.isZero else { throw MathError.domain("Range step cannot be zero") }
            let span = try (b - a).divided(by: increment)
            if span < 0 { return .list([]) }
            let quotient = try span.numerator.quotientAndRemainder(dividingBy: span.denominator).quotient
            guard quotient < BigInteger(100_000), let bounded = quotient.int64Value else { throw MathError.resourceLimit("Range exceeds 100000 elements") }
            count = Int(bounded) + 1
        } else {
            let a = try first.requireReal(), b = try last.requireReal(), increment = try step.requireReal()
            guard increment != 0 else { throw MathError.domain("Range step cannot be zero") }
            let difference = b - a
            var span = difference.isFinite ? difference / increment : b / increment - a / increment
            if span < 0 { return .list([]) }
            guard span.isFinite else { throw MathError.resourceLimit("Range exceeds binary64 capacity") }
            let nearest = span.rounded()
            if abs(span - nearest) <= 8 * Double.ulpOfOne * max(1, abs(span)) { span = nearest }
            guard span < 100_000 else { throw MathError.resourceLimit("Range exceeds 100000 elements") }
            count = Int(floor(span)) + 1
        }
        return .list(try (0..<count).map { index in
            if index & 255 == 0 { try Task.checkCancellation() }
            return try arithmetic("+", first, arithmetic("*", step, .integer(Int64(index))))
        })
    }
}
