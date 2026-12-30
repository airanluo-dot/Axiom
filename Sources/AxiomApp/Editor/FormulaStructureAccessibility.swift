import Foundation

/// A structural selection is separate from the atomic NSTextView text range.
/// Keep the complete source available as help while limiting automatic speech.
struct FormulaStructureAccessibility: Equatable, Sendable {
    let id: UUID
    let name: String
    let source: String
    let summary: String

    init(_ node: FormulaTree) {
        id = node.id
        source = node.source
        let detail: String
        func child(_ index: Int) -> String {
            guard node.children.indices.contains(index), !node.children[index].source.isEmpty else { return "空槽位" }
            return node.children[index].source
        }
        switch node.kind {
        case .fraction: name = "分数"; detail = "分子：\(child(0))。分母：\(child(1))。"
        case .root: name = "平方根"; detail = "被开方数：\(child(0))。"
        case .indexedRoot: name = "任意次根"; detail = "根指数：\(child(1))。被开方数：\(child(0))。"
        case .power: name = "幂"; detail = "底数：\(child(0))。指数：\(child(1))。"
        case .subscripted: name = "下标结构"; detail = "主体：\(child(0))。下标：\(child(1))。"
        case .matrix:
            name = "矩阵"
            detail = "\(node.children.count) 行，\(node.children.first?.children.count ?? 0) 列。\(source)"
        case .cases: name = "分段函数"; detail = "\(node.children.count) 个分支。\(source)"
        case .atom, .row: name = "公式"; detail = source
        }
        let limit = 180
        summary = String(detail.prefix(limit)) + (detail.count > limit ? "。完整表达式可在辅助功能帮助中读取或复制。" : "")
    }

    var announcement: String { "已选择整个\(name)。\(summary)可在辅助功能操作中复制、删除或取消结构选择。" }

    func help(composing: Bool) -> String {
        let operation = composing
            ? "正在输入法组合。提交后会替换已选择的整个\(name)；组合期间暂停结构操作。"
            : "操作已选择的整个\(name)。输入或粘贴会替换整个结构；辅助功能操作可朗读、复制、删除或取消选择。"
        return operation + "完整源表达式：" + source
    }
}

enum FormulaAccessibilityAction: Sendable { case selectParent, readSelection, copy, delete, cancel }
