import Foundation
import AxiomRecognition

enum NativeImageRecognitionMode: String, CaseIterable, Sendable {
    case formula, text

    var label: String { self == .formula ? "数学公式" : "图片文字" }
}

/// The editor only seeds a complete single-region proposal. Raw partial output
/// remains in the result inspector and can still be saved for correction.
enum NativeRecognitionReview {
    static func canAdoptWholeResult(_ result: RecognitionResult) -> Bool {
        guard let formula = result.formula else { return true }
        return formula.isComplete && !formula.requiresRegionSelection
    }

    static func initialExpression(_ result: RecognitionResult) -> String {
        canAdoptWholeResult(result) ? result.text : ""
    }

    static func formulaNotice(_ formula: FormulaRecognitionResult) -> String {
        if !formula.isComplete {
            return "公式识别未完整结束，原始输出已保留。请查看结果并重新识别，或在下方手动输入校正后的单条公式。"
        }
        if formula.requiresRegionSelection {
            return "识别结果包含分离区域或多行公式。请裁剪到需要的单条公式后重新导入，或在下方输入选定的公式；完整原文保留在结果中。"
        }
        return "已生成公式 LaTeX 候选。请核对根指数、上下标、分数及行列，再插入表达式。"
    }
}
