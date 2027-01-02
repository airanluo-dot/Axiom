import Foundation
import AxiomMath
import AxiomNumerics

struct NonlinearEquation: Error {
    let reason: String
}

/// Extracts affine coefficients structurally, without cancelling variable
/// denominators or converting exact rational coefficients through Double.
struct AffineSystemCompiler {
    struct Form {
        var coefficients: [MathValue]
        var constant: MathValue
        var dependsOnUnknowns: Bool { coefficients.contains { !Self.zero($0) } }
        static func zero(_ value: MathValue) -> Bool {
            if case .exact(let rational) = value { return rational.isZero }
            if case .real(let number) = value { return number == 0 }
            return false
        }
    }
    let engine: MathEngine
    let unknowns: [String]
    var remaining = 20_000
    // The evaluator eagerly evaluates every user argument, even if the body
    // does not refer to its parameter. Expansion may erase its value, never
    // its domain. These expressions are captured before each substitution.
    var originalArguments: [MathExpression] = []

    func constant(_ value: MathValue) throws -> Form {
        switch value {
        case .exact: break
        case .real(let number) where number.isFinite: break
        default: throw MathError.notReal("Equation-system coefficients must be real scalars")
        }
        return Form(coefficients: Array(repeating: .integer(0), count: unknowns.count), constant: value)
    }
    func arithmetic(_ operation: String, _ left: MathValue, _ right: MathValue) throws -> MathValue {
        try engine.evaluate(.binary(operation, .symbol("__left"), .symbol("__right")), bindings: ["__left": left, "__right": right])
    }
    func scaled(_ form: Form, by scalar: MathValue, divide: Bool = false) throws -> Form {
        let operation = divide ? "/" : "*"
        return try Form(coefficients: form.coefficients.map { try arithmetic(operation, $0, scalar) }, constant: arithmetic(operation, form.constant, scalar))
    }
    mutating func compile(_ expression: MathExpression, depth: Int = 0) throws -> Form {
        try Task.checkCancellation()
        remaining -= 1
        guard remaining > 0, depth <= 128 else { throw MathError.resourceLimit("Equation-system expansion exceeds the expression budget") }
        switch expression {
        case .number(let rational): return try constant(.exact(rational))
        case .real(let value): return try constant(.real(value))
        case .symbol(let spelling):
            let name = MathEngine.canonicalIdentifier(spelling)
            if let index = unknowns.firstIndex(of: name) {
                var result = try constant(.integer(0)); result.coefficients[index] = .integer(1); return result
            }
            return try constant(engine.evaluate(expression))
        case .unary(let operation, let child):
            guard operation == "+" || operation == "-" else { throw NonlinearEquation(reason: "Nonlinear unary operator: \(operation)") }
            let form = try compile(child, depth: depth + 1)
            return operation == "+" ? form : try scaled(form, by: .integer(-1))
        case .binary(let operation, let left, let right):
            let a = try compile(left, depth: depth + 1), b = try compile(right, depth: depth + 1)
            switch operation {
            case "+", "-":
                let coefficients = try zip(a.coefficients, b.coefficients).map { try arithmetic(operation, $0.0, $0.1) }
                return try Form(coefficients: coefficients, constant: arithmetic(operation, a.constant, b.constant))
            case "*":
                if !a.dependsOnUnknowns { return try scaled(b, by: a.constant) }
                if !b.dependsOnUnknowns { return try scaled(a, by: b.constant) }
                throw NonlinearEquation(reason: "Product of two variable-dependent expressions")
            case "/":
                guard !b.dependsOnUnknowns else { throw NonlinearEquation(reason: "A variable-dependent denominator requires domain-aware nonlinear solving") }
                return try scaled(a, by: b.constant, divide: true)
            case "^":
                if !a.dependsOnUnknowns && !b.dependsOnUnknowns { return try constant(arithmetic(operation, a.constant, b.constant)) }
                if !b.dependsOnUnknowns, b.constant == .integer(1) { return a }
                throw NonlinearEquation(reason: "Nonlinear power, including domain-sensitive zero powers")
            default: throw NonlinearEquation(reason: "Nonlinear or relational operator: \(operation)")
            }
        case .call(let name, let arguments):
            if name == "onDomain" {
                guard arguments.count == 2 else { throw MathError.functionArity(name, expected: "2", actual: arguments.count) }
                originalArguments.append(arguments[0])
                return try compile(arguments[1], depth: depth + 1)
            }
            // These forms have descriptors, lexical binders, or lazy branches;
            // evaluating all arguments as ordinary coefficients changes them.
            if ["if", "with", "for", "integral", "derivative", "member"].contains(name)
                || (["sum", "product", "sequence"].contains(name) && (4...5).contains(arguments.count)) {
                let domain = try engine.inspectRealDomain(expression.description)
                if let symbols = domain.freeSymbols, Set(symbols).isDisjoint(with: unknowns) {
                    return try constant(engine.evaluate(expression))
                }
                throw NonlinearEquation(reason: "A scoped or lazy expression requires its original evaluator: \(name)")
            }
            if !engine.nativeFunctionNames.contains(name), let function = engine.userFunctions[name] {
                guard arguments.count == function.parameters.count else { throw MathError.functionArity(name, expected: String(function.parameters.count), actual: arguments.count) }
                originalArguments.append(contentsOf: arguments)
                let substitutions = Dictionary(uniqueKeysWithValues: zip(function.parameters, arguments))
                return try compile(engine.substitute(function.expression, bindings: substitutions), depth: depth + 1)
            }
            // A real scalar call can consume structured constants, e.g.
            // sum(samples). Its list argument is not itself a coefficient.
            // Use the existing captured-scope analysis before evaluating the
            // whole call: plain syntax symbols miss user-function globals and
            // eager arguments. Opaque dependencies must stay on the old path.
            let domain = try engine.inspectRealDomain(expression.description)
            if let symbols = domain.freeSymbols, Set(symbols).isDisjoint(with: unknowns) {
                return try constant(engine.evaluate(expression))
            }
            let actualArguments: [MathExpression]
            let descriptor: MathExpression?
            if name == "builtin" {
                guard let first = arguments.first, case .symbol = first else { throw MathError.domain("builtin requires a function name followed by its arguments") }
                descriptor = first; actualArguments = Array(arguments.dropFirst())
            } else { descriptor = nil; actualArguments = arguments }
            var values: [MathValue] = []
            for argument in actualArguments {
                let form = try compile(argument, depth: depth + 1)
                guard !form.dependsOnUnknowns else { throw NonlinearEquation(reason: "Variable-dependent function: \(name)") }
                values.append(form.constant)
            }
            let symbols = values.indices.map { "__coefficient_\($0)" }
            let bindings = Dictionary(uniqueKeysWithValues: zip(symbols, values))
            let callArguments = (descriptor.map { [$0] } ?? []) + symbols.map(MathExpression.symbol)
            let value = try engine.evaluate(.call(name, callArguments), bindings: bindings)
            return try constant(value)
        case .list, .piecewise: throw NonlinearEquation(reason: "List or piecewise expression is not a single affine equation")
        }
    }
}

extension AutomationService {
    func solveSystem(_ a: [String: JSONValue]) throws -> JSONValue {
        guard let rows = a["equations"]?.arrayValue, !rows.isEmpty, rows.count <= 256,
              let names = a["unknowns"]?.arrayValue, !names.isEmpty, names.count <= 64 else {
            throw AutomationError.invalidArgument("equations needs 1...256 strings and unknowns needs 1...64 names")
        }
        let sources = try rows.map { item -> String in
            guard let text = item.stringValue else { throw AutomationError.invalidArgument("Every equation must be an expression string") }; return text
        }
        let unknowns = try names.map { item -> String in
            guard let name = item.stringValue else { throw AutomationError.invalidArgument("Every unknown must be an identifier string") }
            return try MathEngine.validatedIdentifier(name)
        }
        guard Set(unknowns).count == unknowns.count, unknowns.allSatisfy({ !MathEngine.builtinConstantNames.contains($0) }) else {
            throw AutomationError.invalidArgument("Unknown names must be distinct after Unicode normalization and may not replace built-in constants")
        }
        let evaluator = try engine(a)
        let residuals = try sources.map { source -> MathExpression in
            let expression = try evaluator.parse(source)
            if case .binary(let relation, let left, let right) = expression, ["=", "=="].contains(relation) { return .binary("-", left, right) }
            if case .binary(let relation, _, _) = expression, ["<", ">", "<=", ">=", "!="].contains(relation) { throw AutomationError.invalidArgument("solve.system accepts equations, not inequalities") }
            return expression
        }
        let tolerance = try a.number("tolerance", default: 1e-9)
        guard tolerance > 0, tolerance < 1 else { throw AutomationError.invalidArgument("tolerance must be between zero and one") }
        var compiler = AffineSystemCompiler(engine: evaluator, unknowns: unknowns)
        do {
            var forms: [AffineSystemCompiler.Form] = []
            for expression in residuals { forms.append(try compiler.compile(expression)) }
            let matrix = try MathMatrix(forms.map(\.coefficients))
            let right = try forms.map { try compiler.arithmetic("-", .integer(0), $0.constant) }
            let domain = try EquationSystemDomain.inspect(compiler.originalArguments, engine: evaluator, unknowns: unknowns)
            var result: [String: JSONValue]
            if matrix.isExact && right.allSatisfy(\.isExact) {
                result = try exactLinearSystem(matrix, rhs: right, engine: evaluator, tolerance: tolerance).objectValue ?? [:]
                result["isComplete"] = .bool(true)
                result["method"] = .string("Exact structural affine extraction and rational RREF")
                if let particular = result["particularSolution"] {
                    let values = try particular.decode(MathValue.self).requireList()
                    let basis = try (result["nullspaceBasis"] ?? .array([])).decode([[MathValue]].self)
                    if !basis.isEmpty, domain.needsGuards {
                        let family = try EquationSystemDomain.family(origin: values, basis: basis, requirements: domain,
                            residuals: residuals, unknowns: unknowns, engine: evaluator, exact: true)
                        result["status"] = .string(family.extent == .empty ? "none" : family.extent == .conditional ? "conditional" : "infinite")
                        result["isComplete"] = .bool(family.extent != .conditional)
                        result["solutionSet"] = family.value
                        // An affine origin can be excluded. Do not export it as
                        // a solution or expose an unqualified basis for a set
                        // which still requires the original domain predicates.
                        result.removeValue(forKey: "particularSolution")
                        result.removeValue(forKey: "nullspaceBasis")
                        result["method"] = .string("Exact affine RREF intersected with every original eager-argument domain")
                    } else {
                        let uniqueDomain = basis.isEmpty && domain.needsGuards
                            ? try EquationSystemDomain.family(origin: values, basis: [], requirements: domain,
                                residuals: residuals, unknowns: unknowns, engine: evaluator, exact: true) : nil
                        if uniqueDomain?.extent == .empty {
                            result["status"] = .string("none")
                            result["rejectedAffineCandidate"] = particular
                            result["solutionSet"] = uniqueDomain?.value
                            result["domainFailure"] = .string("The only affine candidate violates an exact original eager-argument domain condition.")
                            result.removeValue(forKey: "particularSolution")
                            result.removeValue(forKey: "nullspaceBasis")
                        } else {
                            do {
                                let bindings = Dictionary(uniqueKeysWithValues: zip(unknowns, values))
                                let checked = try residuals.map { try evaluator.evaluate($0, bindings: bindings) }
                                guard checked.allSatisfy(AffineSystemCompiler.Form.zero) else { throw MathError.nonConvergence("Exact system candidate did not satisfy the original equations") }
                                result["solution"] = .object(try bindings.mapValues(JSONValue.from))
                                result["residuals"] = try .from(checked)
                            } catch MathError.divisionByZero {
                                guard basis.isEmpty else { throw MathError.divisionByZero }
                                result["status"] = .string("none")
                                result["rejectedAffineCandidate"] = particular
                                result["domainFailure"] = .string("The only affine candidate is outside an original division domain, including eager user-function arguments.")
                                result.removeValue(forKey: "particularSolution")
                                result.removeValue(forKey: "nullspaceBasis")
                            }
                        }
                    }
                }
            } else {
                let numeric = try Matrix(matrix.values.map { try $0.map { try $0.requireReal() } })
                let solution = try numeric.solve(right.map { try $0.requireReal() }, tolerance: tolerance)
                result = ["status": .string(solution.kind.rawValue), "exact": .bool(false), "arithmetic": .string("binary64"), "isComplete": .bool(false), "rank": .number(Double(solution.rank)), "nullspaceBasis": try .from(solution.nullspaceBasis), "method": .string("Structural affine extraction and scaled numerical row reduction")]
                if let values = solution.particular {
                    if domain.needsGuards {
                        let family = try EquationSystemDomain.family(origin: values.map(MathValue.real),
                            basis: solution.nullspaceBasis.map { $0.map(MathValue.real) }, requirements: domain,
                            residuals: residuals, unknowns: unknowns, engine: evaluator, exact: false)
                        result["status"] = .string(family.extent == .empty ? "none" : "conditional")
                        result["solutionSet"] = family.value
                        result.removeValue(forKey: "nullspaceBasis")
                        if family.extent == .empty { result["isComplete"] = .bool(true) }
                    } else {
                        result["solution"] = try .from(Dictionary(uniqueKeysWithValues: zip(unknowns, values)))
                        result["particularSolution"] = try .from(values)
                        result["maximumResidual"] = solution.maximumResidual.map(JSONValue.number) ?? .null
                    }
                }
            }
            result["unknowns"] = try .from(unknowns)
            result["equations"] = try .from(sources)
            return .object(result)
        } catch let nonlinear as NonlinearEquation {
            guard a["initial"] != nil else {
                throw AutomationError.invalidArgument("\(nonlinear.reason). Supply one initial value per unknown for a local numerical search.")
            }
            let initial = try a.numbers("initial")
            guard initial.count == unknowns.count, residuals.count >= unknowns.count else {
                throw AutomationError.invalidArgument("A local numerical system search requires matching initial values and at least as many equations as unknowns")
            }
            let fit = try Statistics.nonlinearRegression(x: residuals.indices.map(Double.init), y: Array(repeating: 0, count: residuals.count), initialParameters: initial, maxIterations: a.integer("maxIterations", default: 300, range: 1...5000), tolerance: tolerance * 0.01) { index, values in
                try Task.checkCancellation()
                let bindings = Dictionary(uniqueKeysWithValues: zip(unknowns, values))
                return try evaluator.evaluateReal(residuals[Int(index)], variables: bindings)
            }
            let bindings = Dictionary(uniqueKeysWithValues: zip(unknowns, fit.coefficients))
            let checked = try residuals.map { try evaluator.evaluateReal($0, variables: bindings) }
            let maximum = checked.map(abs).max() ?? 0
            let verified = maximum <= tolerance
            return .object([
                "status": .string(verified ? "candidate" : "undetermined"), "solution": try .from(bindings),
                "unknowns": try .from(unknowns), "equations": try .from(sources), "residuals": try .from(checked),
                "maximumResidual": .number(maximum), "tolerance": .number(tolerance), "verifiedWithinTolerance": .bool(verified),
                "iterations": .number(Double(fit.iterations)), "iterationConverged": .bool(fit.converged),
                "exact": .bool(false), "isComplete": .bool(false), "method": .string(fit.method),
                "notes": .array([.string("This is one local search from the supplied initial point. A small residual is numerical evidence, not a proof of uniqueness or existence. Failure does not establish that the system has no solution.")])
            ])
        }
    }
}
