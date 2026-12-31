import Foundation
import AxiomRecognition

enum RecognitionImageMode: String, Sendable { case text, formula }

/// Decode all mode and budget constraints before reading a path, decoding image
/// bytes or handing a drawing to a native recognizer. The existing imageMode
/// name also selects text/formula recognition for an explicit drawing source.
struct RecognitionOperationConfiguration: Sendable {
    let source: String
    let imageMode: RecognitionImageMode
    let languages: [String]
    let formulaOptions: FormulaRecognitionOptions?

    init(_ arguments: [String: JSONValue]) throws {
        let sources = ["path", "imageBase64", "drawing"].filter { arguments[$0] != nil }
        guard sources.count == 1 else { throw AutomationError.invalidArgument("Choose exactly one recognition source: path, imageBase64 or drawing") }
        source = sources[0]
        guard arguments["modelDirectory"] == nil else {
            throw AutomationError.invalidArgument("modelDirectory is not a recognition API parameter; formula recognition uses the verified local model pack")
        }
        guard let mode = RecognitionImageMode(rawValue: try arguments.string("imageMode", default: "text")) else {
            throw AutomationError.invalidArgument("imageMode must be text or formula")
        }
        imageMode = mode
        if let input = arguments["languages"] {
            guard let values = input.arrayValue, values.allSatisfy({ $0.stringValue != nil }) else {
                throw AutomationError.invalidArgument("languages must be an array of language identifiers; an empty array selects automatic recognition")
            }
            languages = values.compactMap(\.stringValue)
        } else { languages = [] }
        let hasFormulaOptions = arguments["maxSteps"] != nil || arguments["timeoutSeconds"] != nil
        if mode == .formula {
            guard languages.isEmpty else { throw AutomationError.invalidArgument("Formula recognition does not accept nonempty languages") }
            let steps = try arguments.integer("maxSteps", default: 1024, range: 1...1024)
            let seconds = try arguments.number("timeoutSeconds", default: 120)
            guard seconds > 0, seconds <= 120 else {
                throw AutomationError.invalidArgument("timeoutSeconds must be greater than 0 and at most 120")
            }
            formulaOptions = FormulaRecognitionOptions(maxSteps: steps, timeoutSeconds: seconds)
        } else {
            guard !hasFormulaOptions else { throw AutomationError.invalidArgument("maxSteps and timeoutSeconds require imageMode formula") }
            formulaOptions = nil
        }
    }
}

extension AutomationService {
    func recognizeOperation(_ arguments: [String: JSONValue]) async throws -> JSONValue {
        let configuration = try RecognitionOperationConfiguration(arguments)
        if let input = arguments["drawing"] {
            // Validate the public stroke format before platform discovery,
            // rasterization or model access. Never accept a guessed transcript
            // in place of these original samples.
            let drawing = try input.decode(StrokeDrawing.self).validated()
            if let options = configuration.formulaOptions {
                return try .from(await AxiomRecognitionEngine.recognizeFormulaDrawing(drawing, options: options, modelDirectory: nil))
            }
            return try .from(await AxiomRecognitionEngine.recognizeStrokes(drawing, languages: configuration.languages))
        }
        let data: Data
        if arguments["path"] != nil { data = try Data(contentsOf: resolvedURL(arguments.string("path"))) }
        else {
            guard let decoded = Data(base64Encoded: try arguments.string("imageBase64")) else { throw AutomationError.invalidArgument("imageBase64 must contain valid base64 image data") }
            data = decoded
        }
        if let options = configuration.formulaOptions {
            return try .from(await AxiomRecognitionEngine.recognizeFormulaImage(data, options: options, modelDirectory: nil))
        }
        return try .from(await AxiomRecognitionEngine.recognizeImage(data, languages: configuration.languages))
    }
}
