import Foundation

enum BuiltinFunctions {
    static let scalarUnaryNames: Set<String> = ["sin", "cos", "tan", "sec", "csc", "cot", "asin", "acos", "atan", "arcsin", "arccos", "arctan", "asec", "acsc", "acot", "arcsec", "arccsc", "arccot", "sinh", "cosh", "tanh", "sech", "csch", "coth", "asinh", "acosh", "atanh", "asech", "acsch", "acoth", "arcsinh", "arccosh", "arctanh", "sqrt", "cbrt", "exp", "ln", "log10", "log2", "abs", "sign", "sgn", "floor", "ceil", "trunc", "factorial", "real", "imag", "imaginary", "conj", "arg", "degrees", "radians", "erf", "gamma", "lgamma"]
    static let scalarBinaryNames: Set<String> = ["atan2", "hypot", "mod", "remainder", "root", "nthroot", "ncr", "npr", "complex", "polar"]
    /// Broadcasting is semantic metadata, shared with component planning.
    /// Reducers and data-list functions deliberately remain `.none`.
    static func broadcastMode(_ rawName: String) -> FunctionBroadcast {
        let name = rawName.lowercased()
        if GeometryFunctions.names.contains(name) { return GeometryFunctions.broadcastMode(name) }
        if SpatialFunctions.names.contains(name) { return .all }
        if scalarUnaryNames.contains(name) || scalarBinaryNames.contains(name) || ["round", "log", "clamp", "point", "rgb", "hsv", "okhsv", "oklab", "oklch"].contains(name) { return .all }
        if name.hasPrefix("log_"), Double(name.dropFirst(4)) != nil { return .all }
        return .none
    }
    static func arity(_ name: String, _ values: [MathValue], _ range: ClosedRange<Int>) throws {
        guard range.contains(values.count) else { throw MathError.functionArity(name, expected: range.lowerBound == range.upperBound ? String(range.lowerBound) : "\(range.lowerBound)...\(range.upperBound)", actual: values.count) }
    }
    static func integer(_ value: MathValue) throws -> Int {
        if case .exact(let rational) = value, !rational.isInteger {
            throw MathError.domain("An exactly representable integer is required")
        }
        if case .exact(let rational) = value, rational.isInteger, let integer = rational.numerator.int64Value {
            guard integer >= Int64(Int.min), integer <= Int64(Int.max) else { throw MathError.resourceLimit("Integer is outside machine index range") }
            return Int(integer)
        }
        let real = try value.requireReal()
        guard real.rounded() == real, abs(real) <= 9_007_199_254_740_991 else { throw MathError.domain("An exactly representable integer is required") }
        return Int(real)
    }
    static func exactInteger(_ value: MathValue) throws -> BigInteger {
        if case .exact(let rational) = value, rational.isInteger { return rational.numerator }
        return BigInteger(Int64(try integer(value)))
    }
    static func flattened(_ values: [MathValue]) -> [MathValue] {
        values.flatMap { if case .list(let list) = $0 { return list }; return [$0] }
    }
    static func sum(_ values: [Double]) -> Double {
        var result = 0.0, correction = 0.0
        for value in values { let adjusted = value - correction; let next = result + adjusted; correction = (next - result) - adjusted; result = next }
        return result
    }
    static func numericList(_ value: MathValue) throws -> [Double] { try value.requireList().map { try $0.requireReal() } }
    /// Translation followed by independent scaling keeps the Pearson ratio
    /// finite when the original squared values would overflow or underflow.
    private static func correlation(_ x: [Double], _ y: [Double]) throws -> Double {
        func normalizedOffsets(_ values: [Double]) -> [Double] {
            let origin = values[0]
            var offsets = values.map { $0 - origin }
            if !offsets.allSatisfy(\.isFinite) {
                let inputScale = values.map(abs).max() ?? 0
                offsets = values.map { $0 / inputScale - origin / inputScale }
            }
            let scale = offsets.map(abs).max() ?? 0
            return scale == 0 ? offsets : offsets.map { $0 / scale }
        }
        let a = normalizedOffsets(x), b = normalizedOffsets(y)
        let am = sum(a) / Double(a.count), bm = sum(b) / Double(b.count)
        let da = a.map { $0 - am }, db = b.map { $0 - bm }
        let aa = sum(da.map { $0 * $0 }), bb = sum(db.map { $0 * $0 })
        guard aa > 0, bb > 0 else { throw MathError.domain("Correlation is undefined for constant data") }
        let cross = sum(zip(da, db).map { $0 * $1 })
        return max(-1, min(1, cross / sqrt(aa) / sqrt(bb)))
    }
    static func apply(_ originalName: String, _ values: [MathValue], options: EvaluationOptions, matrixBackend: MatrixBackend? = nil, geometryBackend: GeometryBackend? = nil) throws -> MathValue {
        try Task.checkCancellation()
        let name = originalName.lowercased()
        if MatrixBuiltins.names.contains(name) { return try MatrixBuiltins.apply(name, values, backend: matrixBackend) }
        if ListOperations.names.contains(name) { return try ListOperations.apply(name, values) }
        if let geometry = try GeometryFunctions.apply(name, values, options: options, backend: geometryBackend) { return geometry }
        if let spatial = try SpatialFunctions.apply(name, values, options: options) { return spatial }
        if let color = try ColorFunctions.apply(name, values) { return color }
        if name == "point" {
            try arity(name, values, 2...3)
            return try broadcastArguments(values) { .point(try MathPoint($0)) }
        }
        if name.hasPrefix("log_"), let base = Double(name.dropFirst(4)) {
            try arity(name, values, 1...1)
            return try apply("log", [values[0], .real(base)], options: options)
        }
        let scalarFunction = scalarUnaryNames.contains(name) || scalarBinaryNames.contains(name) || ["round", "log", "clamp"].contains(name)
        if scalarFunction {
            let expected = scalarUnaryNames.contains(name) ? 1...1 : (scalarBinaryNames.contains(name) ? 2...2 : (name == "clamp" ? 3...3 : 1...2))
            try arity(name, values, expected)
            if values.contains(where: { $0.listValue != nil }) {
                return try broadcastArguments(values) { try apply(originalName, $0, options: options, matrixBackend: matrixBackend) }
            }
        }
        switch name {
        case "sum", "total", "product", "mean", "count", "length", "median", "min", "max", "stdev", "stdevp", "variance", "var", "varp", "mad":
            let list = flattened(values)
            if name == "count" || name == "length" { return .integer(Int64(list.count)) }
            if name == "sum" || name == "total" || name == "product" {
                guard let first = list.first else { return .integer(name == "product" ? 1 : 0) }
                return try list.dropFirst().reduce(first) { try arithmetic(name == "product" ? "*" : "+", $0, $1, matrixBackend: matrixBackend) }
            }
            guard !list.isEmpty else { throw MathError.domain("\(name) requires at least one value") }
            // Keep the existing complex-valued mean. Real reducers share the
            // exact list arithmetic used by Statistics, without narrowing the
            // observations or an intermediate variance to binary64 first.
            if name == "mean", list.contains(where: { !$0.isRealScalar }) {
                return try arithmetic("/", apply("total", list, options: options), .integer(Int64(list.count)))
            }
            let exact = try ListStatistics.exactValues(list)
            let exactSource = list.allSatisfy { if case .exact = $0 { return true }; return false }
            func result(_ value: Rational) throws -> MathValue {
                exactSource ? .exact(value) : .real(try StatisticalRounding.required(value, name: name))
            }
            if name == "min" { return list[exact.indices.min { exact[$0] < exact[$1] }!] }
            if name == "max" { return list[exact.indices.max { exact[$0] < exact[$1] }!] }
            if name == "mean" { return try result(ListStatistics.mean(exact)) }
            if name == "median" {
                if list.count % 2 == 1 { return list[exact.indices.sorted { exact[$0] < exact[$1] }[list.count / 2]] }
                return try result(ListStatistics.quantile(exact, probability: Rational(1).divided(by: 2)))
            }
            if name == "mad" { return try result(ListStatistics.meanAbsoluteDeviation(exact)) }
            let population = name == "stdevp" || name == "varp"
            guard population || list.count >= 2 else { throw MathError.domain("Sample variance requires at least two values") }
            let moments = try ListStatistics.moments(exact)
            let variance = population ? moments.populationVariance : moments.sampleVariance!
            if name == "stdev" || name == "stdevp" {
                if exactSource, let root = try ListStatistics.exactSquareRoot(variance) { return .exact(root) }
                return .real(try StatisticalRounding.required(variance, name: name, squareRoot: true))
            }
            return try result(variance)
        case "quantile", "quartile":
            try arity(name, values, 2...2)
            let list = try values[0].requireList(), exact = try ListStatistics.exactValues(list)
            var probability = try ListStatistics.exactValues([values[1]])[0]
            if name == "quartile" { probability = try probability.divided(by: 4) }
            let value = try ListStatistics.quantile(exact, probability: probability)
            if case .exact = values[1], list.allSatisfy({ if case .exact = $0 { return true }; return false }) { return .exact(value) }
            return .real(try StatisticalRounding.required(value, name: name))
        case "cov", "covp", "corr":
            try arity(name, values, 2...2); let x = try numericList(values[0]), y = try numericList(values[1])
            guard x.count == y.count, x.count >= (name == "covp" ? 1 : 2) else { throw MathError.dimensionMismatch("Paired data must have equal lengths and sufficient observations") }
            if name == "corr" { return .real(try correlation(x, y)) }
            let mx = sum(x) / Double(x.count), my = sum(y) / Double(y.count)
            let cross = sum(zip(x, y).map { ($0 - mx) * ($1 - my) })
            return .real(cross / Double(x.count - (name == "covp" ? 0 : 1)))
        case "join": return .list(flattened(values))
        case "sort", "reverse", "unique":
            try arity(name, values, name == "sort" ? 1...2 : 1...1)
            let list = try values[0].requireList()
            if name == "reverse" { return .list(Array(list.reversed())) }
            if name == "unique" {
                var result: [MathValue] = []
                for value in list { if !result.contains(value) { result.append(value) } }
                return .list(result)
            }
            // Preserve exact keys and the actual stored bits of finite real
            // keys. Narrowing first can turn distinct rationals into a tie.
            let keys = try ListStatistics.exactValues(values.count == 2 ? values[1].requireList() : list)
            guard keys.count == list.count else { throw MathError.dimensionMismatch("Sort keys must match the list length") }
            let order = try list.indices.sorted { left, right in
                try Task.checkCancellation()
                return keys[left] == keys[right] ? left < right : keys[left] < keys[right]
            }
            return .list(order.map { list[$0] })
        case "at":
            try arity(name, values, 2...2); let list = try values[0].requireList()
            if case .list(let indices) = values[1] {
                if indices.allSatisfy({ if case .boolean = $0 { return true }; return false }) {
                    guard indices.count == list.count else { throw MathError.dimensionMismatch("List filter must match the list length") }
                    return .list(try zip(list, indices).filter { try truth($0.1) }.map(\.0))
                }
                return .list(try indices.map { try apply("at", [values[0], $0], options: options) })
            }
            let index = try integer(values[1]); guard index >= 1, index <= list.count else { throw MathError.domain("List indices start at 1 and must not exceed the list length") }
            return list[index - 1]
        case "gcd", "lcm":
            let items = flattened(values); guard !items.isEmpty else { throw MathError.domain("\(name) requires integers") }
            let integers = try items.map(exactInteger)
            var result = name == "gcd" ? BigInteger.zero : BigInteger.one
            for (index, integer) in integers.enumerated() {
                if index & 255 == 0 { try Task.checkCancellation() }
                if name == "gcd" { result = BigInteger.gcd(result, integer) }
                else if result.isZero || integer.isZero { result = .zero }
                else { result = try (result.magnitude * integer.magnitude).quotientAndRemainder(dividingBy: BigInteger.gcd(result, integer)).quotient }
            }
            return .exact(Rational(result))
        case "factorial":
            try arity(name, values, 1...1)
            let numeric = try values[0].requireReal()
            if case .exact(let rational) = values[0], !rational.isInteger {
                return try checked(.real(tgamma(numeric + 1)))
            }
            if numeric.rounded() != numeric { return try checked(.real(tgamma(numeric + 1))) }
            let n = try integer(values[0])
            guard (0...10_000).contains(n) else { throw MathError.domain("Integer factorial requires n in 0...10000") }
            var result = BigInteger.one
            if n >= 2 { for index in 2...n { if index & 255 == 0 { try Task.checkCancellation() }; result = result * BigInteger(Int64(index)) } }
            return .exact(Rational(result))
        case "ncr", "npr":
            try arity(name, values, 2...2); let n = try integer(values[0]), r = try integer(values[1])
            guard n >= 0, r >= 0, n <= 100_000 else { throw MathError.domain("Combinatorics requires nonnegative integers with n <= 100000") }
            if r > n { return .integer(0) }
            let count = name == "ncr" ? min(r, n - r) : r
            var result = BigInteger.one
            if count > 0 {
                for index in 1...count {
                    if index & 127 == 0 { try Task.checkCancellation() }
                    result = result * BigInteger(Int64(n - index + 1))
                    if name == "ncr" { result = try result.quotientAndRemainder(dividingBy: BigInteger(Int64(index))).quotient }
                    guard result.decimalDigitCount <= 100_000 else { throw MathError.resourceLimit("Combinatoric result exceeds 100000 digits") }
                }
            }
            return .exact(Rational(result))
        case "complex": try arity(name, values, 2...2); return .complex(ComplexNumber(real: try values[0].requireReal(), imaginary: try values[1].requireReal()))
        case "polar":
            try arity(name, values, 2...2); let radius = try values[0].requireReal(), angle = try values[1].requireReal() * (options.angleUnit == .degrees ? .pi / 180 : 1)
            return .complex(ComplexNumber(real: radius * cos(angle), imaginary: radius * sin(angle)))
        case "root", "nthroot":
            try arity(name, values, 2...2); let x = try values[0].requireReal(), n = try values[1].requireReal()
            guard n != 0 else { throw MathError.domain("Zeroth root is undefined") }
            let oddIntegerDegree: Bool
            if case .exact(let degree) = values[1] {
                if degree.isInteger {
                    let parity = try degree.numerator.quotientAndRemainder(dividingBy: BigInteger(2))
                    oddIntegerDegree = !parity.remainder.isZero
                } else { oddIntegerDegree = false }
            } else {
                oddIntegerDegree = n.rounded() == n && abs(n.truncatingRemainder(dividingBy: 2)) == 1
            }
            if x < 0, oddIntegerDegree { return .real(-pow(-x, 1 / n)) }
            if case .exact(let degree) = values[1] {
                return try arithmetic("^", values[0], .exact(Rational(1).divided(by: degree)))
            }
            return try arithmetic("^", values[0], .real(1 / n))
        case "log":
            try arity(name, values, 1...2)
            if values.count == 2, case .exact(let base) = values[1], base <= 0 || base == 1 {
                throw MathError.domain("Logarithm base must be positive and unequal to 1")
            }
            let denominator: Double
            if values.count == 2, case .exact(let exactBase) = values[1] {
                denominator = try exactBase.elementaryBinary64("log")
                guard denominator != 0 else { throw MathError.resourceLimit("The nonzero exact logarithm of the base is below binary64 range") }
            } else {
                let base = values.count == 2 ? try values[1].requireReal() : 10
                guard base > 0, base != 1 else { throw MathError.domain("Logarithm base must be positive and unequal to 1") }
                denominator = log(base)
            }
            return try arithmetic("/", apply("ln", [values[0]], options: options), .real(denominator))
        case "atan2", "hypot", "mod", "remainder":
            try arity(name, values, 2...2)
            if name == "mod" || name == "remainder", case .exact(let x) = values[0], case .exact(let y) = values[1] {
                guard !y.isZero else { throw MathError.divisionByZero }
                if x.isInteger, y.isInteger {
                    var remainder = try x.numerator.quotientAndRemainder(dividingBy: y.numerator).remainder
                    if name == "mod", !remainder.isZero, remainder.isNegative != y.numerator.isNegative { remainder = remainder + y.numerator }
                    return .exact(Rational(remainder))
                }
                let ratio = try x.divided(by: y)
                let division = try ratio.numerator.quotientAndRemainder(dividingBy: ratio.denominator)
                var quotient = division.quotient
                if name == "mod", ratio.numerator.isNegative, !division.remainder.isZero { quotient = quotient - .one }
                return try checked(.exact(x - y * Rational(quotient)))
            }
            let a = try values[0].requireReal(), b = try values[1].requireReal()
            switch name {
            case "atan2": guard a != 0 || b != 0 else { throw MathError.domain("atan2(0,0) is undefined") }; return .real(atan2(a, b) * (options.angleUnit == .degrees ? 180 / .pi : 1))
            case "hypot": return .real(hypot(a, b))
            default:
                guard b != 0 else { throw MathError.divisionByZero }
                var remainder = a.truncatingRemainder(dividingBy: b)
                if name == "mod", remainder != 0, (remainder < 0) != (b < 0) { remainder += b }
                return .real(remainder)
            }
        case "round":
            try arity(name, values, 1...2); let places = values.count == 2 ? try integer(values[1]) : 0
            if case .exact(let value) = values[0] { return try checked(.exact(value.rounded(places: places))) }
            guard (-300...300).contains(places) else { throw MathError.domain("Binary64 round digits must be in -300...300") }
            let value = try values[0].requireReal(), factor = pow(10, Double(abs(places)))
            if places >= 0 {
                let scaled = value * factor
                if !scaled.isFinite { return .real(value) }
                return try checked(.real(scaled.rounded() / factor))
            }
            return try checked(.real((value / factor).rounded() * factor))
        case "clamp":
            try arity(name, values, 3...3); let x = try values[0].requireReal(), a = try values[1].requireReal(), b = try values[2].requireReal()
            guard a <= b else { throw MathError.domain("Clamp lower bound exceeds upper bound") }; return .real(max(a, min(b, x)))
        default: break
        }

        guard scalarUnaryNames.contains(name) else { throw MathError.unknownFunction(originalName) }
        try arity(name, values, 1...1)
        let value = values[0]
        if case .exact(let rational) = value {
            let magnitude = rational < 0 ? -rational : rational
            switch name {
            case "asin", "arcsin", "acos", "arccos":
                guard magnitude <= 1 else { throw MathError.domain("\(name) requires a real argument in [-1,1]") }
            case "acosh", "arccosh":
                guard rational >= 1 else { throw MathError.domain("\(name) requires a real argument at least 1") }
            case "atanh", "arctanh":
                guard magnitude < 1 else { throw MathError.domain("\(name) requires a real argument strictly between -1 and 1") }
            case "asec", "arcsec", "acsc", "arccsc":
                guard magnitude >= 1 else { throw MathError.domain("\(name) requires an argument with absolute value at least 1") }
            case "asech":
                guard rational > 0, rational <= 1 else { throw MathError.domain("asech requires a real argument in (0,1]") }
            case "acoth":
                guard magnitude > 1 else { throw MathError.domain("acoth requires an argument with absolute value greater than 1") }
            default: break
            }
            let inverseOperation: String?
            switch name {
            case "asin", "arcsin", "acsc", "arccsc": inverseOperation = "asin"
            case "acos", "arccos", "asec", "arcsec": inverseOperation = "acos"
            case "acosh", "arccosh", "asech": inverseOperation = "acosh"
            case "atanh", "arctanh", "acoth": inverseOperation = "atanh"
            default: inverseOperation = nil
            }
            if let operation = inverseOperation {
                let reciprocal = ["asec", "arcsec", "acsc", "arccsc", "asech", "acoth"].contains(name)
                let argument = try reciprocal ? Rational(1).divided(by: rational) : rational
                let result = try argument.elementaryBinary64(operation,
                    degrees: options.angleUnit == .degrees && (operation == "asin" || operation == "acos"))
                let isZero = operation == "asin" || operation == "atanh" ? argument.isZero : argument == 1
                guard result.isFinite, result != 0 || isZero else {
                    throw MathError.resourceLimit("The nonzero exact \(name) result is outside binary64 range; use high-precision arithmetic")
                }
                return .real(result)
            }
            if name == "abs" { return .exact(rational.numerator.isNegative ? -rational : rational) }
            if name == "sign" || name == "sgn" { return .integer(rational.isZero ? 0 : (rational.numerator.isNegative ? -1 : 1)) }
            if name == "arg" {
                guard !rational.isZero else { throw MathError.domain("arg(0) is undefined") }
                return .real(rational.numerator.isNegative ? (options.angleUnit == .degrees ? 180 : .pi) : 0)
            }
            if ["floor", "ceil", "trunc"].contains(name) {
                let division = try rational.numerator.quotientAndRemainder(dividingBy: rational.denominator)
                var integer = division.quotient
                if !division.remainder.isZero {
                    if name == "floor" && rational.numerator.isNegative { integer = integer - .one }
                    if name == "ceil" && !rational.numerator.isNegative { integer = integer + .one }
                }
                return .exact(Rational(integer))
            }
            if ["ln", "log10", "log2"].contains(name) {
                guard !rational.isZero else { throw MathError.domain("Logarithm of zero is undefined") }
                let baseLog = name == "log10" ? log(10.0) : (name == "log2" ? log(2.0) : 1)
                let result = try magnitude.elementaryBinary64(name == "ln" ? "log" : name)
                guard result.isFinite, result != 0 || magnitude == 1 else {
                    throw MathError.resourceLimit("The nonzero exact logarithm is outside binary64 range; use high-precision arithmetic")
                }
                if rational.numerator.isNegative {
                    return .complex(ComplexNumber(real: result, imaginary: .pi / baseLog))
                }
                return .real(result)
            }
        }
        if ["real", "imag", "imaginary", "conj", "arg", "abs"].contains(name) {
            guard let complex = try value.projectedComplex() else { throw MathError.domain("\(name) requires a numeric value") }
            switch name {
            case "real": if case .exact = value { return value }; return .real(complex.real)
            case "imag", "imaginary": return .real(complex.imaginary)
            case "conj":
                if case .complex = value { return .complex(complex.conjugate) }
                return value
            case "arg": guard complex.magnitude > 0 else { throw MathError.domain("arg(0) is undefined") }; return .real(complex.argument * (options.angleUnit == .degrees ? 180 / .pi : 1))
            default: if case .exact(let rational) = value { return .exact(rational.numerator.isNegative ? -rational : rational) }; return .real(complex.magnitude)
            }
        }
        // Explicit complex inputs retain both components, including signed
        // zero. The ordinary real and exact-root/logarithm contracts below
        // are unchanged; all complex elementary dispatch uses one C99 bridge.
        if case .complex(let complex) = value,
           let result = try NativeComplexElementary.applyIfSupported(name, to: complex, angleMode: options.angleUnit) {
            return .complex(result)
        }
        if name == "sqrt" {
            if case .exact(let rational) = value {
                if rational.numerator.isNegative { return .complex(ComplexNumber(real: 0, imaginary: try (-rational).squareRootApproximation())) }
                let n = try rational.numerator.squareRoot(), d = try rational.denominator.squareRoot()
                if n.remainder.isZero && d.remainder.isZero { return .exact(try Rational(n.root, d.root)) }
                return .real(try rational.squareRootApproximation())
            }
            if case .real(let real) = value, real >= 0 { return .real(sqrt(real)) }
            guard let complex = try value.projectedComplex() else { throw MathError.domain("sqrt requires a number") }
            let result = complex.squareRoot()
            return result.imaginary == 0 ? .real(result.real) : .complex(result)
        }
        if name == "ln", let complex = try value.projectedComplex() {
            let result = try complex.logarithm(); return result.imaginary == 0 ? .real(result.real) : .complex(result)
        }
        // An explicitly complex input retains its principal branch, including
        // signed zero on a cut. Ordinary real inputs keep the real-domain path.
        // Hyperbolic arguments/results do not use the trigonometric angle unit.
        if case .complex(let complex) = value,
           let result = try NativeComplexHyperbolic.applyIfSupported(name, to: complex) {
            return .complex(result)
        }
        let x = try value.requireReal(), angle = x * (options.angleUnit == .degrees ? .pi / 180 : 1)
        let outputAngle = options.angleUnit == .degrees ? 180 / Double.pi : 1
        let result: Double
        switch name {
        case "sin": result = sin(angle)
        case "cos": result = cos(angle)
        case "tan": guard abs(cos(angle)) > 4 * Double.ulpOfOne else { throw MathError.domain("Tangent is undefined at an odd multiple of π/2") }; result = tan(angle)
        case "sec": guard abs(cos(angle)) > 4 * Double.ulpOfOne else { throw MathError.divisionByZero }; result = 1 / cos(angle)
        case "csc": guard abs(sin(angle)) > 4 * Double.ulpOfOne else { throw MathError.divisionByZero }; result = 1 / sin(angle)
        case "cot": guard abs(sin(angle)) > 4 * Double.ulpOfOne else { throw MathError.divisionByZero }; result = cos(angle) / sin(angle)
        case "asin", "arcsin": result = asin(x) * outputAngle
        case "acos", "arccos": result = acos(x) * outputAngle
        case "atan", "arctan": result = atan(x) * outputAngle
        case "asec", "arcsec": guard abs(x) >= 1 else { throw MathError.domain("arcsec requires |x| >= 1") }; result = acos(1 / x) * outputAngle
        case "acsc", "arccsc": guard abs(x) >= 1 else { throw MathError.domain("arccsc requires |x| >= 1") }; result = asin(1 / x) * outputAngle
        case "acot", "arccot": result = atan2(1, x) * outputAngle
        case "sinh": result = sinh(x)
        case "cosh": result = cosh(x)
        case "tanh": result = tanh(x)
        case "sech": result = 1 / cosh(x)
        case "csch": guard x != 0 else { throw MathError.divisionByZero }; result = 1 / sinh(x)
        case "coth": guard x != 0 else { throw MathError.divisionByZero }; result = 1 / tanh(x)
        case "asinh", "arcsinh": result = asinh(x)
        case "acosh", "arccosh": result = acosh(x)
        case "atanh", "arctanh": result = atanh(x)
        case "asech": result = acosh(1 / x)
        case "acsch": guard x != 0 else { throw MathError.divisionByZero }; result = asinh(1 / x)
        case "acoth": result = atanh(1 / x)
        case "exp": result = exp(x)
        case "log10": result = log10(x)
        case "log2": result = log2(x)
        case "cbrt": result = cbrt(x)
        case "sign", "sgn": return .integer(x == 0 ? 0 : (x < 0 ? -1 : 1))
        case "floor", "ceil", "trunc":
            if case .exact(let rational) = value {
                let division = try rational.numerator.quotientAndRemainder(dividingBy: rational.denominator)
                var integer = division.quotient
                if !division.remainder.isZero {
                    if name == "floor" && rational.numerator.isNegative { integer = integer - .one }
                    if name == "ceil" && !rational.numerator.isNegative { integer = integer + .one }
                }
                return .exact(Rational(integer))
            }
            result = name == "floor" ? floor(x) : (name == "ceil" ? ceil(x) : x.rounded(.towardZero))
        case "degrees": result = x * 180 / .pi
        case "radians": result = x * .pi / 180
        case "erf": result = erf(x)
        case "gamma": result = tgamma(x)
        case "lgamma": result = lgamma(x)
        default: throw MathError.unknownFunction(originalName)
        }
        return try checked(.real(result))
    }
}
