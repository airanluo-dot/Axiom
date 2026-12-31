import Foundation

/// Provenance of values actually returned by an evaluation. Only leaves that
/// still have a proved q*pi + r form are retained; ordinary binary64 values
/// never acquire pi provenance from their bits.
indirect enum RadianSource: Sendable {
    case scalar(RadianForm)
    case list([RadianSource?])

    static func constant(_ name: String) -> Self? {
        RadianForm.constant(name).map(Self.scalar)
    }

    static func grouped(_ children: [Self?]) -> Self? {
        children.contains { $0 != nil } ? .list(children) : nil
    }

    func element(_ index: Int) -> Self? {
        switch self {
        case .scalar: return self
        case .list(let children): return children.indices.contains(index) ? children[index] : nil
        }
    }

    /// A concrete one-based component path is selection, not broadcasting.
    func selected(_ path: ArraySlice<Int>) -> Self? {
        guard let first = path.first else { return self }
        guard case .list(let children) = self, first >= 1, first <= children.count else { return nil }
        return children[first - 1]?.selected(path.dropFirst())
    }

    func unary(_ operation: String) throws -> Self? {
        switch self {
        case .list(let children):
            return try Self.grouped(children.map { try $0?.unary(operation) })
        case .scalar(let form):
            if operation == "%" {
                return try form.combining("/", with: RadianForm(multiple: 0, offset: 100, usesPi: false, replay: .exact(100))).map(Self.scalar)
            }
            return form.unary(operation).map(Self.scalar)
        }
    }

    private static func form(_ source: Self?, _ value: MathValue) throws -> RadianForm? {
        if case .scalar(let form) = source { return form }
        return try RadianForm.numeric(value)
    }

    /// Reuse the shape that arithmetic just validated. Preserve a large
    /// mixed-unit displacement when scalar addition rounded it away.
    static func combine(_ operation: String, _ a: MathValue, _ b: MathValue,
                        _ first: Self?, _ second: Self?, result: MathValue) throws -> Self? {
        if first == nil && second == nil {
            guard operation == "+" || operation == "-" else { return nil }
            if case .real(let projected) = result {
                // Ordinary binary64 calculations retain the established
                // arithmetic rounding. At a spacing of one or more, an
                // exact offset can erase a full graph coordinate.
                guard projected.ulp >= 1, a.isExact || b.isExact else { return nil }
            } else if result.listValue == nil { return nil }
        }
        try Task.checkCancellation()
        if case .list(let values) = result {
            let left = a.listValue, right = b.listValue
            guard (left?.count ?? values.count) == values.count, (right?.count ?? values.count) == values.count else { return nil }
            return try .grouped(values.indices.map { i in
                try combine(operation, left?[i] ?? a, right?[i] ?? b,
                            first?.element(i), second?.element(i), result: values[i])
            })
        }
        guard case .real = result, ["+","-","*","/"].contains(operation),
              let left = try form(first, a), let right = try form(second, b) else { return nil }
        return try left.combining(operation, with: right).map(Self.scalar)
    }

    func circular(_ name: String, value: MathValue, engine: MathEngine) throws -> MathValue {
        try Task.checkCancellation()
        if case .list(let entries) = value {
            return try .list(entries.enumerated().map { index, member in
                if let origin = element(index) { return try origin.circular(name, value: member, engine: engine) }
                return try BuiltinFunctions.apply(name, [member], options: engine.options,
                    matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)
            })
        }
        if case .real = value, case .scalar(let form) = self, let result = try form.result(name, degrees: engine.angleMode == .degrees) { return result }
        return try BuiltinFunctions.apply(name, [value], options: engine.options,
            matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)
    }

}

/// Keep the result of a single execution inside the package. Public
/// MathValue encoding, CLI result types and document schemas stay unchanged.
package struct EvaluatedMathValue: Sendable {
    package let value: MathValue
    let source: RadianSource?

    package init(_ value: MathValue) {
        self.init(value, source: nil)
    }

    init(_ value: MathValue, source: RadianSource?) {
        self.value = value
        self.source = source
    }

    package static func list(_ values: [Self]) -> Self {
        Self(.list(values.map(\.value)), source: .grouped(values.map(\.source)))
    }
}

extension RadianSource {
    /// Follow the actual one-based permutation or selection. Values with
    /// identical Double projections need not have the same origin. The
    /// ordinary builtin has already checked shape, bounds and arity.
    static func returned(by name: String, values: [MathValue], sources: [Self?], result: MathValue) throws -> Self? {
        guard !values.isEmpty, values.count == sources.count else { return nil }
        let first = sources[0]
        switch name {
        case "at" where values.count == 2:
            func select(_ index: MathValue) throws -> Self? {
                try Task.checkCancellation()
                if case .list(let entries) = index {
                    if entries.allSatisfy({ if case .boolean = $0 { return true }; return false }) {
                        let positions = try entries.indices.filter { try truth(entries[$0]) }
                        return grouped(positions.map { first?.element($0) })
                    }
                    return try grouped(entries.map(select))
                }
                return try first?.element(BuiltinFunctions.integer(index) - 1)
            }
            return try select(values[1])
        case "slice" where values.count >= 2:
            let start = try BuiltinFunctions.integer(values[1]) - 1
            return grouped((result.listValue ?? []).indices.map { first?.element(start + $0) })
        case "reverse":
            return grouped((result.listValue ?? []).indices.reversed().map { first?.element($0) })
        case "join":
            var children: [Self?] = []
            for i in values.indices {
                try Task.checkCancellation()
                if let members = values[i].listValue {
                    children.append(contentsOf: members.indices.map { sources[i]?.element($0) })
                } else { children.append(sources[i]) }
            }
            return grouped(children)
        case "repeat" where values.count == 2:
            if let counts = values[1].listValue {
                var children: [Self?] = []
                for i in counts.indices {
                    try Task.checkCancellation()
                    let count = try BuiltinFunctions.integer(counts[i])
                    children.append(contentsOf: repeatElement(first?.element(i), count: count))
                }
                return grouped(children)
            }
            return grouped(Array(repeating: first, count: result.listValue?.count ?? 0))
        case "sort":
            let keys = try ListStatistics.exactValues(values[values.count == 2 ? 1 : 0].requireList())
            let order = try keys.indices.sorted { i, j in
                try Task.checkCancellation()
                return keys[i] == keys[j] ? i < j : keys[i] < keys[j]
            }
            return grouped(order.map { first?.element($0) })
        case "unique":
            guard let list = values[0].listValue, let output = result.listValue else { return nil }
            var next = 0, origins: [Self?] = []
            for i in list.indices where next < output.count {
                try Task.checkCancellation()
                // Stable uniqueness retains precisely the first occurrence.
                if list[i] == output[next] { origins.append(first?.element(i)); next += 1 }
            }
            return next == output.count ? grouped(origins) : nil
        case "sum", "total", "mean", "product":
            guard case .real = result else { return nil }
            let multiply = name == "product"
            var total = RadianForm(multiple: 0, offset: multiply ? 1 : 0, usesPi: false)
            // Preserve the original reducer. A correctly rounded sum cannot
            // be reconstructed by a left fold of binary64 additions.
            var members: [RadianReplay?] = []
            var count: Int64 = 0
            for i in values.indices {
                let items = values[i].listValue ?? [values[i]]
                for j in items.indices {
                    try Task.checkCancellation()
                    let source = values[i].listValue == nil ? sources[i] : sources[i]?.element(j)
                    guard let item = try form(source, items[j]), let sum = try total.combining(multiply ? "*" : "+", with: item) else { return nil }
                    total = sum
                    members.append(item.replay)
                    count += 1
                }
            }
            if name == "mean" {
                guard count > 0 else { return nil }
                guard let mean = try total.combining("/", with: RadianForm(multiple: 0, offset: Rational(count), usesPi: false)) else { return nil }
                total = mean
            }
            total.replay = .reduction(name, members)
            return .scalar(total)
        default: return nil
        }
    }
}
