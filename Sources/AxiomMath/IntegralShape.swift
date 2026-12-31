import Foundation

/// No integrand is sampled at an empty interval. Preserve the scalar zero
/// contract and derive a matrix zero only from declared shapes. Unknown
/// callbacks and changing matrix dimensions cannot justify a guessed size.
enum IntegralShape: Equatable {
    case scalar, integer(Int), truth(Bool), matrix(Int, Int), list([IntegralShape]), unknown

    var isScalar: Bool {
        switch self { case .scalar, .integer, .truth: return true; default: return false }
    }

    static func value(_ value: MathValue) -> Self {
        switch value {
        case .matrix(let matrix): return .matrix(matrix.rowCount, matrix.columnCount)
        case .exact(let q) where q.isInteger && q.numerator.decimalDigitCount <= 4:
            return q.numerator.int64Value.map { .integer(Int($0)) } ?? .scalar
        case .real(let number): return Int(exactly: number).map(Self.integer) ?? .scalar
        case .boolean(let value): return .truth(value)
        case .exact, .complex, .regressionParameter: return .scalar
        default: return .unknown
        }
    }

    static func common(_ shapes: [Self]) -> Self {
        guard let first = shapes.first else { return .unknown }
        if shapes.allSatisfy(\.isScalar) { return .scalar }
        return shapes.allSatisfy { $0 == first } ? first : .unknown
    }

    static func unary(_ op: String, _ child: Self) -> Self {
        if op == "not", case .truth(let value) = child { return .truth(!value) }
        if op == "+" { return child }
        return child.isScalar ? .scalar : child
    }

    static func binary(_ op: String, _ a: Self, _ b: Self) -> Self {
        if a.isScalar && b.isScalar { return .scalar }
        if op == "*" {
            if a.isScalar { return b }
            if b.isScalar { return a }
            if case .matrix(let r, let n) = a, case .matrix(let m, let c) = b, n == m { return .matrix(r, c) }
        }
        if op == "/" || op == "^", b.isScalar { return a }
        if op == "+" || op == "-", a == b { return a }
        return .unknown
    }

    static func standard(_ name: String, _ args: [Self]) -> Self {
        let lower = name.lowercased()
        switch lower {
        case "matrix", "identity", "zeros":
            if lower == "matrix", args.isEmpty { return .matrix(2, 2) }
            if args.count == 1, lower == "matrix" {
                if case .matrix = args[0] { return args[0] }
                guard case .list(let rows) = args[0], !rows.isEmpty else { return .unknown }
                var height = 0, width: Int?
                for row in rows {
                    guard case .list(let cells) = row, !cells.isEmpty else { return .unknown }
                    var rowHeight: Int?, rowWidth = 0
                    for cell in cells {
                        let r: Int, c: Int
                        if case .matrix(let m, let n) = cell { r = m; c = n }
                        else if cell.isScalar { r = 1; c = 1 }
                        else { return .unknown }
                        guard rowHeight == nil || rowHeight == r, rowWidth + c <= 1024 else { return .unknown }
                        rowHeight = r
                        rowWidth += c
                    }
                    guard let rowHeight, width == nil || width == rowWidth, height + rowHeight <= 1024 else { return .unknown }
                    height += rowHeight
                    width = rowWidth
                }
                return width.map { .matrix(height, $0) } ?? .unknown
            }
            if args.count == 1, lower != "matrix", case .integer(let size) = args[0], (1...1024).contains(size) {
                return .matrix(size, size)
            }
            if args.count == 2, lower != "identity", case .integer(let r) = args[0], case .integer(let c) = args[1],
               (1...1024).contains(r), (1...1024).contains(c) { return .matrix(r, c) }
            return .unknown
        case "transpose", "pseudoinverse":
            if args.count == 1, case .matrix(let r, let c) = args[0] { return .matrix(c, r) }
            return .unknown
        case "rref", "inverse": return args.count == 1 ? args[0] : .unknown
        case "matadd", "matsub", "matmul":
            guard args.count == 2 else { return .unknown }
            return binary(lower == "matmul" ? "*" : "+", standard("matrix", [args[0]]), standard("matrix", [args[1]]))
        case "det", "determinant", "trace", "rank": return .scalar
        case "matrixat": return args.count == 3 && args[1].isScalar && args[2].isScalar ? .scalar : .unknown
        case "matrixfor", "matrixrows", "matrixcolumns", "matrixslice": return .unknown
        default: return args.allSatisfy(\.isScalar) ? .scalar : .unknown
        }
    }
}

extension ExpressionEvaluator {
    func emptyIntegralShape(_ integrand: MathExpression, variable: String,
                            variables: [String: MathValue]) throws -> IntegralShape {
        var remaining = min(engine.options.maximumSteps, 100_000)
        func shape(_ expression: MathExpression, locals: [String: IntegralShape], globals: [String: IntegralShape],
                   depth: Int) throws -> IntegralShape {
            try Task.checkCancellation()
            remaining -= 1
            guard remaining >= 0, depth <= engine.options.maximumRecursionDepth else {
                throw MathError.resourceLimit("Zero-length integration shape exceeds the expression budget")
            }
            func child(_ value: MathExpression) throws -> IntegralShape {
                try shape(value, locals: locals, globals: globals, depth: depth + 1)
            }
            switch expression {
            case .number(let q): return .value(.exact(q))
            case .real(let x): return .value(.real(x))
            case .symbol(let name):
                if let value = locals[name] ?? globals[name] { return value }
                if name == "true" || name == "false" { return .truth(name == "true") }
                return .scalar
            case .unary(let op, let value): return try .unary(op, child(value))
            case .binary("^", let lhs, .symbol("T")):
                let base = try child(lhs)
                return base.isScalar ? .scalar : .standard("transpose", [base])
            case .binary(let op, let lhs, let rhs): return try .binary(op, child(lhs), child(rhs))
            case .list(let elements): return .list(try elements.map(child))
            case .piecewise(let branches, let fallback):
                var possibilities: [IntegralShape] = []
                for branch in branches {
                    if case .truth(let condition) = try child(branch.condition) {
                        if condition { return try .common(possibilities + [child(branch.value)]) }
                    } else { possibilities.append(try child(branch.value)) }
                }
                if let fallback { possibilities.append(try child(fallback)) }
                return .common(possibilities)
            case .call(let name, let arguments):
                if name == "builtin", case .symbol(let standard) = arguments.first {
                    return try .standard(standard, arguments.dropFirst().map(child))
                }
                if name == "if", arguments.count == 2 || arguments.count == 3 {
                    if case .truth(let condition) = try child(arguments[0]) {
                        if condition { return try child(arguments[1]) }
                        return arguments.count == 3 ? try child(arguments[2]) : .unknown
                    }
                    return try .common(arguments.dropFirst().map(child))
                }
                if name == "onDomain", arguments.count == 2 { return try child(arguments[1]) }
                if name == "with", arguments.count >= 3, arguments.count % 2 == 1 {
                    var context = locals, captured = globals
                    for i in stride(from: 1, to: arguments.count, by: 2) {
                        guard case .symbol(let name) = arguments[i] else { return .unknown }
                        let value = try child(arguments[i + 1])
                        context[name] = value
                        captured[name] = value
                    }
                    return try shape(arguments[0], locals: context, globals: captured, depth: depth + 1)
                }
                if engine.nativeFunctions[name] != nil { return .unknown }
                if let fn = engine.userFunctions[name] {
                    guard fn.parameters.count == arguments.count else { return .unknown }
                    let parameters = Dictionary(uniqueKeysWithValues: zip(fn.parameters, try arguments.map(child)))
                    return try shape(fn.expression, locals: parameters, globals: globals, depth: depth + 1)
                }
                return try .standard(name, arguments.map(child))
            }
        }
        var locals = variables.mapValues(IntegralShape.value)
        locals[variable] = .scalar
        return try shape(integrand, locals: locals, globals: globalBindings.mapValues(IntegralShape.value), depth: 0)
    }
}

extension ComponentEvaluationFrame {
    /// Inspect already compiled nodes without running a callback or looking
    /// at an arbitrary graph coordinate. A fresh result is derived per call.
    func emptyIntegralShape(_ root: Int) throws -> IntegralShape {
        var known: [Int: IntegralShape] = [:]
        func shape(_ index: Int, depth: Int) throws -> IntegralShape {
            if let cached = known[index] { return cached }
            try evaluator.consumeStep(depth: depth)
            func child(_ index: Int) throws -> IntegralShape { try shape(index, depth: depth + 1) }
            let node = nodes[index]
            let form: IntegralShape
            switch node.operation {
            case .literal(let value): form = .value(value)
            case .binding(let name, let path):
                form = path.isEmpty ? bindings[name].map(IntegralShape.value) ?? .scalar : .unknown
            case .slot: form = .scalar
            case .list(let values): form = .list(try values.map(child))
            case .required(_, let id): form = try child(id)
            case .unary(let op, let id): form = try .unary(op, child(id))
            case .binary(let op, let a, let b): form = try .binary(op, child(a), child(b))
            case .transposePower(let id, _):
                let base = try child(id)
                form = base.isScalar ? .scalar : .standard("transpose", [base])
            case .call(let name, let ids, let builtinOnly, _):
                if !builtinOnly && evaluator.engine.customFunctionNames.contains(name) { form = .unknown }
                else { form = try .standard(name, ids.map(child)) }
            case .choice(let branches, let fallback):
                form = try .common((branches.compactMap(\.value) + (fallback.map { [$0] } ?? [])).map(child))
            default: form = node.kind == .scalar ? .scalar : .unknown
            }
            known[index] = form
            return form
        }
        return try shape(root, depth: 0)
    }
}
