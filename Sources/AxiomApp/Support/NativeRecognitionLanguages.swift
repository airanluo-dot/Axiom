import Foundation
import AxiomRecognition

enum NativeRecognitionLanguageChoice: String, CaseIterable, Hashable, Sendable {
    case automatic, simplifiedChinese, traditionalChinese, english, custom

    var label: String {
        switch self {
        case .automatic: return "自动"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁体中文"
        case .english: return "英文"
        case .custom: return "自定义…"
        }
    }

    func hints(custom: String) throws -> [String] {
        switch self {
        case .automatic: return []
        case .simplifiedChinese: return ["zh-Hans"]
        case .traditionalChinese: return ["zh-Hant"]
        case .english: return ["en-US"]
        case .custom:
            let values = custom.split { $0.isWhitespace || ",，;；".contains($0) }.map(String.init)
            guard !values.isEmpty else {
                throw RecognitionError.unsupportedLanguage("自定义语言不能为空；自动检测请单独选择“自动”")
            }
            guard values.count <= 16, values.allSatisfy({ $0.utf8.count <= 64 }) else {
                throw RecognitionError.resourceLimit("最多输入 16 个语言标识，每个标识不超过 64 字节。")
            }
            // The recognition engine checks real language capabilities. The UI
            // preserves order and script instead of guessing equivalent tags.
            var unique: [String] = []
            for value in values where !unique.contains(value) { unique.append(value) }
            return unique
        }
    }
}
