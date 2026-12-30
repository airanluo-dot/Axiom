import Foundation
import AxiomMath

extension AutomationService {
    func analyze(_ a: [String: JSONValue]) throws -> JSONValue {
        let engine = try engine(a), source = try a.string("expression"), variable = try a.string("variable", default: "x")
        let search = try interval(a, defaultLower: -10, defaultUpper: 10)
        let relation = WorkspacePlotter.relation(source)
        let body = relation?.lhs == "y" ? relation!.rhs : source
        let ast = try engine.parse(body)
        var requirements: [String] = []
        var denominators: [MathExpression] = []
        func scan(_ expression: MathExpression) {
            switch expression {
            case .binary("/", let left, let right): requirements.append("\(right) ≠ 0"); denominators.append(right); scan(left); scan(right)
            case .binary(_, let l, let r): scan(l); scan(r)
            case .unary(_, let value): scan(value)
            case .call(let name, let arguments):
                if let first = arguments.first {
                    if ["ln", "log", "log10", "log2"].contains(name) { requirements.append("\(first) > 0 (real domain)") }
                    if name == "sqrt" { requirements.append("\(first) ≥ 0 (real domain)") }
                    if ["asin", "acos", "arcsin", "arccos"].contains(name) { requirements.append("−1 ≤ \(first) ≤ 1 (real domain)") }
                    if ["tan", "sec"].contains(name) { requirements.append("cos(\(first)) ≠ 0") }
                    if ["csc", "cot"].contains(name) { requirements.append("sin(\(first)) ≠ 0") }
                }
                arguments.forEach(scan)
            case .list(let values): values.forEach(scan)
            case .piecewise(let branches, let otherwise):
                for branch in branches { scan(branch.condition); scan(branch.value) }
                if let otherwise { scan(otherwise) }
            default: break
            }
        }
        scan(ast)
        var result: [String: JSONValue] = [
            "expression": .string(body), "variable": .string(variable), "freeSymbols": try .from(ast.symbols.sorted()),
            "domainConditions": try .from(Array(Set(requirements)).sorted()),
            "domainConditionsComplete": .bool(false), "searchInterval": .array([.number(search.lowerBound), .number(search.upperBound)]),
            "classification": .string(relation != nil ? "relation" : ast.symbols.contains(variable) ? "function" : "constant"),
            "notes": .array([.string("Structural real-domain conditions are necessary constraints, not a complete domain proof. Numerical candidates are restricted to the specified interval.")])
        ]
        do { result["zeros"] = try .from(engine.solve(body + "=0", variable: variable, interval: search)) }
        catch { result["zerosDiagnostic"] = Self.errorValue(error) }
        do {
            let derivative = try engine.derivative(body, variable: variable)
            result["derivative"] = .string(derivative.description)
            let stationary = try engine.solve(derivative.description + "=0", variable: variable, interval: search)
            result["stationaryCandidates"] = try .from(stationary)
        } catch { result["derivativeDiagnostic"] = Self.errorValue(error) }
        var exclusions: [Double] = []
        for denominator in denominators {
            if let roots = try? engine.solve(denominator.description + "=0", variable: variable, interval: search).roots { exclusions += roots }
        }
        result["excludedCandidates"] = try .from(Array(Set(exclusions)).sorted())
        return .object(result)
    }
}

