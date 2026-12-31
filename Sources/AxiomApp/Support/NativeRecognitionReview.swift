import Foundation
import AxiomRecognition

enum NativeRecognitionContentMode: String, CaseIterable, Sendable {
    case formula, text

    var label: String { self == .formula ? "数学公式" : "文字" }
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

    static func handwritingFormulaNotice(_ supplement: HandwritingFormulaSupplement) -> String {
        switch supplement.status {
        case .candidate:
            return "已保留原笔画和文字识别结果，并补充本机公式识别候选。请选择候选并校正后插入。"
        case .reviewRequired:
            return "公式模型返回了需要人工整理的结果，原始笔迹已保留。请查看模型原文和诊断，在下方校正所需公式。"
        case .failed:
            return "公式补充识别未能完成，原始笔迹和文字识别结果仍保留。可查看实际诊断，重新书写或手动输入。"
        }
    }
}
