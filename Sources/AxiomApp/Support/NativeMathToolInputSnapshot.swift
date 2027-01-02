import AxiomAutomation
import AxiomDocument

/// Raw form values, not evaluated expressions. Taking this snapshot cannot
/// parse hidden JSON, consume random numbers, or execute document definitions.
struct NativeMathToolInputSnapshot: Equatable, Sendable {
    var fields: [String: String]
    var workspace: WorkspaceDocument
    var system: EquationSystemDraft?
    var statistics: NativeStatisticsDraft?
    var distribution: NativeDistributionDraft?
}
