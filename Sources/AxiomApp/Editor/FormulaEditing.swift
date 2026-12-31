import Foundation
import AxiomMath

struct FormulaTextSelection: Equatable, Sendable {
    var id: UUID
    /// UTF-16, matching NSTextInputClient. Mutations require whole characters.
    var range: NSRange
}

enum FormulaGridEdit: Equatable, Sendable {
    case rowBefore, rowAfter, columnBefore, columnAfter, deleteRow, deleteColumn, otherwise
}

enum FormulaEditError: Error, LocalizedError {
    case staleSelection, invalidTextBoundary, invalidStructure, finalRowOrColumn, sizeLimit
    var errorDescription: String? {
        switch self {
        case .staleSelection: return "公式选区已变更，请重新选择插入位置。"
        case .invalidTextBoundary: return "选区须位于完整字符的边界。"
        case .invalidStructure: return "此编辑操作不适用于当前公式结构。"
        case .finalRowOrColumn: return "矩阵或分段函数须至少保留一行，矩阵须至少保留一列。"
        case .sizeLimit: return "一个公式结构最多支持 256 行或列和 4096 个单元。"
        }
    }
}

extension FormulaTree {
    func node(id: UUID) -> FormulaTree? { path(to: id).flatMap { node(at: $0) } }

    /// A complete shortcut at the caret (or selected exactly) can be
    /// expanded by an explicit matrix command. Never eat part of a longer
    /// identifier, an existing call, or a split UTF-16 character.
    func matrixShortcut(at selection: FormulaTextSelection?) -> (shortcut: MatrixShortcut, selection: FormulaTextSelection)? {
        guard let selection, let field = node(id: selection.id), field.kind == .atom,
              let selected = try? Self.characterRange(selection.range, in: field.text) else { return nil }
        let text = field.text
        let end = selected.upperBound
        var start = selected.lowerBound
        if selected.isEmpty {
            let prefix = text[..<end]
            let length = prefix.hasSuffix("matrix") ? 6 : 3
            guard let lower = text.index(end, offsetBy: -length, limitedBy: text.startIndex) else { return nil }
            start = lower
        }
        guard let shortcut = MatrixShortcut(String(text[start..<end])) else { return nil }
        func partOfName(_ character: Character) -> Bool {
            character.isLetter || character.isNumber || character == "_" || character == "'"
        }
        if let before = text[..<start].last, partOfName(before) || before == "\\" { return nil }
        if let after = text[end...].first, partOfName(after) { return nil }
        if text[end...].first == ".", text[end...].dropFirst().first?.isNumber == true { return nil }
        if text[end...].first(where: { !$0.isWhitespace }) == "(" { return nil }
        return (shortcut, FormulaTextSelection(id: field.id, range: NSRange(start..<end, in: text)))
    }

    /// A structure is selected as a whole at a slot boundary. This avoids
    /// presenting a disjoint selection as if numerator and denominator were
    /// ordinary consecutive characters with no mathematical boundary.
    func enclosingStructure(of id: UUID) -> UUID? {
        guard let path = path(to: id), !path.isEmpty else { return nil }
        for count in (0..<path.count).reversed() {
            guard let candidate = node(at: Array(path.prefix(count))) else { continue }
            if ![.atom, .row].contains(candidate.kind) { return candidate.id }
        }
        return self.id == id ? nil : self.id
    }

    func commonStructure(_ a: UUID, _ b: UUID) -> UUID? {
        guard let first = path(to: a), let second = path(to: b) else { return nil }
        var shared: [Int] = []
        for (left, right) in zip(first, second) {
            guard left == right else { break }; shared.append(left)
        }
        return node(at: shared)?.id
    }

    /// Selected text becomes the first operand. With a caret, an empty
    /// structure is inserted exactly there; neighboring text is not consumed.
    mutating func insertTemplate(_ kind: Kind, at selection: FormulaTextSelection?, wrapping selectedNode: UUID? = nil,
                                customFunctions: Set<String> = []) throws -> FormulaNavigationTarget {
        if let selectedNode {
            guard node(id: selectedNode) != nil, let focus = wrap(id: selectedNode, kind: kind, customFunctions: customFunctions) else { throw FormulaEditError.staleSelection }
            return FormulaNavigationTarget(id: focus, caret: .start)
        }
        let insertion: FormulaTextSelection
        if let selection { insertion = selection }
        else {
            guard let last = atomIDs.last, let node = node(id: last) else { throw FormulaEditError.staleSelection }
            insertion = FormulaTextSelection(id: last, range: NSRange(location: node.text.utf16.count, length: 0))
        }
        guard let current = node(id: insertion.id), current.kind == .atom else { throw FormulaEditError.staleSelection }
        if kind == .matrix, let expansion = matrixShortcut(at: insertion) {
            let grid = FormulaTree.fromSource(expansion.shortcut.source, customFunctions: customFunctions)
            guard grid.kind == .matrix, let first = grid.firstAtomID else { throw FormulaEditError.invalidStructure }
            _ = try insert(grid, at: expansion.selection)
            return FormulaNavigationTarget(id: first, caret: .selectAll)
        }
        let range = try Self.characterRange(insertion.range, in: current.text)
        var template = FormulaTree.template(kind, customFunctions: customFunctions)
        let selected = String(current.text[range])
        if !selected.isEmpty {
            switch kind {
            case .atom: template = .atom(selected)
            case .matrix, .cases: template.children[0].children[0] = .atom(selected)
            default: template.children[0] = .atom(selected)
            }
        }
        guard let target = template.firstEmptyAtomID ?? template.firstAtomID else { throw FormulaEditError.invalidStructure }
        let replacement = FormulaTree(kind: .row, children: [
            .atom(String(current.text[..<range.lowerBound])), template, .atom(String(current.text[range.upperBound...]))
        ])
        guard replace(id: insertion.id, with: replacement) else { throw FormulaEditError.staleSelection }
        return FormulaNavigationTarget(id: target, caret: .start)
    }

    /// Paste and structural replacement share one pure mutation. This permits
    /// a single document history operation, including an entire matrix paste.
    mutating func insert(_ replacement: FormulaTree, at selection: FormulaTextSelection?, replacing selectedNode: UUID? = nil) throws -> FormulaNavigationTarget {
        if let selectedNode {
            guard replace(id: selectedNode, with: replacement), let atom = replacement.atomIDs.last else { throw FormulaEditError.staleSelection }
            return FormulaNavigationTarget(id: atom, caret: .end)
        }
        guard let selection, let current = node(id: selection.id), current.kind == .atom else { throw FormulaEditError.staleSelection }
        let range = try Self.characterRange(selection.range, in: current.text)
        let suffix = FormulaTree.atom(String(current.text[range.upperBound...]))
        let content = FormulaTree(kind: .row, children: [.atom(String(current.text[..<range.lowerBound])), replacement, suffix])
        guard replace(id: selection.id, with: content) else { throw FormulaEditError.staleSelection }
        return FormulaNavigationTarget(id: suffix.id, caret: .start)
    }

    /// Indexes follow the focused cell, so inserting a column does not merely
    /// append at the far edge. Unaffected cell IDs and values remain stable.
    mutating func editGrid(_ operation: FormulaGridEdit, nodeID: UUID, focusedAtom: UUID?) throws -> FormulaNavigationTarget {
        guard let path = path(to: nodeID), var grid = node(at: path), [.matrix, .cases].contains(grid.kind), !grid.children.isEmpty else { throw FormulaEditError.invalidStructure }
        let focusPath = focusedAtom.flatMap { grid.path(to: $0) } ?? []
        let row = min(focusPath.first ?? (grid.children.count - 1), grid.children.count - 1)
        let column = focusPath.count > 1 ? focusPath[1] : 0
        var targetRow = row, targetColumn = column
        let width = grid.children.first?.children.count ?? 0
        guard width > 0 else { throw FormulaEditError.invalidStructure }
        switch operation {
        case .rowBefore, .rowAfter:
            let otherwiseIndex = grid.kind == .cases ? grid.children.firstIndex(where: { $0.children.count == 1 }) : nil
            let index = min(row + (operation == .rowAfter ? 1 : 0), otherwiseIndex ?? grid.children.count)
            let count = grid.kind == .matrix ? width : 2
            grid.children.insert(FormulaTree(kind: .row, children: (0..<count).map { _ in .atom() }), at: index)
            targetRow = index; targetColumn = 0
        case .columnBefore, .columnAfter:
            guard grid.kind == .matrix else { throw FormulaEditError.invalidStructure }
            let index = min(column + (operation == .columnAfter ? 1 : 0), width)
            for r in grid.children.indices { grid.children[r].children.insert(.atom(), at: index) }
            targetColumn = index
        case .deleteRow:
            guard grid.children.count > 1 else { throw FormulaEditError.finalRowOrColumn }
            grid.children.remove(at: row); targetRow = min(row, grid.children.count - 1)
        case .deleteColumn:
            guard grid.kind == .matrix else { throw FormulaEditError.invalidStructure }
            guard width > 1 else { throw FormulaEditError.finalRowOrColumn }
            let index = min(column, width - 1)
            for r in grid.children.indices { grid.children[r].children.remove(at: index) }
            targetColumn = min(index, width - 2)
        case .otherwise:
            guard grid.kind == .cases, !grid.children.contains(where: { $0.children.count == 1 }) else { throw FormulaEditError.invalidStructure }
            grid.children.append(FormulaTree(kind: .row, children: [.atom()]))
            targetRow = grid.children.count - 1; targetColumn = 0
        }
        guard grid.children.count <= 256, grid.children.allSatisfy({ $0.children.count <= 256 }), grid.children.reduce(0, { $0 + $1.children.count }) <= 4096 else { throw FormulaEditError.sizeLimit }
        targetColumn = min(targetColumn, grid.children[targetRow].children.count - 1)
        guard let focus = grid.children[targetRow].children[targetColumn].firstAtomID, replace(id: nodeID, with: grid) else { throw FormulaEditError.invalidStructure }
        return FormulaNavigationTarget(id: focus, caret: .start)
    }

    private static func characterRange(_ range: NSRange, in text: String) throws -> Range<String.Index> {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0,
              range.location <= text.utf16.count, range.length <= text.utf16.count - range.location,
              let result = Range(range, in: text),
              result.lowerBound == text.endIndex || text.indices.contains(result.lowerBound),
              result.upperBound == text.endIndex || text.indices.contains(result.upperBound) else { throw FormulaEditError.invalidTextBoundary }
        return result
    }
}
