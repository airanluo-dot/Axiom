#if os(macOS)
import Foundation
import AxiomDocument
import AxiomAutomation

typealias MathNoteTokenKind = AxiomDocument.MathNoteTokenKind
typealias MathNoteRun = AxiomDocument.MathNoteToken

/// A reversible presentation of ordinary note text. Escaped dollar signs remain text.
enum MathNoteMarkup {
    static func runs(_ source: String) -> [MathNoteRun] {
        MathNoteTokenizer.tokens(in: source)
    }
}

typealias MathNoteValue = WorkspaceNoteValue

struct MathNoteEdit: Identifiable {
    let id = UUID()
    var sourceEdit: MathNoteSourceEdit
    var kind: MathNoteTokenKind
    var expression: String
}

struct MathNoteCommand {
    enum Kind { case insertFormula, insertValue, editSelection }
    let id = UUID()
    var kind: Kind
}
#endif
