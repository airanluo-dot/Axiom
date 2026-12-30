import Foundation
import AxiomRecognition

extension AutomationService {
    func recognizeOperation(_ arguments: [String: JSONValue]) async throws -> JSONValue {
        let sources = ["path", "imageBase64", "drawing"].filter { arguments[$0] != nil }
        guard sources.count == 1 else { throw AutomationError.invalidArgument("Choose exactly one recognition source: path, imageBase64 or drawing") }
        let languages: [String]
        if let input = arguments["languages"] {
            guard let values = input.arrayValue, values.allSatisfy({ $0.stringValue != nil }) else { throw AutomationError.invalidArgument("languages must be an array of language identifiers; an empty array selects automatic recognition") }
            languages = values.compactMap(\.stringValue)
        } else { languages = [] }
        if let drawing = arguments["drawing"] {
            return try .from(await AxiomRecognitionEngine.recognizeStrokes(drawing.decode(StrokeDrawing.self), languages: languages))
        }
        let data: Data
        if arguments["path"] != nil { data = try Data(contentsOf: resolvedURL(arguments.string("path"))) }
        else {
            guard let decoded = Data(base64Encoded: try arguments.string("imageBase64")) else { throw AutomationError.invalidArgument("imageBase64 must contain valid base64 image data") }
            data = decoded
        }
        return try .from(await AxiomRecognitionEngine.recognizeImage(data, languages: languages))
    }
}
