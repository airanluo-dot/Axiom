import Foundation

public struct RecognitionPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    /// Seconds since this stroke began.
    public var time: Double
    public var force: Double?
    public var azimuth: Double?
    public var altitude: Double?
    public init(x: Double, y: Double, time: Double = 0, force: Double? = nil, azimuth: Double? = nil, altitude: Double? = nil) {
        self.x = x; self.y = y; self.time = time; self.force = force; self.azimuth = azimuth; self.altitude = altitude
    }
}

public struct RecognitionStroke: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// Encoded as seconds since the Unix epoch, independent of JSONEncoder date strategies.
    public var createdAt: Date?
    public var points: [RecognitionPoint]
    public init(id: UUID = UUID(), createdAt: Date? = nil, points: [RecognitionPoint]) {
        self.id = id; self.createdAt = createdAt; self.points = points
    }

    private enum CodingKeys: String, CodingKey { case id, createdAt, points }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        createdAt = try values.decodeIfPresent(Double.self, forKey: .createdAt).map { Date(timeIntervalSince1970: $0) }
        points = try values.decode([RecognitionPoint].self, forKey: .points)
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encodeIfPresent(createdAt?.timeIntervalSince1970, forKey: .createdAt)
        try values.encode(points, forKey: .points)
    }
}

/// A portable drawing, independent of PencilKit's archive format.
public struct StrokeDrawing: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var coordinateUnit: String
    public var origin: String
    public var strokes: [RecognitionStroke]
    public init(schemaVersion: Int = 1, coordinateUnit: String = "points", origin: String = "topLeft", strokes: [RecognitionStroke] = []) {
        self.schemaVersion = schemaVersion; self.coordinateUnit = coordinateUnit; self.origin = origin; self.strokes = strokes
    }

    public func validated() throws -> Self {
        guard schemaVersion == 1 else { throw RecognitionError.invalidDrawing("Unsupported stroke schema version \(schemaVersion)") }
        guard coordinateUnit == "points", origin == "topLeft" else { throw RecognitionError.invalidDrawing("Strokes use points with a topLeft origin") }
        guard !strokes.isEmpty else { throw RecognitionError.invalidDrawing("The drawing has no strokes") }
        guard strokes.count <= 10_000 else { throw RecognitionError.resourceLimit("A drawing may contain at most 10000 strokes") }
        guard Set(strokes.map(\.id)).count == strokes.count else { throw RecognitionError.invalidDrawing("Stroke identifiers must be unique") }
        var total = 0
        for stroke in strokes {
            if let createdAt = stroke.createdAt, !createdAt.timeIntervalSince1970.isFinite {
                throw RecognitionError.invalidDrawing("Stroke creation dates must be finite")
            }
            guard !stroke.points.isEmpty else { throw RecognitionError.invalidDrawing("A stroke has no points") }
            total += stroke.points.count
            guard total <= 200_000 else { throw RecognitionError.resourceLimit("A drawing may contain at most 200000 sampled points") }
            var previousTime = 0.0
            for point in stroke.points {
                guard [point.x, point.y, point.time].allSatisfy(\.isFinite),
                      abs(point.x) <= 1e7, abs(point.y) <= 1e7, point.time >= previousTime else {
                    throw RecognitionError.invalidDrawing("Point coordinates must be finite and within ±10000000 points; time must be nonnegative and nondecreasing")
                }
                for value in [point.force, point.azimuth, point.altitude].compactMap({ $0 }) {
                    guard value.isFinite else { throw RecognitionError.invalidDrawing("Stylus measurements must be finite") }
                }
                if let force = point.force, !(0...20).contains(force) { throw RecognitionError.invalidDrawing("Stylus force must be 0...20") }
                if let altitude = point.altitude, !(0...(Double.pi / 2)).contains(altitude) { throw RecognitionError.invalidDrawing("Stylus altitude must be 0...pi/2 radians") }
                previousTime = point.time
            }
        }
        return self
    }
}

public struct RecognitionBounds: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var unit: String
    public var origin: String
    public init(x: Double, y: Double, width: Double, height: Double, unit: String, origin: String) {
        self.x = x; self.y = y; self.width = width; self.height = height; self.unit = unit; self.origin = origin
    }
}

public struct RecognitionLine: Codable, Equatable, Sendable {
    public var text: String
    /// Nil when the operating-system API does not expose a confidence value.
    public var confidence: Double?
    public var bounds: RecognitionBounds?
    public var alternatives: [String]
    public init(text: String, confidence: Double? = nil, bounds: RecognitionBounds? = nil, alternatives: [String] = []) {
        self.text = text; self.confidence = confidence; self.bounds = bounds; self.alternatives = alternatives
    }
}

/// Actual settings and runtime capabilities of the recorded Vision request.
/// Revisions use the API's own spelling (for example "3" or "revision3").
/// A nil language inventory means that capability query did not complete.
public struct RecognitionRequestConfiguration: Codable, Equatable, Sendable {
    public var recognitionLevel: String
    public var supportedRevisions: [String]
    public var languageHints: [String]
    public var recognitionLanguages: [String]
    public var supportedRecognitionLanguages: [String]?
    public var automaticallyDetectsLanguage: Bool
    public var usesLanguageCorrection: Bool

    public init(recognitionLevel: String, supportedRevisions: [String], languageHints: [String],
                recognitionLanguages: [String], supportedRecognitionLanguages: [String]?,
                automaticallyDetectsLanguage: Bool, usesLanguageCorrection: Bool) {
        self.recognitionLevel = recognitionLevel
        self.supportedRevisions = supportedRevisions
        self.languageHints = languageHints
        self.recognitionLanguages = recognitionLanguages
        self.supportedRecognitionLanguages = supportedRecognitionLanguages
        self.automaticallyDetectsLanguage = automaticallyDetectsLanguage
        self.usesLanguageCorrection = usesLanguageCorrection
    }
}

public struct RecognitionResult: Codable, Equatable, Sendable {
    public var text: String
    public var lines: [RecognitionLine]
    public var source: String
    public var engineVersion: String
    public var languageHints: [String]
    public var requiresCorrection: Bool
    public var notes: [String]
    public var sourceDrawing: StrokeDrawing?
    public var imageByteCount: Int?
    public var layoutSource: RecognitionLayoutSource?
    public var layoutCandidates: [RecognitionLayoutCandidate]?
    /// Real failures retained after a supported retry succeeds, or when an
    /// optional layout pass is unavailable. These never contain OCR guesses.
    public var nativeFailures: [RecognitionFailure]?
    /// Actual text-recognition quality requested. Nil for engines such as
    /// PencilKit that do not expose this setting and for older saved results.
    public var recognitionLevel: String?
    public var requestConfiguration: RecognitionRequestConfiguration?
    public var strokeLayout: HandwritingRecognitionLayout?
    /// Incomplete or unsuitable auxiliary predictions remain reviewable,
    /// without becoming candidates or overwriting the PencilKit transcript.
    public var unadoptedStrokeFormula: StrokeFormulaEvidence?
    /// Present only for the explicit Core ML formula-image entry point. Ordinary
    /// Vision OCR and PencilKit results retain their existing contracts.
    public var formula: FormulaRecognitionResult?
    /// Present only when original strokes were natively rasterized for the explicit formula backend.
    public var formulaDrawing: FormulaDrawingRasterization?
    /// A separately sourced mathematical proposal after PencilKit returned no
    /// usable math candidate. Primary text, stroke groups and failures remain
    /// PencilKit evidence; this never turns nil text into a PencilKit success.
    public var handwritingFormula: HandwritingFormulaSupplement?
    public init(text: String, lines: [RecognitionLine], source: String, engineVersion: String, languageHints: [String], requiresCorrection: Bool = true, notes: [String] = [], sourceDrawing: StrokeDrawing? = nil, imageByteCount: Int? = nil, layoutSource: RecognitionLayoutSource? = nil, layoutCandidates: [RecognitionLayoutCandidate]? = nil, nativeFailures: [RecognitionFailure]? = nil, recognitionLevel: String? = nil, requestConfiguration: RecognitionRequestConfiguration? = nil, strokeLayout: HandwritingRecognitionLayout? = nil, formula: FormulaRecognitionResult? = nil, formulaDrawing: FormulaDrawingRasterization? = nil, handwritingFormula: HandwritingFormulaSupplement? = nil) {
        self.text = text; self.lines = lines; self.source = source; self.engineVersion = engineVersion
        self.languageHints = languageHints; self.requiresCorrection = requiresCorrection; self.notes = notes
        self.sourceDrawing = sourceDrawing; self.imageByteCount = imageByteCount
        self.layoutSource = layoutSource; self.layoutCandidates = layoutCandidates
        self.nativeFailures = nativeFailures
        self.recognitionLevel = recognitionLevel
        self.requestConfiguration = requestConfiguration
        self.strokeLayout = strokeLayout
        self.formula = formula
        self.formulaDrawing = formulaDrawing
        self.handwritingFormula = handwritingFormula
    }
}

/// A recorded operating-system failure, with no invented OCR output. Keeping
/// the request stage and NSError identity also preserves Objective-C failures
/// that Swift otherwise reports only as `_GenericObjCError.nilError`.
public struct RecognitionFailure: Codable, Equatable, Sendable {
    public var stage: String
    public var engineVersion: String
    public var osVersion: String
    public var domain: String
    public var code: Int
    public var message: String
    public var rawError: String
    public var underlyingErrors: [String]
    /// Devices reported by Core ML; this is not a claim that Vision used them.
    public var availableComputeDevices: [String]
    /// Device capabilities reported for this specific Vision request. This is
    /// separate from the system-wide Core ML inventory above.
    public var supportedComputeDevices: [String: [String]]?
    /// Explicit assignments actually requested; not a claim about a failed
    /// request's completed hardware execution.
    public var requestedComputeDevices: [String: String]?
    /// Completion callbacks actually observed for the Objective-C request.
    /// A failed perform can otherwise surface only a nil NSError bridge.
    public var requestCompletionCount: Int?
    public var requestCompletionErrors: [RecognitionFailure]?
    public var previousAttempts: [RecognitionFailure]?
    public var recoveryNotes: [String]?
    public var requestConfiguration: RecognitionRequestConfiguration?

    public init(stage: String, engineVersion: String, error: any Error, availableComputeDevices: [String] = []) {
        let native = error as NSError
        self.stage = stage
        self.engineVersion = engineVersion
        osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        domain = native.domain
        code = native.code
        message = native.localizedDescription
        rawError = String(reflecting: error)
        self.availableComputeDevices = availableComputeDevices
        supportedComputeDevices = nil
        requestedComputeDevices = nil
        requestCompletionCount = nil
        requestCompletionErrors = nil
        previousAttempts = nil
        recoveryNotes = nil
        requestConfiguration = nil
        underlyingErrors = []
        var current = native
        // NSError chains can contain cycles or arbitrary objects; retain only
        // a bounded sequence of actual underlying errors.
        for _ in 0..<4 {
            guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            underlyingErrors.append("\(underlying.domain) (\(underlying.code)): \(underlying.localizedDescription)")
            current = underlying
        }
    }

    public var summary: String {
        let identity = "\(engineVersion) failed during \(stage): \(domain) (\(code)): \(message) [\(rawError)]"
        guard let recoveryNotes, !recoveryNotes.isEmpty else { return identity }
        return ([identity] + recoveryNotes).joined(separator: "\n")
    }
}

public enum RecognitionError: Error, LocalizedError, Sendable {
    case unsupportedPlatform, invalidImage, invalidDrawing(String), invalidLayout(String), unsupportedLanguage(String), resourceLimit(String)
    case nativeFailure(RecognitionFailure)
    public var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            #if os(Windows)
            return "Windows recognition requires the bundled Axiom Vision x64 runtime and model files."
            #else
            return "Native offline recognition requires macOS 27."
            #endif
        case .invalidImage: return "The supplied data is not a readable image."
        case .invalidDrawing(let message), .invalidLayout(let message), .resourceLimit(let message): return message
        case .unsupportedLanguage(let language): return "The installed recognition engine does not support language hint \(language)."
        case .nativeFailure(let failure): return failure.summary
        }
    }
}
