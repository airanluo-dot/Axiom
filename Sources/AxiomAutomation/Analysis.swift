import Foundation
import AxiomMath
import AxiomDocument

/// Preserve the identity and order of compared graphs, including identical
/// expressions belonging to distinct blocks. Each ID maps to one comparison.
public struct WorkspaceFeatureSelection: Codable, Equatable, Sendable {
    public static let comparisonLimit = 32
    public let revision: UUID
    public let blockID: UUID
    public let comparisonIDs: [UUID]
    public let omittedComparisonCount: Int

    static func comparisons(for blockID: UUID, in document: WorkspaceDocument) -> [MathBlock] {
        document.blocks.filter {
            $0.id != blockID && $0.kind == .plot2D && $0.enabled &&
                !$0.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

extension AutomationService {
    func analyze(_ a: [String: JSONValue]) throws -> JSONValue {
        let source: String
        var arguments = a
        var selection: WorkspaceFeatureSelection?
        let comparisons: [String]
        let search: ClosedRange<Double>
        if a["blockID"] != nil {
            guard a["expression"] == nil, a["compareExpressions"] == nil,
                  (a["document"] != nil) != (a["path"] != nil),
                  let id = UUID(uuidString: try a.string("blockID")) else {
                throw AutomationError.invalidArgument("Automatic analysis needs a blockID UUID and exactly one document or path. Omit expression and compareExpressions.")
            }
            let document: WorkspaceDocument
            if let input = a["document"] {
                document = try input.decode(WorkspaceDocument.self).validated()
            } else {
                document = try DocumentStore().load(from: resolvedURL(a.string("path")))
                arguments["document"] = try .from(document)
            }
            guard let block = document.blocks.first(where: { $0.id == id }),
                  [.expression, .plot2D].contains(block.kind), block.enabled,
                  block.isValueDefinition != true, !block.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AutomationError.invalidArgument("blockID must identify an enabled nonempty expression or 2D graph, excluding explicit variable definitions")
            }
            source = block.source
            search = try interval(a, defaultLower: document.settings.xMin, defaultUpper: document.settings.xMax)
            let graphs = WorkspaceFeatureSelection.comparisons(for: id, in: document)
            let included = graphs.prefix(WorkspaceFeatureSelection.comparisonLimit)
            comparisons = included.map(\.source)
            selection = .init(revision: document.revision, blockID: id, comparisonIDs: included.map(\.id),
                              omittedComparisonCount: graphs.count - included.count)
        } else {
            guard a["path"] == nil else { throw AutomationError.invalidArgument("A document path requires a blockID") }
            source = try a.string("expression")
            search = try interval(a, defaultLower: -10, defaultUpper: 10)
            if let input = a["compareExpressions"] {
                guard let values = input.arrayValue, values.count <= WorkspaceFeatureSelection.comparisonLimit else {
                    throw AutomationError.invalidArgument("compareExpressions must contain at most 32 function expressions")
                }
                comparisons = try values.map { item in
                    guard let text = item.stringValue else { throw AutomationError.invalidArgument("Every comparison must be a function expression string") }
                    return text
                }
            } else { comparisons = [] }
        }
        var report = try FunctionFeatureAnalyzer.analyze(source, engine: engine(arguments), variable: a.string("variable", default: "x"),
            interval: search, comparisons: comparisons, maximumPoints: a.integer("maximumPoints", default: 256, range: 1...4096))
        report.selection = selection
        return try .from(report)
    }
}
