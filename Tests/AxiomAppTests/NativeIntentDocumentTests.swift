#if os(macOS)
import Testing
import UniformTypeIdentifiers
@testable import AxiomApp

@Test func nativeIntentDocumentTypeConformsToFrameworkJSONFilter() {
    // Exercise the actual framework type hierarchy used by the Intent file
    // filter; matching identifier strings cannot establish this relationship.
    #expect(UTType.axiomWorkspace.conforms(to: .json))
}
#endif
