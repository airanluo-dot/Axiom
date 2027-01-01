import Foundation

/// Bounds for one local formula-image request. Completion never establishes
/// mathematical correctness; callers must retain the review step.
public struct FormulaRecognitionOptions: Codable, Equatable, Sendable {
    public var maxSteps: Int
    public var timeoutSeconds: Double
    public init(maxSteps: Int = 1024, timeoutSeconds: Double = 120) {
        self.maxSteps = maxSteps
        self.timeoutSeconds = timeoutSeconds
    }

    func validated() throws -> Self {
        guard (1...1024).contains(maxSteps), timeoutSeconds.isFinite,
              timeoutSeconds > 0, timeoutSeconds <= 120 else {
            throw RecognitionError.resourceLimit("Formula recognition allows 1...1024 decoder steps and a deadline greater than 0 and at most 120 seconds.")
        }
        return self
    }
}

public enum FormulaRecognitionTermination: String, Codable, Equatable, Sendable {
    case endToken = "end-token"
    case maximumSteps = "maximum-steps"
    case deadline
    case repetitionLimit = "repetition-limit"
    case error
}

/// Observed native image preparation, not a claim of pixel parity with the
/// upstream torchvision implementation. Coordinates refer to the upright input.
public struct FormulaImagePreprocessing: Codable, Equatable, Sendable {
    public var sourceWidth: Int
    public var sourceHeight: Int
    public var orientation: Int
    public var alphaComposite: String
    public var inverted: Bool
    public var borderMeanGray: Double
    /// x, y, width, height, in source pixels.
    public var cropRectangle: [Int]
    public var resizeStage1: [Int]
    public var resizeStage2: [Int]
    public var paddingLeftTop: [Int]
    public var rawPixelPadding: Int
    public var interpolation: [String]
    public var torchvisionPixelParityVerified: Bool
    public var preparedRGBSHA256: String
    public var tensorStorageSHA256: String
    /// Multiple disjoint ink spans, when detected. Each entry stores x, y,
    /// width, height in original upright pixels. Never a token alignment.
    public var separatedRegions: [[Int]]? = nil
}

/// A proposal produced by a locked local model. Raw tokens and incomplete
/// output survive model errors; no text here is silently normalized or solved.
public struct FormulaRecognitionResult: Codable, Equatable, Sendable {
    public var rawLaTeX: String
    public var tokenIDs: [Int]
    public var rawTokenStrings: [String]
    public var rawUTF8Valid: Bool
    public var unexpectedSpecialTokenIDs: [Int]
    public var termination: FormulaRecognitionTermination
    public var isComplete: Bool
    /// A visible separator or multi-line environment requires selecting or
    /// correcting one expression. It is never interpreted as multiplication.
    public var requiresRegionSelection: Bool
    public var regionSelectionReasons: [String]
    public var modelName: String
    public var modelRevision: String
    public var modelLockSHA256: String
    public var computeUnits: String
    public var imageSHA256: String
    public var preprocessing: FormulaImagePreprocessing?
    public var elapsedMilliseconds: Double
    public var modelLoadMilliseconds: Double
    public var withinTimeBudget: Bool
    public var preprocessingMilliseconds: Double?
    public var encoderMilliseconds: Double?
    public var encoderCallAttempted: Bool
    public var encoderCallCompleted: Bool
    public var decoderCallsAttempted: Int
    public var decoderStepMilliseconds: [Double]
    public var repetitionPeriod: Int?
    public var nativeFailure: RecognitionFailure?
}

/// This guard only identifies explicit region separators. It is not a LaTeX
/// parser, a layout detector, or proof that an unflagged image has one formula.
enum FormulaImageReviewPolicy {
    static func regionSelectionReasons(in latex: String) -> [String] {
        let scalars = Array(latex.unicodeScalars)
        var index = 0, depth = 0, environments = 0
        var reasons: Set<String> = []
        func isLetter(_ scalar: Unicode.Scalar) -> Bool {
            (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
        }
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\\" {
                index += 1
                guard index < scalars.count else { break }
                if scalars[index] == "\\" {
                    if depth == 0 && environments == 0 { reasons.insert("top-level-line-break") }
                    index += 1
                    continue
                }
                let start = index
                while index < scalars.count && isLetter(scalars[index]) { index += 1 }
                let command = String(String.UnicodeScalarView(scalars[start..<index]))
                if command.isEmpty { index += 1; continue } // Escaped braces are not groups.
                if ["quad", "qquad", "hspace", "hfill", "newline"].contains(command), depth == 0, environments == 0 {
                    reasons.insert("top-level-spacing-or-region-separator")
                }
                if command == "begin" || command == "end" {
                    var cursor = index
                    while cursor < scalars.count && CharacterSet.whitespacesAndNewlines.contains(scalars[cursor]) { cursor += 1 }
                    if cursor < scalars.count && scalars[cursor] == "{" {
                        let nameStart = cursor + 1
                        cursor += 1
                        while cursor < scalars.count && scalars[cursor] != "}" { cursor += 1 }
                        if cursor < scalars.count {
                            let name = String(String.UnicodeScalarView(scalars[nameStart..<cursor]))
                            if command == "begin" {
                                environments += 1
                                if ["align", "align*", "aligned", "gather", "gathered", "multline", "split"].contains(name) {
                                    reasons.insert("multi-line-formula-environment")
                                }
                            } else { environments = max(0, environments - 1) }
                            index = cursor + 1
                        }
                    }
                }
                continue
            }
            if scalar == "{" { depth += 1 }
            else if scalar == "}" { depth = max(0, depth - 1) }
            index += 1
        }
        return reasons.sorted()
    }
}

struct FormulaRecognitionEngineError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
