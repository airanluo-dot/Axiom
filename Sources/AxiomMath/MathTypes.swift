import Foundation
import CNativeMath

public struct SourceSpan: Codable, Hashable, Sendable {
    /// UTF-8 byte offsets in the original source, half-open.
    public var start: Int
    public var end: Int
    public init(start: Int, end: Int) { self.start = start; self.end = end }
}

public enum MathError: Error, Sendable, Equatable, LocalizedError {
    case syntax(String, SourceSpan)
    case invalidNumber(String)
    case undefinedSymbol(String)
    case unknownFunction(String)
    case functionArity(String, expected: String, actual: Int)
    case divisionByZero
    case domain(String)
    case notReal(String)
    case dimensionMismatch(String)
    case unsupported(String)
    case resourceLimit(String)
    case nonConvergence(String)

    public var sourceSpan: SourceSpan? { if case .syntax(_, let span) = self { return span }; return nil }
    public var code: String {
        switch self {
        case .syntax: return "syntax_error"
        case .invalidNumber: return "invalid_number"
        case .undefinedSymbol: return "undefined_symbol"
        case .unknownFunction: return "unknown_function"
        case .functionArity: return "function_arity"
        case .divisionByZero: return "division_by_zero"
        case .domain: return "domain_error"
        case .notReal: return "non_real_result"
        case .dimensionMismatch: return "dimension_mismatch"
        case .unsupported: return "unsupported_operation"
        case .resourceLimit: return "resource_limit"
        case .nonConvergence: return "non_convergence"
        }
    }
    public var errorDescription: String? {
        switch self {
        case .syntax(let message, let span): return "\(message) (bytes \(span.start)..<\(span.end))"
        case .invalidNumber(let text): return "Invalid number: \(text)"
        case .undefinedSymbol(let name): return "Undefined variable: \(name)"
        case .unknownFunction(let name): return "Unknown function: \(name)"
        case .functionArity(let name, let expected, let actual): return "\(name) expects \(expected) argument(s), received \(actual)"
        case .divisionByZero: return "Division by zero is undefined."
        case .domain(let message), .notReal(let message), .dimensionMismatch(let message), .unsupported(let message), .resourceLimit(let message), .nonConvergence(let message): return message
        }
    }
}

public struct ComplexNumber: Codable, Hashable, Sendable, CustomStringConvertible {
    public var real: Double
    public var imaginary: Double
    public init(real: Double, imaginary: Double = 0) { self.real = real; self.imaginary = imaginary }
    public var magnitude: Double { hypot(real, imaginary) }
    public var argument: Double { atan2(imaginary, real) }
    public var conjugate: ComplexNumber { ComplexNumber(real: real, imaginary: -imaginary) }
    public var isFinite: Bool { real.isFinite && imaginary.isFinite }
    public var description: String {
        if imaginary == 0 { return String(real) }
        if real == 0 { return "\(imaginary)i" }
        return "\(real)\(imaginary < 0 ? "" : "+")\(imaginary)i"
    }
    public static prefix func - (a: ComplexNumber) -> ComplexNumber { ComplexNumber(real: -a.real, imaginary: -a.imaginary) }
    public static func + (a: ComplexNumber, b: ComplexNumber) -> ComplexNumber { ComplexNumber(real: a.real + b.real, imaginary: a.imaginary + b.imaginary) }
    public static func - (a: ComplexNumber, b: ComplexNumber) -> ComplexNumber { a + (-b) }
    public static func * (a: ComplexNumber, b: ComplexNumber) -> ComplexNumber {
        // Like the other nonthrowing floating-point primitives, invalid or
        // unrepresentable results are nonfinite. Evaluators use multiplied(by:)
        // so structured range errors and cancellation propagate unchanged.
        (try? a.multiplied(by: b)) ?? ComplexNumber(real: .nan, imaginary: .nan)
    }
    public func multiplied(by b: ComplexNumber) throws -> ComplexNumber {
        try NativeComplexArithmetic.multiply(self, b)
    }
    public func divided(by b: ComplexNumber) throws -> ComplexNumber {
        try NativeComplexArithmetic.divide(self, b)
    }
    public func exponential() -> ComplexNumber {
        NativeComplexElementary.unchecked(AXIOM_COMPLEX_ELEMENTARY_EXP, to: self)
    }
    public func logarithm() throws -> ComplexNumber {
        try NativeComplexElementary.apply(AXIOM_COMPLEX_ELEMENTARY_LOG, to: self, name: "ln")
    }
    public func power(_ exponent: ComplexNumber) throws -> ComplexNumber {
        if magnitude == 0 {
            guard exponent.imaginary == 0, exponent.real > 0 else { throw MathError.domain("Zero to a nonpositive or complex power is undefined") }
            return ComplexNumber(real: 0)
        }
        // Integral complex powers are algebraic operations. Passing them
        // through exp(n*log(z)) would create spurious imaginary components on
        // the axes (for example i^2), and would needlessly round power one.
        if exponent.imaginary == 0, let integer = Int(exactly: exponent.real),
           (-100_000...100_000).contains(integer) {
            let reciprocal: ComplexNumber
            if integer >= 0 { reciprocal = self }
            else if imaginary == 0 { reciprocal = ComplexNumber(real: 1 / real, imaginary: -imaginary) }
            else if real == 0 { reciprocal = ComplexNumber(real: real, imaginary: -1 / imaginary) }
            else { reciprocal = try ComplexNumber(real: 1).divided(by: self) }
            var factor = reciprocal, remaining = abs(integer)
            var result: ComplexNumber?
            func bounded(_ value: ComplexNumber) throws -> ComplexNumber {
                guard value.isFinite, value.real != 0 || value.imaginary != 0 else {
                    throw MathError.unsupported("Nonzero integral complex power exceeds finite binary64 range")
                }
                return value
            }
            while remaining > 0 {
                try Task.checkCancellation()
                if remaining & 1 == 1 {
                    result = try bounded(result.map { try $0.multiplied(by: factor) } ?? factor)
                }
                remaining >>= 1
                if remaining > 0 { factor = try bounded(factor.multiplied(by: factor)) }
            }
            return result ?? ComplexNumber(real: 1)
        }
        return try exponent.multiplied(by: logarithm()).exponential()
    }
    public func squareRoot() -> ComplexNumber {
        NativeComplexElementary.unchecked(AXIOM_COMPLEX_ELEMENTARY_SQRT, to: self)
    }
    public func sine() -> ComplexNumber { NativeComplexElementary.unchecked(AXIOM_COMPLEX_ELEMENTARY_SIN, to: self) }
    public func cosine() -> ComplexNumber { NativeComplexElementary.unchecked(AXIOM_COMPLEX_ELEMENTARY_COS, to: self) }
}

public indirect enum MathValue: Codable, Equatable, Sendable, CustomStringConvertible {
    case exact(Rational)
    case real(Double)
    case complex(ComplexNumber)
    case boolean(Bool)
    case list([MathValue])
    case matrix(MathMatrix)
    case point(MathPoint)
    case spatial(MathSpatialPrimitive)
    case geometry(MathGeometryObject)
    case color(MathColor)
    case tone(MathTone)
    case statisticalPlot(MathStatisticalPlot)
    case regression(MathRegressionFit)
    case regressionParameter(MathRegressionParameter)
    case distribution(MathDistribution)
    case inferenceTest(MathInferenceTest)
    case confidenceInterval(MathConfidenceInterval)

    /// Legacy approximate convenience view. Computations use projectedReal()
    /// or requireReal() so exact conversion errors and cancellation propagate.
    public var realValue: Double? {
        switch self {
        case .exact(let value): return value.doubleValue
        case .real(let value): return value
        case .complex(let value): return value.imaginary == 0 ? value.real : nil
        case .regressionParameter(let value): return value.estimate
        case .geometry(let value): return value.scalarValue
        default: return nil
        }
    }
    public var doubleValue: Double? { realValue }
    var isRealScalar: Bool {
        switch self {
        case .exact, .real, .regressionParameter: return true
        case .complex(let value): return value.imaginary == 0
        case .geometry(let value): return value.isAngle
        default: return false
        }
    }
    public var listValue: [MathValue]? { if case .list(let value) = self { return value }; return nil }
    public var matrixValue: MathMatrix? { if case .matrix(let value) = self { return value }; return nil }
    public var pointValue: MathPoint? { if case .point(let value) = self { return value }; return nil }
    public var spatialValue: MathSpatialPrimitive? { if case .spatial(let value) = self { return value }; return nil }
    public var geometryValue: MathGeometryObject? { if case .geometry(let value) = self { return value }; return nil }
    public var segmentValue: MathSegment? { if case .spatial(.segment(let value)) = self { return value }; return nil }
    public var triangleValue: MathTriangle? { if case .spatial(.triangle(let value)) = self { return value }; return nil }
    public var sphereValue: MathSphere? { if case .spatial(.sphere(let value)) = self { return value }; return nil }
    public var vectorValue: MathVector? { if case .spatial(.vector(let value)) = self { return value }; return nil }
    public var colorValue: MathColor? { if case .color(let value) = self { return value }; return nil }
    public var toneValue: MathTone? { if case .tone(let value) = self { return value }; return nil }
    public var statisticalPlotValue: MathStatisticalPlot? { if case .statisticalPlot(let value) = self { return value }; return nil }
    public var regressionValue: MathRegressionFit? { if case .regression(let value) = self { return value }; return nil }
    public var regressionParameterValue: MathRegressionParameter? { if case .regressionParameter(let value) = self { return value }; return nil }
    public var distributionValue: MathDistribution? { if case .distribution(let value) = self { return value }; return nil }
    public var inferenceTestValue: MathInferenceTest? { if case .inferenceTest(let value) = self { return value }; return nil }
    public var confidenceIntervalValue: MathConfidenceInterval? { if case .confidenceInterval(let value) = self { return value }; return nil }
    public var isExact: Bool {
        switch self {
        case .exact: return true
        case .matrix(let matrix): return matrix.isExact
        case .point(let point): return point.isExact
        case .spatial(let value): return value.isExact
        case .geometry(let value): return value.isExact
        case .list(let values): return values.allSatisfy(\.isExact)
        default: return false
        }
    }
    public var complexValue: ComplexNumber? {
        switch self {
        case .exact(let value): return ComplexNumber(real: value.doubleValue)
        case .real(let value): return ComplexNumber(real: value)
        case .complex(let value): return value
        case .regressionParameter(let value): return ComplexNumber(real: value.estimate)
        case .geometry(let value): return value.scalarValue.map { ComplexNumber(real: $0) }
        default: return nil
        }
    }
    /// One correctly rounded projection of an exact source. Non-exact values
    /// retain their representation, including signed zero and scalar metadata.
    /// IEEE overflow/underflow remain visible to the consuming operation.
    public func projectedReal() throws -> Double? {
        if case .exact(let value) = self { return try value.binary64() }
        if case .geometry(let value) = self {
            return value.isAngle ? try GeometryMath.angleMeasure(value) : nil
        }
        return realValue
    }
    public func projectedComplex() throws -> ComplexNumber? {
        if case .exact(let value) = self { return try ComplexNumber(real: value.binary64()) }
        if case .geometry = self { return try projectedReal().map { ComplexNumber(real: $0) } }
        return complexValue
    }
    public var description: String {
        switch self {
        case .exact(let value): return value.description
        case .real(let value): return String(value)
        case .complex(let value): return value.description
        case .boolean(let value): return value ? "true" : "false"
        case .list(let values): return "[" + values.map(\.description).joined(separator: ", ") + "]"
        case .matrix(let value): return value.description
        case .point(let value): return value.description
        case .spatial(let value): return value.description
        case .geometry(let value): return value.description
        case .color(let value): return value.description
        case .tone(let value): return value.description
        case .statisticalPlot(let value): return value.description
        case .regression(let value): return value.description
        case .regressionParameter(let value): return value.description
        case .distribution(let value): return value.description
        case .inferenceTest(let value): return value.description
        case .confidenceInterval(let value): return value.description
        }
    }
    public static func integer(_ value: Int64) -> MathValue { .exact(Rational(value)) }
    public func requireReal() throws -> Double {
        guard let value = try projectedReal(), value.isFinite else { throw MathError.notReal("A finite real number is required, received \(description)") }
        if binary64Underflows(projected: value) { throw MathError.resourceLimit("A nonzero exact value is below binary64 range; use high-precision arithmetic") }
        return value
    }
    func binary64Underflows(projected: Double?) -> Bool {
        if case .exact(let value) = self { return !value.isZero && projected == 0 }
        return false
    }
    public func requireList() throws -> [MathValue] {
        guard let value = listValue else { throw MathError.domain("A list is required") }
        return value
    }
    public func requireMatrix() throws -> MathMatrix {
        guard let value = matrixValue else { throw MathError.domain("A typed matrix is required; construct one with matrix([[...]])") }
        return value
    }
}

public indirect enum MathExpression: Codable, Equatable, Sendable, CustomStringConvertible {
    case number(Rational)
    case real(Double)
    case symbol(String)
    case unary(String, MathExpression)
    case binary(String, MathExpression, MathExpression)
    case call(String, [MathExpression])
    case list([MathExpression])
    case piecewise([(condition: MathExpression, value: MathExpression)], otherwise: MathExpression?)

    public var symbols: Set<String> {
        switch self {
        case .number, .real: return []
        case .symbol(let name): return [MathEngine.canonicalIdentifier(name)]
        case .unary(_, let child): return child.symbols
        case .binary(_, let left, let right): return left.symbols.union(right.symbols)
        case .call(let name, let arguments):
            if name == "builtin" {
                return arguments.dropFirst().reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
            }
            if name == "member", arguments.count >= 2 {
                return ([arguments[0]] + arguments.dropFirst(2)).reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
            }
            if name == "with" || name == "for", arguments.count >= 3, arguments.count % 2 == 1 {
                var result = arguments[0].symbols
                for index in stride(from: 1, to: arguments.count, by: 2) { if case .symbol(let variable) = arguments[index] { result.remove(MathEngine.canonicalIdentifier(variable)) } }
                for index in stride(from: 2, to: arguments.count, by: 2) { result.formUnion(arguments[index].symbols) }
                return result
            }
            if ["sum", "product", "sequence", "integral"].contains(name), arguments.count >= 4, case .symbol(let variable) = arguments[1] {
                var result = arguments[0].symbols; result.remove(MathEngine.canonicalIdentifier(variable))
                for argument in arguments.dropFirst(2) { result.formUnion(argument.symbols) }
                return result
            }
            let result = arguments.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
            return result
        case .list(let values): return values.reduce(into: Set<String>()) { $0.formUnion($1.symbols) }
        case .piecewise(let pieces, let otherwise):
            return pieces.reduce(into: otherwise?.symbols ?? []) { $0.formUnion($1.condition.symbols); $0.formUnion($1.value.symbols) }
        }
    }
    public var functionCalls: Set<String> {
        switch self {
        case .number, .real, .symbol: return []
        case .unary(_, let child): return child.functionCalls
        case .binary(_, let a, let b): return a.functionCalls.union(b.functionCalls)
        case .call(let name, let arguments): return arguments.reduce(into: Set([MathEngine.canonicalIdentifier(name)])) { $0.formUnion($1.functionCalls) }
        case .list(let values): return values.reduce(into: Set<String>()) { $0.formUnion($1.functionCalls) }
        case .piecewise(let pieces, let otherwise): return pieces.reduce(into: otherwise?.functionCalls ?? []) { $0.formUnion($1.condition.functionCalls); $0.formUnion($1.value.functionCalls) }
        }
    }
    public var description: String {
        switch self {
        case .number(let value): return value.isInteger ? value.description : "(\(value))"
        case .real(let value): return String(value)
        case .symbol(let name): return name
        case .unary("!", let value): return "(\(value))!"
        case .unary("%", let value): return "(\(value))%"
        case .unary(let operation, let value): return "\(operation)(\(value))"
        case .binary(let operation, let a, let b):
            // Unary minus binds outside exponentiation in source notation.
            // Even an atomic negative exact number therefore needs its own
            // base parentheses: (-1)^2 must not serialize as -1^2.
            let left = operation == "^" ? "(\(a))" : a.description
            return "(\(left) \(operation) \(b))"
        case .call(let name, let values):
            if name == "point", values.count == 2 || values.count == 3 { return "(" + values.map(\.description).joined(separator: ", ") + ")" }
            if name == "member", values.count >= 2, case .symbol(let member) = values[1] {
                let arguments = values.dropFirst(2).map(\.description).joined(separator: ", ")
                return "(\(values[0])).\(member)" + (values.count == 2 ? "" : "(\(arguments))")
            }
            return name + "(" + values.map(\.description).joined(separator: ", ") + ")"
        case .list(let values): return "[" + values.map(\.description).joined(separator: ", ") + "]"
        case .piecewise(let pieces, let otherwise):
            let rows = pieces.map { "\($0.condition): \($0.value)" } + (otherwise.map { [$0.description] } ?? [])
            return "{" + rows.joined(separator: ", ") + "}"
        }
    }

    // Tuples do not synthesize Codable/Equatable; use explicit stable representation.
    private enum CodingKeys: String, CodingKey { case kind, value, name, operation, arguments, left, right, branches, otherwise }
    private struct Branch: Codable { let condition: MathExpression; let value: MathExpression }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "number": self = .number(try c.decode(Rational.self, forKey: .value))
        case "real": self = .real(try c.decode(Double.self, forKey: .value))
        case "symbol": self = .symbol(try c.decode(String.self, forKey: .name))
        case "unary": self = .unary(try c.decode(String.self, forKey: .operation), try c.decode(MathExpression.self, forKey: .value))
        case "binary": self = .binary(try c.decode(String.self, forKey: .operation), try c.decode(MathExpression.self, forKey: .left), try c.decode(MathExpression.self, forKey: .right))
        case "call": self = .call(try c.decode(String.self, forKey: .name), try c.decode([MathExpression].self, forKey: .arguments))
        case "list": self = .list(try c.decode([MathExpression].self, forKey: .arguments))
        case "piecewise": self = .piecewise(try c.decode([Branch].self, forKey: .branches).map { ($0.condition, $0.value) }, otherwise: try c.decodeIfPresent(MathExpression.self, forKey: .otherwise))
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Unknown expression kind")
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .number(let value): try c.encode("number", forKey: .kind); try c.encode(value, forKey: .value)
        case .real(let value): try c.encode("real", forKey: .kind); try c.encode(value, forKey: .value)
        case .symbol(let name): try c.encode("symbol", forKey: .kind); try c.encode(name, forKey: .name)
        case .unary(let operation, let value): try c.encode("unary", forKey: .kind); try c.encode(operation, forKey: .operation); try c.encode(value, forKey: .value)
        case .binary(let operation, let left, let right): try c.encode("binary", forKey: .kind); try c.encode(operation, forKey: .operation); try c.encode(left, forKey: .left); try c.encode(right, forKey: .right)
        case .call(let name, let arguments): try c.encode("call", forKey: .kind); try c.encode(name, forKey: .name); try c.encode(arguments, forKey: .arguments)
        case .list(let arguments): try c.encode("list", forKey: .kind); try c.encode(arguments, forKey: .arguments)
        case .piecewise(let branches, let otherwise): try c.encode("piecewise", forKey: .kind); try c.encode(branches.map { Branch(condition: $0.condition, value: $0.value) }, forKey: .branches); try c.encodeIfPresent(otherwise, forKey: .otherwise)
        }
    }
    public static func == (a: MathExpression, b: MathExpression) -> Bool {
        switch (a, b) {
        case let (.number(a), .number(b)): return a == b
        case let (.real(a), .real(b)): return a == b
        case let (.symbol(a), .symbol(b)): return a == b
        case let (.unary(a, b), .unary(c, d)): return a == c && b == d
        case let (.binary(a, b, c), .binary(d, e, f)): return a == d && b == e && c == f
        case let (.call(a, b), .call(c, d)): return a == c && b == d
        case let (.list(a), .list(b)): return a == b
        case let (.piecewise(a, b), .piecewise(c, d)): return a.count == c.count && zip(a, c).allSatisfy { pair in pair.0.condition == pair.1.condition && pair.0.value == pair.1.value } && b == d
        default: return false
        }
    }
}

public struct EvaluationOptions: Codable, Sendable, Equatable {
    public enum AngleUnit: String, Codable, Sendable { case radians, degrees }
    public var angleUnit: AngleUnit
    public var maximumSteps: Int
    public var maximumRecursionDepth: Int
    public init(angleUnit: AngleUnit = .radians, maximumSteps: Int = 100_000, maximumRecursionDepth: Int = 128) {
        self.angleUnit = angleUnit; self.maximumSteps = maximumSteps; self.maximumRecursionDepth = maximumRecursionDepth
    }
}

public struct UserFunction: Codable, Sendable, Equatable {
    public var name: String
    public var parameters: [String]
    public var expression: MathExpression
    public init(name: String, parameters: [String], expression: MathExpression) { self.name = name; self.parameters = parameters; self.expression = expression }
}

public struct UserFunctionSource: Codable, Sendable, Equatable {
    public var name: String
    public var parameters: [String]
    public var expression: String
    public init(name: String, parameters: [String], expression: String) {
        self.name = name; self.parameters = parameters; self.expression = expression
    }
}
