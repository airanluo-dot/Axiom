import Foundation

extension MathEngine {
    public mutating func registerRegressionBackend(_ backend: @escaping RegressionBackend) { regressionBackend = backend }

    public func regressionParameterNames(_ source: String, reservedSymbols: Set<String> = []) throws -> [String] {
        try regressionParameterNames(parse(source), reservedSymbols: reservedSymbols)
    }
    public func regressionParameterNames(_ expression: MathExpression, reservedSymbols: Set<String> = []) throws -> [String] {
        guard case .binary("~", _, let model) = expression else { throw MathError.domain("A regression requires observed ~ model") }
        let reserved = Set(reservedSymbols.map(Self.canonicalIdentifier))
        let bound = Set(Self.canonicalBindings(constants).keys).union(Self.builtinConstantNames).union(reserved)
        return try regressionReferencedSymbols(model).subtracting(bound).sorted()
    }
    /// Includes free globals of user functions, respecting their own formal
    /// parameters. A callee's global is never hidden by a caller's local name.
    public func regressionDependencies(_ expression: MathExpression, parameters: [String]) throws -> Set<String> {
        try regressionReferencedSymbols(expression).subtracting(parameters.map(Self.canonicalIdentifier))
    }
    /// These calls are dispatched as syntax before native/user functions. Input
    /// adapters use the same boundary when preparing reachable declarations.
    package static func dependencySpecialCall(_ name: String, count: Int) -> Bool {
        if ["builtin", "onDomain", "with", "for", "if", "derivative", "integral", "member", "point"].contains(name) { return true }
        return ["sum", "product", "sequence"].contains(name) && (count == 4 || count == 5)
    }
    func regressionReferencedSymbols(_ expression: MathExpression) throws -> Set<String> {
        var visitedFunctions = Set<String>(), remaining = 100_000
        func visit(_ expression: MathExpression, locals: Set<String>, globals: Set<String>) throws -> Set<String> {
            remaining -= 1
            if remaining & 255 == 0 { try Task.checkCancellation() }
            guard remaining > 0 else { throw MathError.resourceLimit("Regression dependencies exceed 100000 expression nodes") }
            switch expression {
            case .number, .real: return []
            case .symbol(let name):
                let canonical = Self.canonicalIdentifier(name)
                return locals.contains(canonical) ? [] : [canonical]
            case .unary(_, let value): return try visit(value, locals: locals, globals: globals)
            case .binary(_, let left, let right):
                return try visit(left, locals: locals, globals: globals).union(visit(right, locals: locals, globals: globals))
            case .list(let values):
                var result = Set<String>()
                for value in values { result.formUnion(try visit(value, locals: locals, globals: globals)) }
                return result
            case .piecewise(let branches, let otherwise):
                var result = Set<String>()
                for branch in branches {
                    result.formUnion(try visit(branch.condition, locals: locals, globals: globals))
                    result.formUnion(try visit(branch.value, locals: locals, globals: globals))
                }
                if let otherwise { result.formUnion(try visit(otherwise, locals: locals, globals: globals)) }
                return result
            case .call(let rawName, let arguments):
                let name = Self.canonicalIdentifier(rawName)
                var result = Set<String>()
                if ["with", "for"].contains(name), arguments.count >= 3, arguments.count % 2 == 1 {
                    var bound = Set<String>()
                    for index in stride(from: 1, to: arguments.count, by: 2) {
                        if case .symbol(let variable) = arguments[index] { bound.insert(Self.canonicalIdentifier(variable)) }
                        result.formUnion(try visit(arguments[index + 1], locals: locals, globals: globals))
                    }
                    result.formUnion(try visit(arguments[0], locals: locals.union(bound), globals: name == "with" ? globals.union(bound) : globals))
                    return result
                }
                let indexedCall = ["sum", "product", "sequence"].contains(name) && (arguments.count == 4 || arguments.count == 5)
                    || name == "integral" && arguments.count == 4
                if indexedCall, case .symbol(let variable) = arguments[1] {
                    for argument in arguments.dropFirst(2) { result.formUnion(try visit(argument, locals: locals, globals: globals)) }
                    result.formUnion(try visit(arguments[0], locals: locals.union([Self.canonicalIdentifier(variable)]), globals: globals))
                    return result
                }
                if name == "derivative", arguments.count == 2 || arguments.count == 3, case .symbol(let variable) = arguments[1] {
                    let bound = arguments.count == 3 ? locals.union([Self.canonicalIdentifier(variable)]) : locals
                    result.formUnion(try visit(arguments[0], locals: bound, globals: globals))
                    if arguments.count == 3 { result.formUnion(try visit(arguments[2], locals: locals, globals: globals)) }
                    return result
                }
                let children: [MathExpression]
                if name == "builtin" { children = Array(arguments.dropFirst()) }
                else if name == "member", arguments.count >= 2 { children = [arguments[0]] + arguments.dropFirst(2) }
                else { children = arguments }
                for argument in children { result.formUnion(try visit(argument, locals: locals, globals: globals)) }
                guard !Self.dependencySpecialCall(name, count: arguments.count), nativeFunctions[name] == nil else { return result }
                let function = userFunctions[name] ?? primeReference(name).flatMap { userFunctions[$0.name] }
                if let function {
                    let key = function.name + "\u{1F}" + globals.sorted().joined(separator: "\u{1F}")
                    if visitedFunctions.insert(key).inserted {
                        result.formUnion(try visit(function.expression, locals: Set(function.parameters).union(globals), globals: globals))
                    }
                }
                return result
            }
        }
        return try visit(expression, locals: [], globals: [])
    }

    public func regression(_ source: String, parameters: [String]? = nil, initial: [String: Double] = [:],
                           reservedSymbols: Set<String> = [], maximumIterations: Int = 200, tolerance: Double = 1e-9) throws -> MathRegressionFit {
        try prepareRegression(parse(source), source: source, bindings: [:], parameters: parameters, initial: initial,
                              reservedSymbols: reservedSymbols, maximumIterations: maximumIterations, tolerance: tolerance)
    }
    public func regression(_ expression: MathExpression, bindings: [String: MathValue] = [:], parameters: [String]? = nil,
                           initial: [String: Double] = [:], reservedSymbols: Set<String> = [], maximumIterations: Int = 200,
                           tolerance: Double = 1e-9) throws -> MathRegressionFit {
        try prepareRegression(expression, source: expression.description, bindings: bindings, parameters: parameters, initial: initial,
                              reservedSymbols: reservedSymbols, maximumIterations: maximumIterations, tolerance: tolerance)
    }
    private func prepareRegression(_ expression: MathExpression, source: String, bindings: [String: MathValue], parameters: [String]?,
                                   initial: [String: Double], reservedSymbols: Set<String>, maximumIterations: Int, tolerance: Double) throws -> MathRegressionFit {
        try Task.checkCancellation()
        guard case .binary("~", let observation, let model) = expression else { throw MathError.domain("A regression requires observed ~ model") }
        var snapshot = self
        for (name, value) in Self.canonicalBindings(bindings) {
            snapshot.setVariable(name: name, value: value)
        }
        try snapshot.validateRegressionGraph([observation, model])
        let names = try parameters.map { try $0.map(Self.validatedIdentifier) }
            ?? snapshot.regressionParameterNames(expression, reservedSymbols: reservedSymbols)
        guard !names.isEmpty else { throw MathError.domain("The regression has no free parameters; explicitly select parameters or remove their fixed definitions") }
        guard Set(names).count == names.count, names.count <= 64 else { throw MathError.domain("Regression parameters must be unique, with at most 64 names") }
        for name in names {
            if let value = snapshot.constants[name], !value.isRealScalar { throw MathError.domain("A regression parameter cannot overwrite a structured data value: \(name)") }
        }
        guard try snapshot.regressionReferencedSymbols(observation).isDisjoint(with: names) else {
            throw MathError.domain("Observed data must be independent of the parameters being fitted")
        }
        let values = try snapshot.evaluate(observation).requireList()
        let observed = try values.map { try $0.requireReal() }
        guard observed.count >= names.count else { throw MathError.dimensionMismatch("The regression is underdetermined: fewer observations than free parameters") }
        var guesses: [String: Double] = [:]
        for (rawName, value) in initial {
            let name = try Self.validatedIdentifier(rawName)
            guard names.contains(name), guesses[name] == nil, value.isFinite else { throw MathError.domain("Initial regression guesses must be finite and name distinct fitting parameters") }
            guesses[name] = value
        }
        let initialValues = names.map { guesses[$0] ?? 1 }
        let fixedEngine = snapshot, parameterNames = names, count = observed.count
        let predictor: RegressionPredictor = { coefficients in
            try Task.checkCancellation()
            guard coefficients.count == parameterNames.count, coefficients.allSatisfy(\.isFinite) else { throw MathError.dimensionMismatch("A regression prediction requires one finite value per parameter") }
            var supplied: [String: MathValue] = [:]
            for (name, value) in zip(parameterNames, coefficients) { supplied[name] = .real(value) }
            return try RegressionExpressions.vector(fixedEngine.evaluate(model, bindings: supplied), count: count)
        }
        var decomposition = RegressionAffineDecomposer(engine: snapshot, parameters: Set(names))
        let affine = try decomposition.form(model)
        let design: [[Double]]?, offset: [Double]?
        if let affine {
            // Keep eager user-function argument domains even if the body does
            // not use an argument and its affine decomposition drops it.
            _ = try predictor(initialValues)
            guard observed.count <= 100_000, observed.count * names.count <= 1_000_000 else { throw MathError.resourceLimit("Regression design exceeds one million cells") }
            offset = try RegressionExpressions.vector(snapshot.evaluate(affine.offset), count: count)
            var columns: [[Double]] = []
            for name in names {
                try Task.checkCancellation()
                if let coefficient = affine.coefficients[name] { columns.append(try RegressionExpressions.vector(snapshot.evaluate(coefficient), count: count)) }
                else { columns.append(Array(repeating: 0, count: count)) }
            }
            design = (0..<count).map { row in columns.map { $0[row] } }
        } else { design = nil; offset = nil }
        let specification = try MathRegressionSpecification(source: source, parameterNames: names, observed: observed,
            design: design, offset: offset, initial: initialValues, maximumIterations: maximumIterations, tolerance: tolerance)
        guard let regressionBackend else { throw MathError.unsupported("Regression expressions require an installed numerical regression backend") }
        let result = try regressionBackend(specification, predictor)
        guard result.specification == specification else { throw MathError.domain("The regression backend returned a fit for a different problem") }
        return result
    }

    /// Sampling should be materialized in a data definition before fitting.
    /// Its seed can otherwise change when a user-function parameter changes,
    /// so even a reproducible simulation is not a fixed regression design.
    private func validateRegressionGraph(_ roots: [MathExpression]) throws {
        var pending = roots, visitedFunctions = Set<String>(), remaining = 100_000
        while let expression = pending.popLast() {
            remaining -= 1
            if remaining & 255 == 0 { try Task.checkCancellation() }
            guard remaining > 0 else { throw MathError.resourceLimit("Regression validation exceeds 100000 expression nodes") }
            switch expression {
            case .number, .real, .symbol: break
            case .unary(_, let child): pending.append(child)
            case .binary(let operation, let left, let right):
                guard operation != "~" else { throw MathError.unsupported("A regression model cannot contain another regression relation") }
                pending += [left, right]
            case .list(let values): pending += values
            case .piecewise(let pieces, let otherwise):
                for piece in pieces { pending += [piece.condition, piece.value] }
                if let otherwise { pending.append(otherwise) }
            case .call(let name, let arguments):
                let sampling: Bool
                if name == "member", arguments.count >= 2, case .symbol(let property) = arguments[1] {
                    sampling = ["random", "shuffle"].contains(property.lowercased())
                } else {
                    sampling = nativeFunctions[name] == nil && userFunctions[name] == nil && ["random", "shuffle"].contains(name.lowercased())
                }
                guard !sampling else { throw MathError.unsupported("Bind random samples or shuffled data to a fixed list before fitting a regression") }
                pending += arguments
                if visitedFunctions.insert(name).inserted, nativeFunctions[name] == nil, let function = userFunctions[name] {
                    pending.append(function.expression)
                }
            }
        }
    }
}

enum RegressionExpressions {
    static func vector(_ value: MathValue, count: Int) throws -> [Double] {
        try Task.checkCancellation()
        if let list = value.listValue {
            guard list.count == count else { throw MathError.dimensionMismatch("Regression predictions must have the same length as the observed list") }
            return try list.map { try $0.requireReal() }
        }
        return Array(repeating: try value.requireReal(), count: count)
    }
    static func member(_ rawName: String, receiver: MathValue, arguments: [MathValue]) throws -> MathValue? {
        func accepts(_ value: MathValue) -> Bool {
            if value.regressionValue != nil || value.regressionParameterValue != nil { return true }
            if let list = value.listValue { return list.allSatisfy(accepts) }
            return false
        }
        guard accepts(receiver) else { return nil }
        let name = rawName.lowercased()
        try BuiltinFunctions.arity(".\(rawName)", arguments, 0...0)
        return try broadcastArguments([receiver]) { values in
            if let parameter = values[0].regressionParameterValue {
                switch name {
                case "estimate": return .real(parameter.estimate)
                case "stderr":
                    guard let error = parameter.standardError else { throw MathError.unsupported("This fitted coefficient has no ordinary-least-squares standard error") }
                    return .real(error)
                case "count": return .integer(Int64(parameter.sampleCount))
                case "dof", "df": return .integer(Int64(parameter.degreesOfFreedom))
                default: throw MathError.unsupported("Unknown regression coefficient property: \(rawName); use ttest(parameter) for inference")
                }
            }
            guard let fit = values[0].regressionValue else { throw MathError.domain("A regression result is required") }
            switch name {
            case "predicted": return .list(fit.predicted.map(MathValue.real))
            case "residuals": return .list(fit.residuals.map(MathValue.real))
            case "estimates": return .list(fit.estimates.map(MathValue.real))
            case "parameters":
                let bindings = try fit.parameterBindings()
                return .list(fit.specification.parameterNames.compactMap { bindings[$0] })
            case "sse": return .real(fit.sumSquaredErrors)
            case "rsquared", "r2":
                guard let r = fit.rSquared else { throw MathError.domain("R squared is undefined for this observed dataset") }
                return .real(r)
            case "count": return .integer(Int64(fit.sampleCount))
            case "dof", "df": return .integer(Int64(fit.degreesOfFreedom))
            case "rank":
                guard let rank = fit.rank else { throw MathError.unsupported("The fitting backend did not determine local parameter rank") }
                return .integer(Int64(rank))
            case "converged": return .boolean(fit.converged)
            default: throw MathError.unsupported("Unknown regression result property: \(rawName)")
            }
        }
    }
}

private struct RegressionAffineForm {
    var offset: MathExpression
    var coefficients: [String: MathExpression] = [:]
}

/// Structural affine decomposition avoids a model(1)-model(0) finite
/// difference, which would lose small coefficients next to large offsets.
/// Unknown/nonlinear operations use the nonlinear backend instead of claiming
/// a linear design or fabricating coefficient uncertainty.
private struct RegressionAffineDecomposer {
    let engine: MathEngine
    let parameters: Set<String>
    var remaining = 20_000
    var activeFunctions = Set<String>()

    private func zeroShaped(_ expression: MathExpression) -> MathExpression { .binary("*", .number(0), expression) }
    private func combine(_ operation: String, _ a: RegressionAffineForm, _ b: RegressionAffineForm) -> RegressionAffineForm {
        var coefficients: [String: MathExpression] = [:]
        for name in Set(a.coefficients.keys).union(b.coefficients.keys) {
            coefficients[name] = .binary(operation, a.coefficients[name] ?? zeroShaped(a.offset), b.coefficients[name] ?? zeroShaped(b.offset))
        }
        return .init(offset: .binary(operation, a.offset, b.offset), coefficients: coefficients)
    }
    mutating func form(_ expression: MathExpression, locals: [String: RegressionAffineForm] = [:]) throws -> RegressionAffineForm? {
        remaining -= 1
        if remaining & 255 == 0 { try Task.checkCancellation() }
        guard remaining > 0 else { throw MathError.resourceLimit("Regression affine analysis exceeds 20000 expression nodes") }
        switch expression {
        case .number, .real: return .init(offset: expression)
        case .symbol(let name):
            if let local = locals[name] { return local }
            return parameters.contains(name) ? .init(offset: .number(0), coefficients: [name: .number(1)]) : .init(offset: expression)
        case .unary(let operation, let child):
            guard let inner = try form(child, locals: locals) else { return nil }
            if inner.coefficients.isEmpty { return .init(offset: .unary(operation, inner.offset)) }
            guard ["+", "-", "%"].contains(operation) else { return nil }
            return .init(offset: .unary(operation, inner.offset), coefficients: inner.coefficients.mapValues { .unary(operation, $0) })
        case .binary(let operation, let left, let right):
            guard operation != "~", let a = try form(left, locals: locals), let b = try form(right, locals: locals) else { return nil }
            if a.coefficients.isEmpty && b.coefficients.isEmpty { return .init(offset: .binary(operation, a.offset, b.offset)) }
            if operation == "+" || operation == "-" { return combine(operation, a, b) }
            if operation == "*", a.coefficients.isEmpty || b.coefficients.isEmpty {
                let variable = a.coefficients.isEmpty ? b : a, constant = a.coefficients.isEmpty ? a : b
                return .init(offset: .binary("*", a.offset, b.offset), coefficients: variable.coefficients.mapValues { .binary("*", $0, constant.offset) })
            }
            if operation == "/", b.coefficients.isEmpty {
                return .init(offset: .binary("/", a.offset, b.offset), coefficients: a.coefficients.mapValues { .binary("/", $0, b.offset) })
            }
            if operation == "^", right == .number(1) { return a }
            return nil
        case .list(let entries):
            var rows: [RegressionAffineForm] = []
            for entry in entries { guard let row = try form(entry, locals: locals) else { return nil }; rows.append(row) }
            let names = rows.reduce(into: Set<String>()) { $0.formUnion($1.coefficients.keys) }
            var coefficients: [String: MathExpression] = [:]
            for name in names { coefficients[name] = .list(rows.map { $0.coefficients[name] ?? zeroShaped($0.offset) }) }
            return .init(offset: .list(rows.map(\.offset)), coefficients: coefficients)
        case .piecewise(let branches, let otherwise):
            var pieces: [(MathExpression, RegressionAffineForm)] = []
            for branch in branches {
                guard let condition = try form(branch.condition, locals: locals), condition.coefficients.isEmpty,
                      let value = try form(branch.value, locals: locals) else { return nil }
                pieces.append((condition.offset, value))
            }
            let fallback: RegressionAffineForm?
            if let otherwise { guard let value = try form(otherwise, locals: locals) else { return nil }; fallback = value }
            else { fallback = nil }
            var names = Set<String>()
            if let fallback { names.formUnion(fallback.coefficients.keys) }
            for piece in pieces { names.formUnion(piece.1.coefficients.keys) }
            var coefficients: [String: MathExpression] = [:]
            for name in names {
                coefficients[name] = .piecewise(pieces.map { ($0.0, $0.1.coefficients[name] ?? zeroShaped($0.1.offset)) },
                    otherwise: fallback.map { $0.coefficients[name] ?? zeroShaped($0.offset) })
            }
            return .init(offset: .piecewise(pieces.map { ($0.0, $0.1.offset) }, otherwise: fallback?.offset), coefficients: coefficients)
        case .call(let name, let arguments):
            // Binding operations need a separate proof of scope and domains.
            // Their original shared-engine evaluation remains available to LM.
            if ["for", "with", "sequence", "derivative", "integral", "onDomain"].contains(name)
                || (["sum", "product"].contains(name) && arguments.count >= 4) {
                if locals.isEmpty, try engine.regressionReferencedSymbols(expression).isDisjoint(with: parameters) { return .init(offset: expression) }
                return nil
            }
            var forms: [RegressionAffineForm] = []
            for argument in arguments { guard let value = try form(argument, locals: locals) else { return nil }; forms.append(value) }
            if engine.nativeFunctions[name] == nil, let function = engine.userFunctions[name] {
                guard forms.count == function.parameters.count, activeFunctions.insert(name).inserted else { return nil }
                defer { activeFunctions.remove(name) }
                var local: [String: RegressionAffineForm] = [:]
                for (parameter, value) in zip(function.parameters, forms) { local[parameter] = value }
                return try form(function.expression, locals: local)
            }
            if engine.nativeFunctions[name] == nil, engine.primeReference(name) != nil,
               try !engine.regressionReferencedSymbols(expression).isDisjoint(with: parameters) { return nil }
            let allNames = forms.reduce(into: Set<String>()) { $0.formUnion($1.coefficients.keys) }
            if allNames.isEmpty { return .init(offset: .call(name, forms.map(\.offset))) }
            guard engine.nativeFunctions[name] == nil,
                  ["sum", "total", "mean", "real", "imag", "imaginary", "conj", "point"].contains(name) else { return nil }
            var coefficients: [String: MathExpression] = [:]
            for parameter in allNames {
                coefficients[parameter] = .call(name, forms.map { $0.coefficients[parameter] ?? zeroShaped($0.offset) })
            }
            return .init(offset: .call(name, forms.map(\.offset)), coefficients: coefficients)
        }
    }
}
