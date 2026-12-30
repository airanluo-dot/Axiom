#if os(macOS)
import SwiftUI
import AppKit
import AxiomMath

/// Native Core Text typesetting uses the same AST as computation and export.
/// NSImage retains the drawing commands and works in SwiftUI ImageRenderer,
/// which would omit an embedded NSView from a mathematical note attachment.
struct MathFormulaDisplay: View {
    @Environment(\.colorScheme) private var colorScheme
    var expression: MathExpression
    var size: CGFloat = 18
    var inline = false
    var customFunctions: Set<String> = []

    var body: some View {
        Group {
            if let image = try? NativeFormulaTypesetter.image(expression, fontSize: size,
                                                              textColor: colorScheme == .dark ? .white : .black,
                                                              inline: inline, customFunctions: customFunctions) {
                Image(nsImage: image).renderingMode(.original).fixedSize()
            } else {
                // Preserve the established native representation for notation
                // the external renderer does not support. Never alter source.
                FallbackMathFormulaDisplay(expression: expression, size: size, customFunctions: customFunctions)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("公式 \(expression.description)")
    }
}

private struct FallbackMathFormulaDisplay: View {
    var expression: MathExpression
    var size: CGFloat = 18
    var depth = 0
    var customFunctions: Set<String> = []
    var forceBuiltin = false

    var body: some View { rendered }
    private var rendered: AnyView {
        switch expression {
        case .number(let value):
            if value.denominator.description != "1" {
                return AnyView(VStack(spacing: 2) {
                    text(value.numerator.description, scale: 0.9)
                    Rectangle().frame(height: 1)
                    text(value.denominator.description, scale: 0.9)
                }.fixedSize())
            }
            return AnyView(text(value.description))
        case .real(let value): return AnyView(text(String(value)))
        case .symbol(let name):
            if let divider = name.lastIndex(of: "_"), divider != name.startIndex, name.index(after: divider) != name.endIndex {
                return AnyView(HStack(alignment: .bottom, spacing: 0) {
                    text(String(name[..<divider])).padding(.bottom, size * 0.2)
                    text(String(name[name.index(after: divider)...]), scale: 0.7)
                })
            }
            return AnyView(text(["pi": "π", "tau": "τ", "theta": "θ", "phi": "φ", "rho": "ρ"][name] ?? name))
        case .unary(let op, let child):
            if op == "!" || op == "%" {
                return AnyView(HStack(spacing: 2) { childView(child, grouped: true); text(op) })
            }
            return AnyView(HStack(spacing: 2) { text(op); childView(child, grouped: true) })
        case .binary(let op, let left, let right):
            if op == "/" {
                return AnyView(VStack(spacing: 2) {
                    childView(left, scale: 0.93)
                    Rectangle().frame(height: 1)
                    childView(right, scale: 0.93)
                }.fixedSize().padding(.horizontal, 2))
            }
            if op == "^" {
                return AnyView(HStack(alignment: .top, spacing: 1) {
                    childView(left, grouped: true).padding(.top, size * 0.3)
                    childView(right, scale: 0.7)
                })
            }
            return AnyView(HStack(spacing: 4) {
                childView(left, grouped: needsGrouping(left, relativeTo: op, right: false))
                text(["*": "·", "<=": "≤", ">=": "≥", "!=": "≠"][op] ?? op)
                childView(right, grouped: needsGrouping(right, relativeTo: op, right: true))
            })
        case .call(let name, let arguments):
            if name == "builtin", let first = arguments.first, case .symbol(let standard) = first,
               ["sqrt", "matrix"].contains(standard) {
                return AnyView(FallbackMathFormulaDisplay(expression: .call(standard, Array(arguments.dropFirst())), size: size,
                                                          depth: depth, customFunctions: customFunctions, forceBuiltin: true))
            }
            if name == "point", arguments.count == 2 || arguments.count == 3 {
                return AnyView(HStack(spacing: 2) { text("("); argumentList(arguments); text(")") })
            }
            if name == "member", arguments.count >= 2, case .symbol(let member) = arguments[1] {
                return AnyView(HStack(spacing: 2) {
                    childView(arguments[0], grouped: true)
                    text("." + member)
                    if arguments.count > 2 { text("("); argumentList(Array(arguments.dropFirst(2))); text(")") }
                })
            }
            if name == "matrix", (forceBuiltin || !customFunctions.contains(name)), arguments.count == 1, let rows = matrixRows(arguments[0]) {
                return AnyView(HStack(spacing: 4) {
                    MatrixBracket(left: true).stroke(lineWidth: 1).frame(width: 5)
                    Grid(horizontalSpacing: 12, verticalSpacing: 6) {
                        ForEach(rows.indices, id: \.self) { row in
                            GridRow { ForEach(rows[row].indices, id: \.self) { column in childView(rows[row][column]) } }
                        }
                    }
                    MatrixBracket(left: false).stroke(lineWidth: 1).frame(width: 5)
                }.fixedSize())
            }
            if name == "sqrt", (forceBuiltin || !customFunctions.contains(name)), arguments.count == 1 {
                return AnyView(HStack(spacing: 0) {
                    text("√", scale: 1.35)
                    VStack(spacing: 1) {
                        Rectangle().frame(height: 1)
                        childView(arguments[0])
                    }.fixedSize()
                })
            }
            return AnyView(HStack(spacing: 2) {
                text(forceBuiltin ? "builtin" : name); text("(")
                argumentList(forceBuiltin ? [MathExpression.symbol(name)] + arguments : arguments)
                text(")")
            })
        case .list(let values):
            return AnyView(HStack(spacing: 2) { text("["); argumentList(values); text("]") })
        case .piecewise(let branches, let otherwise):
            return AnyView(HStack(spacing: 6) {
                text("{", scale: CGFloat(max(2, branches.count)))
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(branches.indices, id: \.self) { index in
                        GridRow {
                            childView(branches[index].value)
                            childView(branches[index].condition, scale: 0.8)
                        }
                    }
                    if let otherwise { GridRow { childView(otherwise); text("otherwise", scale: 0.7) } }
                }
            })
        }
    }

    private func text(_ value: String, scale: CGFloat = 1) -> some View {
        Text(value).font(.system(size: size * scale, design: .serif)).fixedSize()
    }
    private func matrixRows(_ expression: MathExpression) -> [[MathExpression]]? {
        guard case .list(let values) = expression else { return nil }
        let rows = values.compactMap { value -> [MathExpression]? in
            if case .list(let entries) = value { return entries }; return nil
        }
        guard !rows.isEmpty, rows.count == values.count, let count = rows.first?.count,
              count > 0, rows.allSatisfy({ $0.count == count }) else { return nil }
        return rows
    }
    private func childView(_ value: MathExpression, scale: CGFloat = 1, grouped: Bool = false) -> some View {
        HStack(spacing: 1) {
            if grouped { text("(") }
            FallbackMathFormulaDisplay(expression: value, size: size * scale, depth: depth + 1, customFunctions: customFunctions)
            if grouped { text(")") }
        }
    }
    private func argumentList(_ values: [MathExpression]) -> some View {
        HStack(spacing: 3) {
            ForEach(values.indices, id: \.self) { index in
                if index > 0 { text(",") }
                childView(values[index])
            }
        }
    }
    private func needsGrouping(_ child: MathExpression, relativeTo op: String, right: Bool) -> Bool {
        guard case .binary(let childOperator, _, _) = child else { return false }
        let levels = ["=": 0, "<": 0, ">": 0, "<=": 0, ">=": 0, "!=": 0, "+": 1, "-": 1, "*": 2, "/": 2, "^": 3]
        let childLevel = levels[childOperator] ?? 0, parentLevel = levels[op] ?? 0
        return childLevel < parentLevel || (right && childLevel == parentLevel && ["-", "/"].contains(op))
    }
}

private struct MatrixBracket: Shape {
    var left: Bool
    func path(in rect: CGRect) -> Path {
        Path { path in
            let outer = left ? rect.minX : rect.maxX, inner = left ? rect.maxX : rect.minX
            path.move(to: CGPoint(x: inner, y: rect.minY))
            path.addLine(to: CGPoint(x: outer, y: rect.minY))
            path.addLine(to: CGPoint(x: outer, y: rect.maxY))
            path.addLine(to: CGPoint(x: inner, y: rect.maxY))
        }
    }
}
#endif
