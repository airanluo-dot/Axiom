import Foundation
import AxiomMath
import AxiomNumerics

extension AutomationService {
    func odeOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let method = try arguments.string("method", default: arguments["steps"] == nil ? "dormandPrince54" : "rk4")
        let context = try engine(arguments)
        if method == "rk4" {
            let unsupported = ["expressions", "initialState", "stateNames", "events", "absoluteTolerance", "relativeTolerance", "componentAbsoluteTolerances", "initialStep", "minimumStep", "maximumStep", "maximumSteps", "eventTimeTolerance", "eventValueTolerance", "maximumEventIterations"]
            guard unsupported.allSatisfy({ arguments[$0] == nil }), try arguments.string("variable", default: "x") == "x" else {
                throw AutomationError.invalidArgument("Fixed-step RK4 accepts only the scalar x/y equation; adaptive options and system/event data require method dormandPrince54")
            }
            return try .from(context.solveODE(arguments.string("expression"), initialX: arguments.number("x0", default: 0), initialY: arguments.number("y0"), endX: arguments.number("upper"), steps: arguments.integer("steps", default: 1000, range: 1...100_000)))
        }
        guard method == "dormandPrince54" || method == "adaptive", arguments["steps"] == nil else {
            throw AutomationError.invalidArgument("method must be dormandPrince54 (adaptive) or rk4; fixed steps cannot be combined with adaptive integration")
        }
        let timeName = try MathEngine.validatedIdentifier(arguments.string("variable", default: "x"))
        let sources: [String], names: [String], initialState: [Double]
        if arguments["expressions"] != nil {
            guard arguments["expression"] == nil, arguments["y0"] == nil,
                  let items = arguments["expressions"]?.arrayValue, !items.isEmpty, items.count <= 256,
                  let nameItems = arguments["stateNames"]?.arrayValue, nameItems.count == items.count else {
                throw AutomationError.invalidArgument("An ODE system needs 1...256 expressions, matching stateNames and initialState, without scalar expression/y0")
            }
            sources = try items.map { guard let text = $0.stringValue else { throw AutomationError.invalidArgument("ODE expressions must be strings") }; return text }
            names = try nameItems.map { guard let text = $0.stringValue else { throw AutomationError.invalidArgument("stateNames must be strings") }; return try MathEngine.validatedIdentifier(text) }
            initialState = try arguments.numbers("initialState")
        } else {
            guard arguments["initialState"] == nil, arguments["stateNames"] == nil else { throw AutomationError.invalidArgument("initialState/stateNames require the expressions system form") }
            sources = [try arguments.string("expression")]; names = ["y"]
            initialState = [try arguments.number("y0")]
        }
        guard names.count == initialState.count, Set(names).count == names.count,
              !names.contains(timeName), !MathEngine.builtinConstantNames.contains(timeName),
              !names.contains(where: MathEngine.builtinConstantNames.contains),
              !context.functionNames.contains(timeName), !names.contains(where: context.functionNames.contains) else {
            throw AutomationError.invalidArgument("ODE state names must be unique, match initialState, and be distinct from the independent variable, constants and functions")
        }
        let expressions = try sources.map(context.parse)
        let options = ODEOptions(
            absoluteTolerance: try arguments.number("absoluteTolerance", default: 1e-10),
            relativeTolerance: try arguments.number("relativeTolerance", default: 1e-8),
            componentAbsoluteTolerances: try arguments["componentAbsoluteTolerances"].map { _ in try arguments.numbers("componentAbsoluteTolerances") },
            initialStep: try arguments["initialStep"].map { _ in try arguments.number("initialStep") },
            minimumStep: try arguments.number("minimumStep", default: 0),
            maximumStep: try arguments["maximumStep"].map { _ in try arguments.number("maximumStep") },
            maximumSteps: try arguments.integer("maximumSteps", default: 100_000, range: 1...1_000_000),
            eventTimeTolerance: try arguments.number("eventTimeTolerance", default: 1e-10),
            eventValueTolerance: try arguments.number("eventValueTolerance", default: 1e-10),
            maximumEventIterations: try arguments.integer("maximumEventIterations", default: 100, range: 1...1000)
        )
        let events: [ODEEvent]
        if let supplied = arguments["events"] {
            guard let items = supplied.arrayValue, items.count <= 256 else { throw AutomationError.invalidArgument("events must be an array with at most 256 entries") }
            events = try items.enumerated().map { index, item in
                guard let fields = item.objectValue,
                      Set(fields.keys).isSubset(of: ["id", "expression", "direction", "terminal"]),
                      let direction = ODEEventDirection(rawValue: try fields.string("direction", default: "any")) else {
                    throw AutomationError.invalidArgument("Each event needs expression, optional id/terminal, and direction any, increasing or decreasing")
                }
                if let value = fields["terminal"], value.boolValue == nil { throw AutomationError.invalidArgument("An event's terminal field must be boolean") }
                let expression = try context.parse(fields.string("expression"))
                return ODEEvent(id: try fields.string("id", default: "event-\(index + 1)"), direction: direction, terminal: fields["terminal"]?.boolValue ?? false) { time, state in
                    var variables = Dictionary(uniqueKeysWithValues: zip(names, state))
                    variables[timeName] = time
                    return try context.evaluate(expression, variables: variables).requireReal()
                }
            }
        } else { events = [] }
        let result = try AdaptiveODE.solve(from: arguments.number("x0", default: 0), to: arguments.number("upper"), initialState: initialState, options: options, events: events) { time, state in
            var variables = Dictionary(uniqueKeysWithValues: zip(names, state))
            variables[timeName] = time
            return try expressions.map { expression in
                try Task.checkCancellation()
                return try context.evaluate(expression, variables: variables).requireReal()
            }
        }
        var output = try JSONValue.from(result).objectValue ?? [:]
        output["variable"] = .string(timeName)
        output["stateNames"] = .array(names.map(JSONValue.string))
        output["expressions"] = .array(sources.map(JSONValue.string))
        return .object(output)
    }
}
