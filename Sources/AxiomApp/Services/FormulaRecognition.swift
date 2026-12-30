#if os(macOS)
import Foundation
import Vision
import AppKit

struct RecognizedFormulaLine: Identifiable, Sendable {
    let id: Int
    let text: String
    let confidence: Float
}

enum FormulaRecognition {
    static func recognize(data: Data) async throws -> [RecognizedFormulaLine] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = ["en-US", "zh-Hans"]
            let handler = VNImageRequestHandler(data: data, options: [:])
            try handler.perform([request])
            let sorted = (request.results ?? []).sorted {
                let delta = $0.boundingBox.midY - $1.boundingBox.midY
                if abs(delta) > 0.02 { return delta > 0 }
                return $0.boundingBox.minX < $1.boundingBox.minX
            }
            return sorted.enumerated().compactMap { index, observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return RecognizedFormulaLine(id: index, text: candidate.string, confidence: candidate.confidence)
            }
        }.value
    }
}
#endif
