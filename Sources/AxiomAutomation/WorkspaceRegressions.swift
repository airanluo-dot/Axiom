import Foundation
import AxiomMath
import AxiomDocument

/// Resolves ordinary definitions and inline fits in the same dependency graph.
/// A coefficient is published only after convergence and identifiability have
/// been established; aliases retain its original fitting problem.
enum WorkspaceRegressions {
    private struct Work {
        let blockID: UUID
        let source: String
        let expression: MathExpression
        let name: String?
        let parameters: [String]?
        let dependencies: Set<String>
        var isGeometry: Bool = false
        var diagnosticLabel: String? = nil
        var outputs: Set<String> { Set(parameters ?? []).union(name.map { [$0] } ?? []) }
        var label: String { diagnosticLabel ?? name ?? "Regression" }
    }

    static func resolve(_ document: WorkspaceDocument, definitions: [WorkspaceEvaluator.Definition],
                        reservedNames: Set<String>, evaluateScalarDefinitions: Bool,
                        engine: inout MathEngine, variables: inout [String: Double],
                        values: inout [UUID: EvaluatedMathValue], diagnostics: inout [String],
                        blockErrors: inout [UUID: BlockEvaluation], primaryResourceError: inout MathError?) {
        if Task.isCancelled { return }
        let byBlock = Dictionary(definitions.map { ($0.blockID, $0) }, uniquingKeysWith: { first, _ in first })
        var fits: [Work] = [], scalar: [Work] = []
        var fittedBlocks = Set<UUID>()
        let reserved = reservedNames.union(engine.constants.keys)

        // Reserve every explicitly declared name before looking for free model
        // parameters. A data list declared later is never mistaken for a slope.
        for block in document.blocks where block.enabled && block.kind == .expression && blockErrors[block.id] == nil {
            if Task.isCancelled { return }
            let definition = byBlock[block.id]
            if definition?.parameters != nil { continue }
            let source = definition?.expression ?? block.source
            guard source.contains("~") || source.contains("∼") || source.contains("\\sim") else { continue }
            do {
                let expression = try engine.parse(source)
                guard case .binary("~", _, _) = expression else { continue }
                fittedBlocks.insert(block.id)
                let parameters = try engine.regressionParameterNames(expression, reservedSymbols: reserved)
                guard !parameters.isEmpty else { throw MathError.domain("The regression has no free parameters; explicitly defined symbols remain fixed") }
                let dependencies = try engine.regressionDependencies(expression, parameters: parameters)
                fits.append(.init(blockID: block.id, source: source, expression: expression,
                                  name: definition?.name, parameters: parameters, dependencies: dependencies))
            } catch {
                fittedBlocks.insert(block.id)
                record(error, blockID: block.id, label: definition?.name ?? "Regression", diagnostics: &diagnostics, blockErrors: &blockErrors)
            }
        }

        // Multiple fits may not silently compete for the same output name.
        // Use a new coefficient name, or an explicitly named fixed alias when
        // one fit should depend on another's coefficient.
        var producers: [String: [UUID]] = [:]
        for fit in fits { for name in fit.outputs { producers[name, default: []].append(fit.blockID) } }
        let conflicts = producers.filter { $0.value.count > 1 }
        for fit in fits {
            let duplicate = fit.outputs.filter { conflicts[$0] != nil }.sorted()
            if !duplicate.isEmpty {
                let error = MathError.domain("Multiple regression blocks produce the same parameters: " + duplicate.joined(separator: ", "))
                record(error, blockID: fit.blockID, label: fit.label, diagnostics: &diagnostics, blockErrors: &blockErrors)
            }
        }
        fits.removeAll { blockErrors[$0.blockID] != nil }

        // Decimal mode leaves unrelated scalar sources unevaluated. Only the
        // closure needed by a fit is computed in the binary64 fitting context.
        let scalarDefinitions = definitions.filter { $0.parameters == nil && !fittedBlocks.contains($0.blockID) && blockErrors[$0.blockID] == nil }
        let definitionsByName = Dictionary(uniqueKeysWithValues: scalarDefinitions.map { ($0.name, $0) })
        var selected = evaluateScalarDefinitions ? Set(definitionsByName.keys) : Set<String>()
        if !evaluateScalarDefinitions {
            var needed = fits.flatMap { Array($0.dependencies) } + scalarDefinitions.filter(\.isGeometry).map(\.name)
            var visited = Set<String>()
            while let name = needed.popLast() {
                if Task.isCancelled { return }
                guard visited.insert(name).inserted, let definition = definitionsByName[name] else { continue }
                selected.insert(name)
                do {
                    let expression = try engine.parse(definition.expression)
                    needed.append(contentsOf: try engine.regressionDependencies(expression, parameters: []))
                } catch {
                    record(error, blockID: definition.blockID, label: definition.name, diagnostics: &diagnostics, blockErrors: &blockErrors)
                }
            }
        }
        for definition in scalarDefinitions where selected.contains(definition.name) && blockErrors[definition.blockID] == nil {
            if Task.isCancelled { return }
            do {
                let expression = try engine.parse(definition.expression)
                let dependencies = try engine.regressionDependencies(expression, parameters: [])
                scalar.append(.init(blockID: definition.blockID, source: definition.expression, expression: expression,
                                    name: definition.name, parameters: nil, dependencies: dependencies,
                                    isGeometry: definition.isGeometry, diagnosticLabel: definition.diagnosticLabel))
            } catch {
                record(error, blockID: definition.blockID, label: definition.name, diagnostics: &diagnostics, blockErrors: &blockErrors)
            }
        }

        var pending = scalar + fits
        var unresolvedSymbols: [String: String] = [:]
        let expectedOutputs = Set(producers.keys).union(selected)
        // Explicit sources own these names. Clear stale document-variable
        // caches before resolving, then let the evaluator's actual lazy branch
        // semantics decide which dependencies are required.
        for name in expectedOutputs { engine.removeVariable(name: name); variables.removeValue(forKey: name) }
        while !pending.isEmpty {
            if Task.isCancelled { return }
            var remaining: [Work] = [], progressed = false
            for work in pending {
                if Task.isCancelled { return }
                do {
                    try Task.checkCancellation()
                    let result: EvaluatedMathValue
                    if let parameters = work.parameters {
                        let fit = try engine.regression(work.source, parameters: parameters)
                        result = .init(.regression(fit))
                        values[work.blockID] = result
                        // Validate the complete publication first. No partial
                        // set of coefficients survives an unsuccessful fit.
                        let bindings = try fit.parameterBindings()
                        for (name, coefficient) in bindings {
                            engine.setVariable(name: name, value: coefficient)
                            variables[name] = try coefficient.requireReal()
                        }
                    } else {
                        result = try engine.evaluated(work.expression)
                        if work.isGeometry { try WorkspaceGeometryBindings.validate(result.value) }
                        values[work.blockID] = result
                    }
                    if let name = work.name {
                        engine.setEvaluatedVariable(name: name, result: result)
                        if let real = try? result.value.requireReal() { variables[name] = real }
                        else { variables.removeValue(forKey: name) }
                    }
                    progressed = true
                } catch MathError.undefinedSymbol(let name) {
                    unresolvedSymbols[work.name ?? work.blockID.uuidString] = MathEngine.canonicalIdentifier(name)
                    remaining.append(work)
                } catch is CancellationError {
                    return
                } catch {
                    // The UI keeps the labeled diagnostic. Machine-facing
                    // operations also need the original typed range error.
                    if diagnostics.isEmpty, let math = error as? MathError, case .resourceLimit(let message) = math {
                        primaryResourceError = .resourceLimit(work.label + ": " + message)
                    }
                    record(error, blockID: work.blockID, label: work.label, value: values[work.blockID]?.value, diagnostics: &diagnostics, blockErrors: &blockErrors)
                    progressed = true
                }
            }
            if !progressed {
                let labels = remaining.map { work in
                    if let parameters = work.parameters { return parameters.joined(separator: ", ") }
                    return work.label
                }
                let cycle = MathError.domain("Unresolved or cyclic definitions/geometry/regressions: " + labels.joined(separator: "; "))
                for work in remaining {
                    let missing = unresolvedSymbols[work.name ?? work.blockID.uuidString]
                    let error: MathError = missing.map { expectedOutputs.contains($0) ? cycle : .undefinedSymbol($0) } ?? cycle
                    record(error, blockID: work.blockID, label: work.label, diagnostics: &diagnostics, blockErrors: &blockErrors)
                }
                break
            }
            pending = remaining
        }
    }

    private static func record(_ error: Error, blockID: UUID, label: String, value: MathValue? = nil,
                               diagnostics: inout [String], blockErrors: inout [UUID: BlockEvaluation]) {
        diagnostics.append(label + ": " + error.localizedDescription)
        blockErrors[blockID] = .init(text: value.map { WorkspaceEvaluator.display($0) } ?? "", value: value,
                                   error: error.localizedDescription, notes: value?.regressionValue?.notes ?? [])
    }
}
