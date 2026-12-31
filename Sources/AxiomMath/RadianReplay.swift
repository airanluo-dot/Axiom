import Foundation

/// A closed expression for a result that may later be assigned by an action.
/// No variable names, calls to user functions, random sources or lazy branches
/// can enter this tree. Keep the executed order: a projected value can differ
/// from the correctly rounded value of the simplified qπ + r.
struct RadianReplay: Sendable {
    private indirect enum Term: Sendable {
        case constant(String)
        case exact(Rational)
        case real(Double)
        case negative(Term)
        case binary(String, Term, Term)
        case reduction(String, [Term])
    }
    private let term: Term
    private let height: Int
    private let count: Int

    private init(_ term: Term, height: Int = 1, count: Int = 1) {
        self.term = term
        self.height = height
        self.count = count
    }
    static func constant(_ name: String) -> Self { Self(.constant(name)) }
    static func exact(_ number: Rational) -> Self { Self(.exact(number)) }
    static func real(_ number: Double) -> Self { Self(.real(number)) }

    /// Bound the tree independently of expression evaluation. Going over the
    /// limit prevents publication as editable source, not ordinary evaluation.
    func negative() -> Self? {
        guard height < 96, count < 100_000 else { return nil }
        return Self(.negative(term), height: height + 1, count: count + 1)
    }

    func combined(_ operation: String, with other: Self?) -> Self? {
        guard let other, max(height, other.height) < 96, count + other.count < 100_000 else { return nil }
        return Self(.binary(operation, term, other.term), height: max(height, other.height) + 1, count: count + other.count + 1)
    }

    static func reduction(_ name: String, _ members: [Self?]) -> Self? {
        var height = 0, count = 1
        var terms: [Term] = []
        for member in members {
            guard let member, member.height <= 94, member.count <= 100_000 - count else { return nil }
            count += member.count
            height = max(height, member.height)
            terms.append(member.term)
        }
        return Self(.reduction(name, terms), height: height + 2, count: count)
    }

    func source(maximumBytes: Int) throws -> String {
        var remaining = maximumBytes, result = ""
        func append(_ text: String) throws {
            guard text.utf8.count <= remaining else {
                throw MathError.resourceLimit("An assigned value exceeds the one-megabyte editable-expression limit")
            }
            remaining -= text.utf8.count
            result += text
        }
        func emit(_ term: Term) throws {
            try Task.checkCancellation()
            switch term {
            case .constant(let name): try append("builtin(\(name))")
            case .exact(let value): try append("(\(value))")
            case .real(let value):
                let literal = "builtin(real,builtin(complex,\(abs(value)),0))"
                try append(value.sign == .minus ? "(-\(literal))" : literal)
            case .negative(let input):
                try append("(-")
                try emit(input)
                try append(")")
            case .binary(let op, let left, let right):
                try append("(")
                try emit(left)
                try append(op)
                try emit(right)
                try append(")")
            case .reduction(let name, let terms):
                try append("builtin(\(name),[")
                for (index, item) in terms.enumerated() {
                    if index > 0 { try append(",") }
                    try emit(item)
                }
                try append("])")
            }
        }
        try emit(term)
        return result
    }
}

/// A call-state key compares values and mathematical origin, independently
/// of whether two proven turns were produced by the same sequence of steps.
package indirect enum EvaluationOrigin: Encodable, Equatable, Sendable {
    case scalar(multiple: Rational, offset: Rational, usesPi: Bool)
    case list([EvaluationOrigin?])
}

extension RadianSource {
    var origin: EvaluationOrigin {
        switch self {
        case .scalar(let form):
            return .scalar(multiple: form.multiple, offset: form.offset, usesPi: form.usesPi)
        case .list(let children):
            return .list(children.map { $0?.origin })
        }
    }
}

extension EvaluatedMathValue {
    package var origin: EvaluationOrigin? { source?.origin }
    package var hasSource: Bool { source != nil }

    package func members() throws -> [Self] {
        try value.requireList().enumerated().map { index, member in
            try Task.checkCancellation()
            return Self(member, source: source?.element(index))
        }
    }

    package func scalarSource(maximumBytes: Int) throws -> String? {
        guard case .scalar(let form) = source else { return nil }
        // Prefer a compact normal form when it has the *same* binary64
        // projection. Repeated assignments such as a -> -a then stay small.
        // A cancellation which changed that projection must keep its order.
        if form.usesPi, case .real(let projected) = value,
           let term = try? arithmetic("*", .real(.pi), .exact(form.multiple)),
           let candidate = try? (form.offset.isZero ? term : arithmetic("+", term, .exact(form.offset))),
           case .real(let number) = candidate, number.bitPattern == projected.bitPattern {
            var normal = RadianReplay.constant("pi")
            if form.multiple != 1, let product = normal.combined("*", with: .exact(form.multiple)) {
                normal = product
            }
            if !form.offset.isZero, let sum = normal.combined("+", with: .exact(form.offset)) {
                normal = sum
            }
            return try normal.source(maximumBytes: maximumBytes)
        }
        guard let replay = form.replay else {
            throw MathError.resourceLimit("The executed angle expression exceeds the editable action's structural budget")
        }
        return try replay.source(maximumBytes: maximumBytes)
    }
}
