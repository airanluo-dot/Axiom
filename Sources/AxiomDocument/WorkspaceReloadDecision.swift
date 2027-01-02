/// The result of a coordinated document reload. The previous value is the
/// document framework's last read snapshot, not merely its revision token.
/// Always return both fields: a newly adopted or already-matching disk version
/// also resolves any pending conflict from an older disk notification.
public struct WorkspaceReloadDecision: Equatable, Sendable {
    public let workspace: WorkspaceDocument
    public let externalChange: WorkspaceDocument?

    public init(current: WorkspaceDocument, incoming: WorkspaceDocument, previous: WorkspaceDocument?) {
        if let previous, current != previous, current != incoming {
            workspace = current
            externalChange = incoming
        } else {
            workspace = incoming
            externalChange = nil
        }
    }
}
