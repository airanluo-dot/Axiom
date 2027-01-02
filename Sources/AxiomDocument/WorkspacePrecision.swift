import Foundation

extension WorkspaceDocument {
    /// A display limit is not a destructive edit to the saved professional
    /// preference. Legacy files inherit their learning display from precision.
    public var effectivePrecision: Int {
        switch mode {
        case .learning: min(15, max(1, settings.learningPrecision ?? settings.precision))
        case .professional: min(256, max(1, settings.precision))
        }
    }

    /// Called by the inspector's mode-specific control. Both preferences are
    /// document state, so saving, reopening and undo keep them together.
    public mutating func setEffectivePrecision(_ precision: Int) {
        switch mode {
        case .learning: settings.learningPrecision = min(15, max(1, precision))
        case .professional: settings.precision = min(256, max(1, precision))
        }
    }
}
