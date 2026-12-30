import Foundation
import AxiomMath

extension AutomationService {
    func seriesAnalysisOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        let options = SeriesAnalysisOptions(
            maximumTerms: try arguments.integer("maximumTerms", default: 512, range: 1...10_000),
            absoluteTolerance: try arguments.number("absoluteTolerance", default: 1e-10),
            maximumExactDigits: try arguments.integer("maximumExactDigits", default: 4096, range: 16...10_000),
            observationWindow: try arguments.integer("observationWindow", default: 16, range: 2...256))
        return try .from(engine(arguments).analyzeSeries(arguments.string("expression"),
            index: arguments.string("index", default: "n"),
            from: arguments.integer("from", default: 1, range: -1_000_000_000...1_000_000_000), options: options))
    }
}
