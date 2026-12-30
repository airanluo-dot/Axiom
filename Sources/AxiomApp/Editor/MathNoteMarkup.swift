#if os(macOS)
import Foundation
import AxiomDocument

typealias MathNoteTokenKind = AxiomDocument.MathNoteTokenKind
typealias MathNoteRun = AxiomDocument.MathNoteToken

/// A reversible presentation of ordinary note text. Escaped dollar signs remain text.
enum MathNoteMarkup {
    static func runs(_ source: String) -> [MathNoteRun] {
        MathNoteTokenizer.tokens(in: source)
    }
}

struct MathNoteValue: Equatable, Sendable {
    var text: String
    var isError = false
    var notes: [String] = []
}

struct MathNoteEdit: Identifiable {
    let id = UUID()
    var range: NSRange
    var original: String
    var kind: MathNoteTokenKind
    var expression: String
}

struct MathNoteCommand {
    enum Kind { case insertFormula, insertValue, editSelection }
    let id = UUID()
    var kind: Kind
}
#endif
