import XCTest
import AxiomMath
import AxiomDocument
@testable import AxiomAutomation

final class EquationSystemTests: XCTestCase {
    private func solve(_ equations: [String], _ unknowns: [String] = ["x", "y"], initial: [Double]? = nil,
                       functions: [UserFunctionSource] = []) throws -> JSONValue {
        var arguments: [String: JSONValue] = ["equations": try .from(equations), "unknowns": try .from(unknowns)]
        if let initial { arguments["initial"] = try .from(initial) }
        if !functions.isEmpty { arguments["functions"] = try .from(functions) }
        return try AutomationService().execute(.init(operation: "solve.system", arguments: arguments))
    }
    private var ignoredArgument: [UserFunctionSource] { [.init(name: "f", parameters: ["t"], expression: "1")] }
    private func parameterBindings(_ result: JSONValue, _ values: [Int64]) throws -> [String: MathValue] {
        let names = try result["solutionSet"]["parameters"].decode([String].self)
        XCTAssertEqual(names.count, values.count)
        return Dictionary(uniqueKeysWithValues: zip(names, values.map(MathValue.integer)))
    }
    private func checkedGuards(_ result: JSONValue, values: [Int64], functions: [UserFunctionSource]) throws -> [MathValue] {
        var engine = MathEngine(); try engine.defineAll(functions)
        let bindings = try parameterBindings(result, values)
        return try result["solutionSet"]["parameterGuards"].decode([String].self).map { try engine.evaluate($0, bindings: bindings) }
    }
    func testAffineEquationsKeepFractionsAndDistinguishSolutionSets() throws {
        let unique = try solve(["x+y=1/3", "x-y=1/5"])
        XCTAssertEqual(unique["status"], .string("unique"))
        XCTAssertEqual(try unique["solution"]["x"].decode(MathValue.self), .exact(try Rational(4, 15)))
        XCTAssertEqual(unique["isComplete"], .bool(true))
        let infinite = try solve(["x+y=1", "2*x+2*y=2"])
        XCTAssertEqual(infinite["status"], .string("infinite"))
        XCTAssertEqual(try infinite["nullspaceBasis"].decode([[MathValue]].self), [[.integer(-1), .integer(1)]])
        XCTAssertEqual(try solve(["x+y=1", "2*x+2*y=3"])["status"], .string("none"))
    }
    func testUnicodeAliasesAndSharedFunctionsUseOneEquationContext() throws {
        let document = WorkspaceDocument(blocks: [MathBlock(source: "f(t)=2*t+1")])
        let output = try AutomationService().execute(.init(operation: "solve.system", arguments: ["document": .from(document), "equations": .from(["f(θ)+y=5", "theta-y=1"]), "unknowns": .from(["θ", "y"])]))
        XCTAssertEqual(try output["solution"]["theta"].decode(MathValue.self), .exact(try Rational(5, 3)))
        XCTAssertThrowsError(try solve(["theta=1"], ["θ", "theta"]))
    }
    func testVariableDenominatorsAndFailedSearchNeverBecomeNoSolutionProofs() throws {
        XCTAssertThrowsError(try solve(["(x^2-1)/(x-1)=2"], ["x"]))
        let notRoot = try solve(["x^2+1=0"], ["x"], initial: [0])
        XCTAssertEqual(notRoot["status"], .string("undetermined"))
        XCTAssertEqual(notRoot["verifiedWithinTolerance"], .bool(false))
        let circle = try solve(["x^2+y^2=5", "x-y=1"], initial: [1.8, 0.8])
        XCTAssertEqual(circle["status"], .string("candidate"))
        XCTAssertEqual(circle["solution"]["x"].numberValue ?? 0, 2, accuracy: 1e-7)
        XCTAssertEqual(circle["solution"]["y"].numberValue ?? 0, 1, accuracy: 1e-7)
        XCTAssertEqual(circle["isComplete"], .bool(false))
    }
    func testEagerUnusedArgumentRestrictsTheWholeInfiniteFamily() throws {
        let output = try solve(["f(1/x)=1", "x+y=1"], functions: ignoredArgument)
        XCTAssertEqual(output["status"], .string("infinite"))
        XCTAssertEqual(output["isComplete"], .bool(true))
        XCTAssertEqual(output["solution"], .null)
        XCTAssertEqual(output["particularSolution"], .null)
        XCTAssertEqual(output["nullspaceBasis"], .null)
        XCTAssertEqual(output["solutionSet"]["kind"], .string("guarded-affine"))
        XCTAssertEqual(try output["solutionSet"]["basis"].decode([[MathValue]].self), [[.integer(-1), .integer(1)]])
        XCTAssertEqual(output["solutionSet"]["domainClassificationComplete"], .bool(true))
        XCTAssertEqual(output["solutionSet"]["domainClassification"], .string("nonempty"))
        let conditions = try output["solutionSet"]["parameterConditions"].decode([String].self)
        XCTAssertEqual(conditions.count, 1)
        let engine = MathEngine()
        XCTAssertEqual(try engine.evaluate(conditions[0], bindings: parameterBindings(output, [1])), .boolean(false))
        XCTAssertEqual(try engine.evaluate(conditions[0], bindings: parameterBindings(output, [0])), .boolean(true))
        XCTAssertEqual(try checkedGuards(output, values: [0], functions: ignoredArgument), [.integer(1), .integer(1)])
        XCTAssertThrowsError(try checkedGuards(output, values: [1], functions: ignoredArgument)) { XCTAssertEqual($0 as? MathError, .divisionByZero) }
    }
    func testExcludedAffineOriginIsNotPresentedAsAValidParticularSolution() throws {
        let output = try solve(["f(1/x)=1", "x+y=0"], functions: ignoredArgument)
        XCTAssertEqual(output["status"], .string("infinite"))
        XCTAssertEqual(output["isComplete"], .bool(true))
        XCTAssertEqual(try output["solutionSet"]["affineOrigin"].decode(MathValue.self), .list([.integer(0), .integer(0)]))
        XCTAssertEqual(output["solution"], .null)
        XCTAssertThrowsError(try checkedGuards(output, values: [0], functions: ignoredArgument))
        XCTAssertEqual(try checkedGuards(output, values: [1], functions: ignoredArgument), [.integer(1), .integer(1)])
    }
    func testUniqueAndInconsistentSystemsCheckOriginalEagerArguments() throws {
        let rejected = try solve(["f(1/x)=1", "x=0"], ["x"], functions: ignoredArgument)
        XCTAssertEqual(rejected["status"], .string("none"))
        XCTAssertEqual(rejected["isComplete"], .bool(true))
        XCTAssertEqual(rejected["solution"], .null)
        XCTAssertEqual(rejected["particularSolution"], .null)
        XCTAssertEqual(try rejected["rejectedAffineCandidate"].decode(MathValue.self), .list([.integer(0)]))
        let accepted = try solve(["f(1/x)=1", "x=2"], ["x"], functions: ignoredArgument)
        XCTAssertEqual(accepted["status"], .string("unique"))
        XCTAssertEqual(try accepted["solution"]["x"].decode(MathValue.self), .integer(2))
        XCTAssertEqual(try solve(["f(1/x)=1", "x=0", "x=1"], ["x"], functions: ignoredArgument)["status"], .string("none"))
    }
    func testGloballyUndefinedIgnoredArgumentsProduceAnEmptySet() throws {
        for expression in ["0/0", "1/(x-x)"] {
            let output = try solve(["f(\(expression))=1", "x+y=1"], functions: ignoredArgument)
            XCTAssertEqual(output["status"], .string("none"), expression)
            XCTAssertEqual(output["isComplete"], .bool(true), expression)
            XCTAssertEqual(output["solutionSet"]["domainClassification"], .string("empty"), expression)
            XCTAssertEqual(output["solution"], .null, expression)
        }
    }
    func testNestedIgnoredArgumentsAndFreeFunctionGlobalsKeepTheirScope() throws {
        let nested = ignoredArgument + [.init(name: "g", parameters: ["u"], expression: "1")]
        let output = try solve(["f(g(1/(x-y)))=1", "x+y=2"], functions: nested)
        XCTAssertEqual(output["status"], .string("infinite"))
        XCTAssertThrowsError(try checkedGuards(output, values: [1], functions: nested))
        XCTAssertEqual(try checkedGuards(output, values: [0], functions: nested), [.integer(1), .integer(1)])

        let scoped: [UserFunctionSource] = [
            .init(name: "f", parameters: ["t"], expression: "g(t)"),
            .init(name: "g", parameters: ["u"], expression: "h(1/(x-1))"),
            .init(name: "h", parameters: ["v"], expression: "1")
        ]
        let global = try solve(["f(y)=1", "x+y=1"], functions: scoped)
        XCTAssertEqual(global["status"], .string("infinite"))
        // No x/y bindings are supplied here: the serialized `with` must also
        // bind globals looked up inside the original nested function bodies.
        XCTAssertEqual(try checkedGuards(global, values: [1], functions: scoped), [.integer(1), .integer(1)])
        XCTAssertThrowsError(try checkedGuards(global, values: [0], functions: scoped))
    }
    func testComplexIntermediateDomainIsNotReplacedByRealSquareRootRestrictions() throws {
        let output = try solve(["f(sqrt(x))=1", "x+y=1"], functions: ignoredArgument)
        XCTAssertEqual(output["status"], .string("conditional"))
        XCTAssertEqual(output["isComplete"], .bool(false))
        XCTAssertEqual(output["solutionSet"]["isExactCharacterization"], .bool(true))
        XCTAssertEqual(try output["solutionSet"]["domainConditions"].decode([String].self), [])
        // y=2 gives x=-1. The actual evaluator accepts sqrt(-1) as a complex
        // intermediate, and f ignores its value after eagerly evaluating it.
        XCTAssertEqual(try checkedGuards(output, values: [2], functions: ignoredArgument), [.integer(1), .integer(1)])
        let unique = try solve(["f(sqrt(x))=1", "x=-1"], ["x"], functions: ignoredArgument)
        XCTAssertEqual(unique["status"], .string("unique"))
        XCTAssertEqual(try unique["solution"]["x"].decode(MathValue.self), .integer(-1))
        let fixed = try solve(["f(sqrt(-1))=1", "x+y=1"], functions: ignoredArgument)
        XCTAssertEqual(fixed["status"], .string("infinite"))
        XCTAssertEqual(fixed["isComplete"], .bool(true))
    }
    func testRationalDomainProofRetainsCancelledPolesAndZeroPowers() throws {
        for argument in ["1/(x*x-1)", "(x*x-1)/(x-1)", "(x-1)^0"] {
            let output = try solve(["f(\(argument))=1"], ["x"], functions: ignoredArgument)
            XCTAssertEqual(output["status"], .string("infinite"), argument)
            XCTAssertEqual(output["isComplete"], .bool(true), argument)
            XCTAssertEqual(try checkedGuards(output, values: [2], functions: ignoredArgument), [.integer(1)], argument)
            XCTAssertThrowsError(try checkedGuards(output, values: [1], functions: ignoredArgument), argument)
        }
    }
    func testSeveralAffineExclusionsAreProvenWithoutSamplingAParticularPoint() throws {
        let output = try solve(["f(1/(x+y))+f(1/(y-z))=2", "x+y+z=1"], ["x", "y", "z"], functions: ignoredArgument)
        XCTAssertEqual(output["status"], .string("infinite"))
        XCTAssertEqual(output["isComplete"], .bool(true))
        XCTAssertEqual(try output["solutionSet"]["parameters"].decode([String].self).count, 2)
        XCTAssertEqual(try output["solutionSet"]["parameterConditions"].decode([String].self).count, 2)
        XCTAssertEqual(output["solutionSet"]["domainClassificationComplete"], .bool(true))
    }
    func testOnDomainAndFreshParameterNamesPreserveExecutableGuards() throws {
        let output = try solve(["onDomain(1/x,1)=1", "x+__axiom_system_t1=1"], ["x", "__axiom_system_t1"])
        let parameters = try output["solutionSet"]["parameters"].decode([String].self)
        XCTAssertFalse(parameters.contains("__axiom_system_t1"))
        XCTAssertEqual(output["status"], .string("infinite"))
        XCTAssertEqual(try checkedGuards(output, values: [0], functions: []), [.integer(1), .integer(1)])
        XCTAssertThrowsError(try checkedGuards(output, values: [1], functions: []))
    }
    func testResourceErrorsAndNativeDispatchAreNotDomainProofs() throws {
        XCTAssertThrowsError(try solve(["f(2^100001)=1", "x+y=1"], functions: ignoredArgument)) {
            guard case MathError.resourceLimit = $0 else { return XCTFail("Expected resource limit, received \($0)") }
        }
        var engine = MathEngine()
        try engine.define(name: "f", parameters: ["t"], expression: "1")
        engine.registerFunction(name: "f") { _ in .integer(2) }
        var compiler = AffineSystemCompiler(engine: engine, unknowns: ["x"])
        XCTAssertEqual(try compiler.compile(engine.parse("f(0)")).constant, .integer(2))
        let builtin = try solve(["builtin(sqrt,4)*x=4"], ["x"], functions: [.init(name: "sqrt", parameters: ["t"], expression: "t+1")])
        XCTAssertEqual(try builtin["solution"]["x"].decode(MathValue.self), .integer(2))
    }
    func testMachineDescriptorPublishesGuardedResultContract() throws {
        let descriptor = try XCTUnwrap(AutomationService().toolDescriptors.first { $0.name == "solve.system" })
        let schema = try XCTUnwrap(descriptor.outputSchema)
        XCTAssertTrue(try schema["properties"]["status"]["enum"].decode([String].self).contains("conditional"))
        XCTAssertEqual(schema["properties"]["solutionSet"]["properties"]["parameterGuards"]["type"], .string("array"))
        let encoded = try JSONValue.from(descriptor)
        XCTAssertEqual(encoded["outputSchema"], schema)
        let old = ToolDescriptor(name: "old", title: "Old descriptor", description: "Compatibility", inputSchema: .object([:]))
        XCTAssertNil(try JSONValue.from(old).decode(ToolDescriptor.self).outputSchema)
    }
}
