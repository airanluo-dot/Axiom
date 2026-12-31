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

    /// Source algebra broadcasts a scalar over a list just like arithmetic.
    func form(at path: ArraySlice<Int>) -> RadianForm? {
        switch self {
        case .scalar(let form): return form
        case .list(let children):
            guard let index = path.first, children.indices.contains(index) else { return nil }
            return children[index]?.form(at: path.dropFirst())
        }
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
                return try form.combining("/", with: RadianForm(multiple: 0, offset: 100, usesPi: false)).map(Self.scalar)
            }
            return form.unary(operation).map(Self.scalar)
        }
    }

    /// Inputs have already undergone the ordinary arithmetic domain and shape
    /// checks. This step reads their captured values and sources only.
    static func combining(_ operation: String, left: MathValue, right: MathValue,
                          leftSource: Self?, rightSource: Self?) throws -> Self? {
        guard leftSource != nil || rightSource != nil,
              ["+", "-", "*", "/"].contains(operation) else { return nil }
        try Task.checkCancellation()
        if case .list(let values) = left {
            if case .list(let other) = right {
                guard values.count == other.count else { return nil }
                return try grouped(values.indices.map { index in
                    try combining(operation, left: values[index], right: other[index],
                                  leftSource: leftSource?.element(index), rightSource: rightSource?.element(index))
                })
            }
            return try grouped(values.indices.map { index in
                try combining(operation, left: values[index], right: right,
                              leftSource: leftSource?.element(index), rightSource: rightSource)
            })
        }
        if case .list(let values) = right {
            return try grouped(values.indices.map { index in
                try combining(operation, left: left, right: values[index],
                              leftSource: leftSource, rightSource: rightSource?.element(index))
            })
        }
        let a = try leftSource?.form(at: []) ?? RadianForm.numeric(left)
        let b = try rightSource?.form(at: []) ?? RadianForm.numeric(right)
        guard let a, let b, let combined = try a.combining(operation, with: b), combined.usesPi else { return nil }
        return .scalar(combined)
    }
}

/// A private execution result, not a new serialized MathValue case.
struct EvaluatedMathValue {
    let value: MathValue
    let source: RadianSource?

    init(_ value: MathValue, source: RadianSource? = nil) {
        self.value = value
        self.source = source
    }

    static func list(_ values: [Self]) -> Self {
        Self(.list(values.map(\.value)), source: .grouped(values.map(\.source)))
    }
}
