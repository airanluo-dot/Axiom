import Foundation
import AxiomResources

/// Published schemas are bundled so an offline Agent does not need repository
/// access to discover the complete editable formats. Schema/ remains canonical;
/// script/sync_schemas.py mirrors those files and CI checks byte equality.
public enum DocumentSchemas {
    public enum Name: String, Codable, CaseIterable, Sendable {
        case workspace, geometry, strokes
        case functionPlugin = "function-plugin"
        case plotSeries = "plot-series"
    }
    public static func data(for name: Name) throws -> Data {
        guard let bundle = AxiomResourceBundle.module(named: "Axiom_AxiomDocument", development: { Bundle.module }),
              let url = bundle.url(forResource: name.rawValue + ".schema", withExtension: "json") else {
            throw DocumentError.invalid("Bundled schema is missing: \(name.rawValue)")
        }
        return try Data(contentsOf: url)
    }
}
