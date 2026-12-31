import Foundation

extension MathEngine {
    /// A deterministic action event receives its own random namespace while
    /// retaining ordinary expression and same-argument function reproducibility.
    /// This uses the existing simulation mixer, not a cryptographic primitive.
    public func actionEventEngine(executionIndex: UInt64) -> MathEngine {
        var result = self
        result.randomSeed = SimulationSeed.derive(randomSeed, components: ["action-event-v1", String(executionIndex)])
        return result
    }

    /// Evaluate lexical locals without turning them into another function's
    /// free global variables. Context bindings (e.g. measured ticker dt) are
    /// global to this evaluation; action parameters remain local to its body.
    public func evaluateScoped(_ source: String, localBindings: [String: MathValue] = [:], contextBindings: [String: MathValue] = [:], randomNamespace: String = "") throws -> MathValue {
        try evaluateScoped(parse(source), localBindings: localBindings, contextBindings: contextBindings, randomNamespace: randomNamespace)
    }

    public func evaluateScoped(_ expression: MathExpression, localBindings: [String: MathValue] = [:], contextBindings: [String: MathValue] = [:], randomNamespace: String = "") throws -> MathValue {
        try evaluatedScoped(expression, localBindings: localBindings.mapValues { .init($0) },
                            contextBindings: contextBindings, randomNamespace: randomNamespace).value
    }

    package func evaluatedScoped(_ expression: MathExpression, localBindings: [String: EvaluatedMathValue] = [:],
                                 contextBindings: [String: MathValue] = [:], randomNamespace: String = "") throws -> EvaluatedMathValue {
        try Task.checkCancellation()
        guard options.maximumSteps > 0, options.maximumRecursionDepth > 0 else { throw MathError.resourceLimit("Evaluation limits must be positive") }
        let context = Self.canonicalBindings(contextBindings)
        let locals = Self.canonicalBindings(localBindings)
        var globals = Self.canonicalBindings(constants)
        globals.merge(context) { _, new in new }
        var variables = globals
        let source = randomNamespace.isEmpty ? expression.description : randomNamespace + "\u{0}" + expression.description
        let evaluator = ExpressionEvaluator(engine: self, globalBindings: globals, randomSource: source)
        for key in context.keys { evaluator.globalTurns.removeValue(forKey: key) }
        evaluator.localTurns = evaluator.globalTurns
        for (name, result) in locals {
            variables[name] = result.value
            evaluator.localTurns[name] = result.source
        }
        return try evaluator.evaluated(expression, variables: variables, depth: 0)
    }
}
