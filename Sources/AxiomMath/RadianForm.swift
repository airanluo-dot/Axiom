import Foundation

/// A temporary description of a real argument q*pi + r in the current
/// evaluation. The presence of pi follows the source, never its Double value.
/// No user callbacks, conditionals or new graph samples are executed here.
struct RadianForm {
    let multiple: Rational
    let offset: Rational
    let usesPi: Bool

    static func constant(_ name: String) -> Self? {
        guard name == "pi" || name == "tau" else { return nil }
        return Self(multiple: name == "pi" ? 1 : 2, offset: 0, usesPi: true)
    }

    static func numeric(_ value: MathValue) throws -> Self? {
        switch value {
        case .exact(let x): return Self(multiple: 0, offset: x, usesPi: false)
        case .real(let x): return try Self(multiple: 0, offset: Rational(exactBinary64: x), usesPi: false)
        default: return nil
        }
    }

    static func applies(_ name: String, engine: MathEngine, builtinOnly: Bool) -> Bool {
        guard engine.options.angleUnit == .radians else { return false }
        switch name.lowercased() {
        case "sin", "cos", "tan", "sec", "csc", "cot":
            return builtinOnly || (engine.nativeFunctions[name] == nil && engine.userFunctions[name] == nil)
        default: return false
        }
    }

    func result(_ name: String) throws -> MathValue? {
        let operation = name.lowercased()
        if !usesPi { return try ScalarElementary.exactUnary(operation, offset, degrees: false) }
        let value = try ScalarElementary.circular(operation, piMultiple: multiple, offset: offset)
        if case .real(0) = value, offset.isZero, multiple < 0, ["sin", "tan", "cot"].contains(operation) {
            return .real(-0.0)
        }
        return value
    }

    func unary(_ op: String) -> Self? {
        if op == "+" { return self }
        if op == "-" { return Self(multiple: -multiple, offset: -offset, usesPi: usesPi) }
        return nil
    }

    func combining(_ op: String, with other: Self) throws -> Self? {
        let q: Rational, r: Rational
        switch op {
        case "+": q = multiple + other.multiple; r = offset + other.offset
        case "-": q = multiple - other.multiple; r = offset - other.offset
        case "*" where multiple.isZero || other.multiple.isZero:
            q = multiple * other.offset + other.multiple * offset
            r = offset * other.offset
        case "/" where other.multiple.isZero && !other.offset.isZero:
            q = try multiple.divided(by: other.offset)
            r = try offset.divided(by: other.offset)
        default: return nil
        }
        _ = try checked(.exact(q))
        _ = try checked(.exact(r))
        return Self(multiple: q, offset: r, usesPi: usesPi || other.usesPi)
    }
}

/// These values travel with the result of an actual evaluation. They are
/// never looked up by numeric equality. A branch or parameter can therefore
/// be symbolic on one call and an ordinary Double on the next.
enum RadianSource {
    case scalar(RadianForm)
    case list([RadianSource?])

    static func constant(_ key: String) -> Self? { RadianForm.constant(key).map(Self.scalar) }
    static func members(_ children: [Self?]) -> Self? {
        children.contains(where: { $0 != nil }) ? .list(children) : nil
    }
    func element(_ index: Int) -> Self? {
        if case .list(let items) = self { return items.indices.contains(index) ? items[index] : nil }
        return self
    }
    func unary(_ operation: String) -> Self? {
        switch self {
        case .scalar(let value): return value.unary(operation).map(Self.scalar)
        case .list(let children): return .members(children.map { $0?.unary(operation) })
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
            return try .members(values.indices.map { i in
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
        if case .real = value, case .scalar(let form) = self, let result = try form.result(name) { return result }
        return try BuiltinFunctions.apply(name, [value], options: engine.options,
            matrixBackend: engine.matrixBackend, geometryBackend: engine.geometryBackend)
    }
}

/// Per-call output only. No mutable state outlives the expression, is
/// serialized to a document, or crosses a native callback boundary.
final class RadianCapture {
    var source: RadianSource?
}

extension ExpressionEvaluator {
    func callArguments(_ inputs: [MathExpression], variables: [String: MathValue], depth: Int,
                       preserving: Bool) throws -> ([MathValue], [RadianSource?]) {
        guard preserving else {
            return (try inputs.map { try evaluate($0, variables: variables, depth: depth + 1) }, [])
        }
        var values = [MathValue](), sources = [RadianSource?]()
        for input in inputs {
            let capture = RadianCapture()
            values.append(try evaluate(input, variables: variables, depth: depth + 1, capture: capture))
            sources.append(capture.source)
        }
        return (values,sources)
    }
}
