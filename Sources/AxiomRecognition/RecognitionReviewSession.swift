import Foundation

/// The lifetime of an editable recognition input and its proposals. This is
/// independent of Vision/PencilKit so the same stale-result rules can be tested
/// without invoking an operating-system recognition service.
public struct RecognitionReviewSession: Sendable {
    public enum InputKind: String, Equatable, Sendable {
        case image, strokes
    }

    public struct Request: Equatable, Sendable {
        public let id: UUID
        public let inputID: UUID
        public let inputKind: InputKind
    }

    /// Kept when the user edits or explicitly reuses an older draft. Confirming
    /// that draft for a new input must not relabel it as a fresh OCR result.
    public struct DraftOrigin: Equatable, Sendable {
        public let inputID: UUID
        public let inputKind: InputKind
        public let requestID: UUID?
        public let recognitionSource: String?
    }

    public private(set) var inputID = UUID()
    public private(set) var inputKind: InputKind
    public private(set) var activeRequest: Request?
    public private(set) var resultRequest: Request?
    public private(set) var result: RecognitionResult?
    public private(set) var draft = ""
    public private(set) var draftOrigin: DraftOrigin?
    public private(set) var draftWasEdited = false
    public private(set) var requiresConfirmation = false
    public private(set) var isActive = true

    public init(inputKind: InputKind = .image) { self.inputKind = inputKind }

    public var isRecognizing: Bool { activeRequest != nil }
    public var isBlank: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var canInsert: Bool { isActive && !isRecognizing && !isBlank && !requiresConfirmation }
    public var draftIsFromEarlierInput: Bool {
        draftOrigin.map { $0.inputID != inputID } ?? false
    }
    public var canSaveCorrection: Bool {
        canInsert && result != nil && !draftIsFromEarlierInput &&
            (draftOrigin?.requestID == nil || draftOrigin?.requestID == resultRequest?.id)
    }

    /// Call synchronously before clearing, starting a stroke, loading new ink,
    /// replacing an image, or changing recognition mode/language.
    public mutating func changeInput(to kind: InputKind) {
        inputID = UUID()
        inputKind = kind
        invalidateResult()
        retainOnlyEditedDraft()
    }

    public mutating func beginRecognition() -> Request? {
        guard isActive else { return nil }
        invalidateResult()
        retainOnlyEditedDraft()
        let request = Request(id: UUID(), inputID: inputID, inputKind: inputKind)
        activeRequest = request
        return request
    }

    public func isCurrent(_ request: Request) -> Bool {
        isActive && activeRequest == request && request.inputID == inputID
    }

    public func canReview(_ request: Request) -> Bool {
        isActive && !isRecognizing && request == resultRequest &&
            request.inputID == inputID && result != nil
    }

    /// `initialDraft` is selected by the caller's existing review policy. The
    /// session does not turn incomplete recognition output into an expression.
    @discardableResult
    public mutating func complete(_ request: Request, result: RecognitionResult,
                                  initialDraft: String) -> Bool {
        guard isCurrent(request) else { return false }
        activeRequest = nil
        self.result = result
        resultRequest = request
        // A user can type a correction while the recognizer is running. Keep
        // those edits even when an uncancellable native request finishes later.
        if !draftWasEdited {
            setProposalDraft(initialDraft, request: request, source: result.source)
        }
        return true
    }

    @discardableResult
    public mutating func finishWithoutResult(_ request: Request) -> Bool {
        guard isCurrent(request) else { return false }
        activeRequest = nil
        return true
    }

    /// Candidate controls pass the request they were rendered from, so even a
    /// queued button action cannot adopt a candidate from an obsolete result.
    @discardableResult
    public mutating func adopt(_ text: String, from request: Request) -> Bool {
        guard canReview(request), let result else { return false }
        setProposalDraft(text, request: request, source: result.source)
        return true
    }

    public mutating func editDraft(_ text: String) {
        guard isActive, text != draft else { return }
        draft = text
        if isBlank {
            draftOrigin = nil
            // Clearing text while a request is in flight is an edit too. A
            // later completion must not undo the user's deletion.
            draftWasEdited = true
            requiresConfirmation = false
            return
        }
        if draftOrigin == nil {
            draftOrigin = DraftOrigin(inputID: inputID, inputKind: inputKind,
                                      requestID: nil, recognitionSource: nil)
        }
        draftWasEdited = true
        requiresConfirmation = requiresConfirmation || draftIsFromEarlierInput
    }

    @discardableResult
    public mutating func confirmRetainedDraft(for inputID: UUID, matching expectedDraft: String) -> Bool {
        guard isActive, !isRecognizing, !isBlank,
              self.inputID == inputID, draft == expectedDraft else { return false }
        requiresConfirmation = false
        return true
    }

    public mutating func cancelRecognition() { activeRequest = nil }

    public mutating func deactivate() {
        isActive = false
        invalidateResult()
    }

    private mutating func invalidateResult() {
        activeRequest = nil
        result = nil
        resultRequest = nil
    }

    private mutating func retainOnlyEditedDraft() {
        if draftWasEdited && !isBlank {
            requiresConfirmation = true
        } else {
            draft = ""
            draftOrigin = nil
            draftWasEdited = false
            requiresConfirmation = false
        }
    }

    private mutating func setProposalDraft(_ text: String, request: Request, source: String) {
        draft = text
        draftOrigin = isBlank ? nil : DraftOrigin(inputID: request.inputID,
            inputKind: request.inputKind, requestID: request.id, recognitionSource: source)
        draftWasEdited = false
        requiresConfirmation = false
    }
}
