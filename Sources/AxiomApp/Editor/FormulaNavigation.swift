import Foundation

enum FormulaNavigationDirection: Equatable, Sendable { case left, right, up, down, next, previous }
enum FormulaCaretPosition: Equatable, Sendable { case start, end, selectAll, offset(Int) }
struct FormulaNavigationTarget: Equatable, Sendable { var id: UUID; var caret: FormulaCaretPosition }

extension FormulaTree {
    var atomIDs: [UUID] { kind == .atom ? [id] : children.flatMap(\.atomIDs) }

    func navigationTarget(from atom: UUID, direction: FormulaNavigationDirection, caretOffset: Int) -> FormulaNavigationTarget? {
        let all = atomIDs
        guard let index = all.firstIndex(of: atom) else { return nil }
        func horizontal(_ id: UUID, caret: FormulaCaretPosition) -> FormulaNavigationTarget {
            // Tabbing into an initial zero cell should replace that value on
            // typing. Ordinary arrow movement still positions a text caret.
            if direction == .next || direction == .previous, let path = path(to: id), path.count >= 2,
               node(at: Array(path.dropLast(2)))?.kind == .matrix, node(at: path)?.text == "0" {
                return FormulaNavigationTarget(id: id, caret: .selectAll)
            }
            return FormulaNavigationTarget(id: id, caret: caret)
        }
        switch direction {
        case .left, .previous:
            return index > 0 ? horizontal(all[index - 1], caret: .end) : nil
        case .right, .next:
            return index + 1 < all.count ? horizontal(all[index + 1], caret: .start) : nil
        case .up, .down:
            guard let path = path(to: atom) else { return nil }
            let down = direction == .down
            for depth in path.indices.reversed() {
                guard let ancestor = node(at: Array(path.prefix(depth))) else { continue }
                let branch = path[depth]
                var target: FormulaTree?
                switch ancestor.kind {
                case .fraction, .subscripted:
                    if down && branch == 0 { target = ancestor.children[safe: 1] }
                    if !down && branch == 1 { target = ancestor.children[safe: 0] }
                case .power, .indexedRoot:
                    if !down && branch == 0 { target = ancestor.children[safe: 1] }
                    if down && branch == 1 { target = ancestor.children[safe: 0] }
                case .matrix, .cases:
                    let row = branch + (down ? 1 : -1)
                    if path.count > depth + 1, let destinationRow = ancestor.children[safe: row] {
                        target = destinationRow.children[safe: path[depth + 1]]
                    }
                default: break
                }
                if let target, let destination = target.atomIDs.first {
                    return FormulaNavigationTarget(id: destination, caret: .offset(caretOffset))
                }
            }
            return nil
        }
    }

    /// Reusing nodes prevents an external value/undo refresh from recreating
    /// otherwise identical native text views and losing their selections.
    mutating func reusePresentationIdentity(from previous: FormulaTree) {
        guard kind == previous.kind else { return }
        id = previous.id
        for index in children.indices where previous.children.indices.contains(index) {
            children[index].reusePresentationIdentity(from: previous.children[index])
        }
    }

    func path(to target: UUID) -> [Int]? {
        if id == target { return [] }
        for index in children.indices {
            if let suffix = children[index].path(to: target) { return [index] + suffix }
        }
        return nil
    }

    func node(at path: [Int]) -> FormulaTree? {
        guard let first = path.first else { return self }
        return children[safe: first]?.node(at: Array(path.dropFirst()))
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
