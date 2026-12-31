import Foundation

/// A temporary description of a real argument q*pi + r in the current
/// evaluation. The presence of pi follows the source, never its Double value.
/// No user callbacks, conditionals or new graph samples are executed here.
struct RadianForm: Sendable {
    let multiple: Rational
    let offset: Rational
    let usesPi: Bool
    var replay: RadianReplay?

    static func constant(_ name: String) -> Self? {
        guard name == "pi" || name == "tau" else { return nil }
        return Self(multiple: name == "pi" ? 1 : 2, offset: 0, usesPi: true, replay: .constant(name))
    }

    static func numeric(_ value: MathValue) throws -> Self? {
        switch value {
        case .exact(let x): return Self(multiple: 0, offset: x, usesPi: false, replay: .exact(x))
        case .real(let x): return try Self(multiple: 0, offset: Rational(exactBinary64: x), usesPi: false, replay: .real(x))
        default: return nil
        }
    }

    static func applies(_ name: String, engine: MathEngine, builtinOnly: Bool) -> Bool {
        switch name.lowercased() {
        case "sin", "cos", "tan", "sec", "csc", "cot":
            return builtinOnly || (engine.nativeFunctions[name] == nil && engine.userFunctions[name] == nil)
        default: return false
        }
    }

    func result(_ name: String, degrees: Bool) throws -> MathValue? {
        let operation = name.lowercased()
        if !usesPi { return try ScalarElementary.exactUnary(operation, offset, degrees: degrees) }
        guard !degrees else { return nil }
        let value = try ScalarElementary.circular(operation, piMultiple: multiple, offset: offset)
        if case .real(0) = value, offset.isZero, multiple < 0, ["sin", "tan", "cot"].contains(operation) {
            return .real(-0.0)
        }
        return value
    }

    func unary(_ op: String) -> Self? {
        if op == "+" { return self }
        if op == "-" { return Self(multiple: -multiple, offset: -offset, usesPi: usesPi, replay: replay?.negative()) }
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
        return Self(multiple: q, offset: r, usesPi: usesPi || other.usesPi,
                    replay: replay?.combined(op, with: other.replay))
    }
}
