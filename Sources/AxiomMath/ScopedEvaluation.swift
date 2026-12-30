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
        try Task.checkCancellation()
        guard options.maximumSteps > 0, options.maximumRecursionDepth > 0 else { throw MathError.resourceLimit("Evaluation limits must be positive") }
        var globals = Self.canonicalBindings(constants)
        globals.merge(Self.canonicalBindings(contextBindings)) { _, new in new }
        var local = globals
        local.merge(Self.canonicalBindings(localBindings)) { _, new in new }
        let source = randomNamespace.isEmpty ? expression.description : randomNamespace + "\u{0}" + expression.description
        let evaluator = ExpressionEvaluator(engine: self, globalBindings: globals, randomSource: source)
        return try evaluator.evaluate(expression, variables: local, depth: 0)
    }
}
