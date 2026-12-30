#if os(macOS)
import SwiftUI
import AxiomDocument

extension BlockKind {
    var displayName: String {
        switch self {
        case .expression: return "表达式"
        case .plot2D: return "二维图像"
        case .plot3D: return "三维图像"
        case .geometry: return "几何"
        case .table: return "数据表"
        case .note: return "笔记"
        case .image: return "图片"
        case .slider: return "滑块"
        case .action: return "动作"
        }
    }

    var symbol: String {
        switch self {
        case .expression: return "function"
        case .plot2D: return "chart.xyaxis.line"
        case .plot3D: return "cube.transparent"
        case .geometry: return "triangle"
        case .table: return "tablecells"
        case .note: return "note.text"
        case .image: return "photo"
        case .slider: return "slider.horizontal.3"
        case .action: return "play.circle"
        }
    }
}

extension Color {
    init(axiomHex: String) {
        var value = axiomHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if value.count == 3 { value = value.map { String(repeating: String($0), count: 2) }.joined() }
        if let number = UInt64(value, radix: 16), value.count == 6 || value.count == 8 {
            let rgb = value.count == 8 ? number >> 8 : number
            self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                      green: Double((rgb >> 8) & 255) / 255,
                      blue: Double(rgb & 255) / 255,
                      opacity: value.count == 8 ? Double(number & 255) / 255 : 1)
        } else {
            self = .accentColor
        }
    }
}

struct AxiomMessage: Identifiable {
    let id = UUID()
    var title: String
    var detail: String
}

enum AxiomFormatting {
    static func number(_ value: Double, digits: Int = 10) -> String {
        guard value.isFinite else { return value.isNaN ? "未定义" : (value > 0 ? "+∞" : "−∞") }
        return String(format: "%.*g", min(16, max(1, digits)), value)
    }
    static var displayVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "AxiomDisplayVersion") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        ?? "版本元数据缺失"
    }
}
#endif
