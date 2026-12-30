import Foundation
import AxiomMath

extension AutomationService {
    func analyze(_ a: [String: JSONValue]) throws -> JSONValue {
        let context = try engine(a), source = try a.string("expression")
        let variable = try a.string("variable", default: "x")
        let search = try interval(a, defaultLower: -10, defaultUpper: 10)
        let comparisons: [String]
        if let input = a["compareExpressions"] {
            guard let values = input.arrayValue, values.count <= 32 else { throw AutomationError.invalidArgument("compareExpressions must contain at most 32 function expressions") }
            comparisons = try values.map { item in
                guard let text = item.stringValue else { throw AutomationError.invalidArgument("Every comparison must be a function expression string") }
                return text
            }
        } else { comparisons = [] }
        return try .from(FunctionFeatureAnalyzer.analyze(source, engine: context, variable: variable, interval: search,
            comparisons: comparisons, maximumPoints: a.integer("maximumPoints", default: 256, range: 1...4096)))
    }
}
