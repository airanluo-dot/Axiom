import Foundation
import AxiomMath

/// Domain information for expressions whose VALUES disappear when a user
/// function is expanded. Original equations remain executable guards; this
/// type proves only the narrower rational cases it can justify structurally.
struct EquationSystemDomain {
    struct Requirements {
        var arguments: [MathExpression] = []
        var conditions: [MathExpression] = []
        var unresolved = false
        var empty = false
        var needsGuards: Bool { empty || unresolved || !conditions.isEmpty }
    }
    enum Extent: Equatable { case empty, nonempty, conditional }
    struct Family {
        let value: JSONValue
        let extent: Extent
    }

    static func inspect(_ arguments: [MathExpression], engine: MathEngine, unknowns: [String]) throws -> Requirements {
        var result = Requirements(), seen = Set<String>(), seenConditions = Set<String>()
        for argument in arguments where seen.insert(argument.description).inserted {
            try Task.checkCancellation()
            result.arguments.append(argument)
            let analysis = try engine.inspectRealDomain(argument.description)
            var grammar = RationalDomainGrammar(engine: engine, unknowns: Set(unknowns))
            if try grammar.accepts(argument), analysis.conditions.allSatisfy({ $0.when == nil }) {
                for condition in analysis.conditions where seenConditions.insert(condition.condition).inserted {
                    let expression = try engine.parse(condition.condition)
                    guard case .binary("!=", _, _) = expression else {
                        // inspectRealDomain is deliberately broader than the
                        // exact rational proof used here. Never silently turn
                        // its real-only convention into an engine-domain rule.
                        result.unresolved = true; continue
                    }
                    result.conditions.append(expression)
                }
            } else if let symbols = analysis.freeSymbols, Set(symbols).isDisjoint(with: unknowns) {
                // A fixed complex-valued argument can be valid. Its real-only
                // inspector conditions (e.g. sqrt(-1) >= 0) must not exclude it.
                // Resource/implementation errors remain errors, not empty sets.
                do { _ = try engine.evaluate(argument) }
                catch MathError.divisionByZero { result.empty = true }
            } else { result.unresolved = true }
        }
        return result
    }

    static func family(origin: [MathValue], basis: [[MathValue]], requirements: Requirements,
                       residuals: [MathExpression], unknowns: [String], engine: MathEngine,
                       exact: Bool) throws -> Family {
        var occupied = Set(unknowns).union(engine.constants.keys).union(engine.functionNames).union(MathEngine.builtinConstantNames)
        for expression in residuals { occupied.formUnion(expression.symbols) }
        for function in engine.userFunctions.values {
            occupied.formUnion(function.expression.symbols); occupied.formUnion(function.parameters)
        }
        var parameters: [String] = [], next = 1
        while parameters.count < basis.count {
            let name = "__axiom_system_t\(next)"; next += 1
            if occupied.insert(name).inserted { parameters.append(name) }
        }
        func expression(_ value: MathValue) throws -> MathExpression {
            switch value {
            case .exact(let rational): return .number(rational)
            case .real(let number) where number.isFinite: return .real(number)
            default: throw MathError.notReal("An affine parameterization requires finite real coefficients")
            }
        }
        var substitutions: [String: MathExpression] = [:]
        for (column, unknown) in unknowns.enumerated() {
            var value = try expression(origin[column])
            for row in basis.indices where !AffineSystemCompiler.Form.zero(basis[row][column]) {
                let term: MathExpression = basis[row][column] == .integer(1)
                    ? .symbol(parameters[row])
                    : .binary("*", try expression(basis[row][column]), .symbol(parameters[row]))
                value = value == .number(0) ? term : .binary("+", value, term)
            }
            substitutions[unknown] = value
        }
        // `with` changes the original evaluator's global scope as well as its
        // current locals. Plain textual replacement would miss free unknowns
        // inside user-function definitions and alter nested-call semantics.
        func bound(_ expression: MathExpression) -> MathExpression {
            var arguments = [expression]
            for unknown in unknowns { arguments += [.symbol(unknown), substitutions[unknown]!] }
            return .call("with", arguments)
        }
        let guards = residuals.map { MathExpression.call("onDomain", [$0, .number(1)]) }
        let parameterConditions = requirements.conditions.map { engine.substitute($0, bindings: substitutions) }
        var unresolved = requirements.unresolved || !exact
        var empty = requirements.empty
        for condition in parameterConditions where !empty {
            try Task.checkCancellation()
            guard exact, case .binary("!=", let left, let right) = condition else { unresolved = true; continue }
            let difference = MathExpression.binary("-", left, right)
            var compiler = AffineSystemCompiler(engine: engine, unknowns: parameters)
            do {
                let form = try compiler.compile(difference)
                if !form.coefficients.allSatisfy(\.isExact) || !form.constant.isExact { unresolved = true }
                else if !form.dependsOnUnknowns, AffineSystemCompiler.Form.zero(form.constant) { empty = true }
                // A nonconstant affine polynomial has a proper hyperplane as
                // zero set. Finitely many such exclusions cannot fill R^k.
            } catch is NonlinearEquation {
                let dependencies = difference.symbols.intersection(Set(parameters))
                if dependencies.count <= 1, let variable = dependencies.first ?? parameters.first,
                   let analysis = try engine.analyzeRationalGraph("1/(\(difference))", variable: variable) {
                    if analysis.domainIsEmpty { empty = true }
                    // Nonzero univariate rational functions exclude finitely
                    // many roots/poles. Their lifted sets and the hyperplanes
                    // above still leave infinitely many parameter choices.
                } else { unresolved = true }
            } catch MathError.divisionByZero { empty = true }
        }
        let extent: Extent = empty ? .empty : unresolved ? .conditional : .nonempty
        let proof: String
        switch extent {
        case .empty: proof = "An eager argument is undefined throughout the affine candidate space, or an exact required nonzero expression is identically zero there."
        case .nonempty: proof = "Exact RREF gives the affine parameterization. Every retained domain condition is an exact nonzero rational condition. Constant conditions hold; remaining exclusions are proper affine hyperplanes or finite univariate polynomial zero/pole sets. A finite union of these sets cannot fill the real parameter space."
        case .conditional: proof = "The affine space is only a candidate space. Every parameter guard must be evaluated in the original shared context. The complete domain or its nonemptiness has not been classified; complex intermediate values remain permitted by that evaluator."
        }
        let value: JSONValue = .object([
            "kind": .string(exact ? "guarded-affine" : "guarded-affine-candidates"),
            "parameters": try .from(parameters), "parameterDomain": .string("real"),
            "affineOrigin": try .from(MathValue.list(origin)), "basis": try .from(basis),
            "parameterization": try .from(substitutions.mapValues(\.description)),
            "originalArguments": try .from(requirements.arguments.map(\.description)),
            "domainConditions": try .from(requirements.conditions.map(\.description)),
            "parameterConditions": try .from(parameterConditions.map(\.description)),
            "originalGuards": try .from(guards.map(\.description)),
            "parameterGuards": try .from(guards.map { bound($0).description }),
            "parameterPredicates": try .from(residuals.map { bound(.binary("=", $0, .number(0))).description }),
            "isExactCharacterization": .bool(exact),
            "domainClassificationComplete": .bool(extent != .conditional),
            "domainClassification": .string(empty ? "empty" : unresolved ? "undetermined" : "nonempty"),
            "proof": .string(proof),
            "guardSemantics": .string("Bind all parameters, then evaluate every parameterGuard with the same functions and document context. Each must succeed; parameterPredicates must be true. An affineOrigin is not asserted to be a valid solution. A resource limit, unsupported operation or cancellation is not proof of a mathematical domain exclusion.")
        ])
        return .init(value: value, extent: extent)
    }
}

/// Limits the real-domain inspector to the grammar where its nonzero
/// conditions are also the actual engine conditions. It does not infer the
/// domain of sqrt/log/opaque functions from their real-only conventions.
private struct RationalDomainGrammar {
    let engine: MathEngine
    let unknowns: Set<String>
    var remaining = 20_000
    var stack = Set<String>()

    mutating func accepts(_ expression: MathExpression, depth: Int = 0) throws -> Bool {
        try Task.checkCancellation(); remaining -= 1
        guard remaining > 0, depth <= 128 else { throw MathError.resourceLimit("Equation-system domain proof exceeded its expression budget") }
        switch expression {
        case .number: return true
        case .real, .list, .piecewise: return false
        case .symbol(let name):
            if unknowns.contains(MathEngine.canonicalIdentifier(name)) { return true }
            if case .exact? = engine.constants[MathEngine.canonicalIdentifier(name)] { return true }
            return false
        case .unary(let operation, let value):
            return try ["+", "-"].contains(operation) && accepts(value, depth: depth + 1)
        case .binary(let operation, let left, let right):
            guard ["+", "-", "*", "/", "^"].contains(operation),
                  try accepts(left, depth: depth + 1), try accepts(right, depth: depth + 1) else { return false }
            if operation == "^" {
                let analysis = try engine.inspectRealDomain(right.description)
                guard let symbols = analysis.freeSymbols, Set(symbols).isDisjoint(with: unknowns),
                      case .exact(let power) = try engine.evaluate(right), power.isInteger,
                      power >= -64, power <= 64 else { return false }
            }
            return true
        case .call(let name, let arguments):
            if name == "onDomain", arguments.count == 2 {
                return try accepts(arguments[0], depth: depth + 1) && accepts(arguments[1], depth: depth + 1)
            }
            guard !["builtin", "if", "with", "for", "integral", "derivative", "member"].contains(name),
                  !(["sum", "product", "sequence"].contains(name) && (4...5).contains(arguments.count)),
                  !engine.nativeFunctionNames.contains(name), let function = engine.userFunctions[name],
                  !stack.contains(name) else { return false }
            guard arguments.count == function.parameters.count else { throw MathError.functionArity(name, expected: String(function.parameters.count), actual: arguments.count) }
            for argument in arguments { if !(try accepts(argument, depth: depth + 1)) { return false } }
            stack.insert(name); defer { stack.remove(name) }
            let substitutions = Dictionary(uniqueKeysWithValues: zip(function.parameters, arguments))
            return try accepts(engine.substitute(function.expression, bindings: substitutions), depth: depth + 1)
        }
    }
}

extension ToolRegistry {
    /// Published through both capabilities and MCP tools/list. A guarded family
    /// must not simultaneously expose its candidate origin as a plain solution.
    static let equationSystemResultSchema: JSONValue = {
        let family = schema([
            "kind": enumeration(["guarded-affine", "guarded-affine-candidates"]),
            "parameters": strings, "parameterDomain": enumeration(["real"]),
            "affineOrigin": object, "basis": .object(["type": .string("array")]),
            "parameterization": .object(["type": .string("object"), "additionalProperties": string]),
            "originalArguments": strings, "domainConditions": strings, "parameterConditions": strings,
            "originalGuards": strings, "parameterGuards": strings, "parameterPredicates": strings,
            "isExactCharacterization": boolean, "domainClassificationComplete": boolean,
            "domainClassification": enumeration(["empty", "nonempty", "undetermined"]),
            "proof": string, "guardSemantics": string
        ], required: ["kind", "parameters", "parameterDomain", "affineOrigin", "basis", "parameterization",
                      "originalArguments", "domainConditions", "parameterConditions", "originalGuards",
                      "parameterGuards", "parameterPredicates", "isExactCharacterization",
                      "domainClassificationComplete", "domainClassification", "proof", "guardSemantics"])
        return .object([
            "type": .string("object"),
            "required": .array(["status", "exact", "isComplete", "unknowns", "equations"].map(JSONValue.string)),
            "properties": .object([
                "status": enumeration(["unique", "infinite", "none", "conditional", "candidate", "undetermined"]),
                "exact": boolean, "isComplete": boolean, "unknowns": strings, "equations": strings,
                "solutionSet": family
            ]),
            "allOf": .array([
                .object([
                    "if": .object(["required": .array([.string("solutionSet")])]),
                    "then": .object(["not": .object(["anyOf": .array(["solution", "particularSolution", "nullspaceBasis"].map { .object(["required": .array([.string($0)])]) })])])
                ]),
                .object([
                    "if": .object(["properties": .object(["status": .object(["const": .string("conditional")])])]),
                    "then": .object(["required": .array([.string("solutionSet")]), "properties": .object(["isComplete": .object(["const": .bool(false)])])])
                ])
            ])
        ])
    }()
}
