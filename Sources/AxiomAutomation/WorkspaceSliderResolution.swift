import Foundation
import AxiomDocument

public struct WorkspaceSliderInput: Equatable, Sendable {
    public var document: WorkspaceDocument
    public var blockID: UUID

    public init(document: WorkspaceDocument, blockID: UUID) {
        self.document = document; self.blockID = blockID
    }

    public func resolve() -> WorkspaceSliderResolution {
        do {
            return .init(input: self, slider: try WorkspaceSliders.resolve(blockID: blockID, in: document), error: nil)
        } catch {
            return .init(input: self, slider: nil, error: error.localizedDescription)
        }
    }
}

/// A changed input cannot authorize an edit using an old range. Keep the last
/// control geometry while refreshing so an ordinary value change does not
/// destroy the native slider that is still tracking the user's drag.
public struct WorkspaceSliderResolution: Sendable {
    public let input: WorkspaceSliderInput
    public let slider: ResolvedSlider?
    public let error: String?

    public func current(for input: WorkspaceSliderInput) -> Self? {
        self.input == input ? self : nil
    }

    /// Presentation only: callers must label a pending range and use
    /// acceptsEdit before committing any value. Never reuse across controls.
    public func presentation(for input: WorkspaceSliderInput) -> ResolvedSlider? {
        guard self.input.document.id == input.document.id,
              self.input.blockID == input.blockID,
              input.document.blocks.contains(where: { $0.id == input.blockID && $0.kind == .slider && $0.enabled }) else { return nil }
        return slider
    }

    public func acceptsEdit(_ value: Double, for input: WorkspaceSliderInput) -> Bool {
        guard let slider = current(for: input)?.slider else { return false }
        return value.isFinite && value >= slider.minimum && value <= slider.maximum
    }
}
