import Foundation

/// A pure, validated statistical plot request. Observations remain typed source
/// values; constructing/decoding this value does not sample a graph or render UI.
/// AxiomNumerics owns statistical classification and AxiomAutomation materializes
/// its shared plot geometry. AxiomMath has no dependency on either module.
public struct MathStatisticalPlot: Codable, Equatable, Sendable, CustomStringConvertible {
    public enum Kind: String, Codable, Sendable, CaseIterable { case histogram, dotplot, boxplot }
    public let kind: Kind
    public let data: [MathValue]
    public let binWidth: MathValue

    public init(kind: Kind, data: [MathValue], binWidth: MathValue = .integer(1)) throws {
        try Task.checkCancellation()
        guard !data.isEmpty else { throw MathError.domain("Statistical plots require at least one observation") }
        guard data.count <= 100_000 else { throw MathError.resourceLimit("Statistical plots support at most 100000 observations") }
        func validate(_ value: MathValue) throws {
            switch value {
            case .exact, .real, .regressionParameter:
                _ = try checked(value)
                _ = try value.requireReal()
            default:
                throw MathError.domain("Statistical plot observations and widths must be finite real scalars")
            }
        }
        for (index, value) in data.enumerated() {
            if index & 255 == 0 { try Task.checkCancellation() }
            try validate(value)
        }
        switch binWidth {
        case .exact, .real, .regressionParameter: break
        default: throw MathError.domain("Statistical bin width must be a finite real scalar")
        }
        let width = try ListStatistics.exactValues([binWidth])[0]
        guard width > 0 else { throw MathError.domain("Statistical bin width must be positive") }
        // boxplot has no width argument. Keep one canonical source in decoded
        // values as well; an edited cache cannot add an undocumented parameter.
        guard kind != .boxplot || width == 1 else { throw MathError.domain("boxplot accepts data only") }
        try validate(binWidth)
        self.kind = kind; self.data = data; self.binWidth = binWidth
    }

    /// GMP rationals retain exact inputs and the actual bits of real inputs.
    /// Classification must use these values before projecting display positions.
    public func exactObservations() throws -> [Rational] { try ListStatistics.exactValues(data) }
    public func exactBinWidth() throws -> Rational { try ListStatistics.exactValues([binWidth])[0] }

    public var description: String {
        let observations = "[" + data.map(\.description).joined(separator: ", ") + "]"
        return kind.rawValue + "(" + observations + (kind == .boxplot ? "" : ", " + binWidth.description) + ")"
    }

    private enum CodingKeys: String, CodingKey { case kind, data, binWidth }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(kind: container.decode(Kind.self, forKey: .kind),
                      data: container.decode([MathValue].self, forKey: .data),
                      binWidth: container.decode(MathValue.self, forKey: .binWidth))
    }
}

enum StatisticalPlotFunctions {
    static let names: Set<String> = Set(MathStatisticalPlot.Kind.allCases.map(\.rawValue))
    static func apply(_ name: String, _ arguments: [MathValue]) throws -> MathValue {
        guard let kind = MathStatisticalPlot.Kind(rawValue: name) else { throw MathError.unknownFunction(name) }
        try BuiltinFunctions.arity(name, arguments, kind == .boxplot ? 1...1 : 1...2)
        // Observations are a single data list, never the broadcast dimension.
        // A width family may broadcast, following the ordinary list semantics.
        var remaining = 1_000_000
        return try broadcastArguments(arguments, mode: kind == .boxplot ? .none : .arguments([1])) { values in
            let data = try values[0].requireList()
            guard data.count <= remaining else { throw MathError.resourceLimit("A statistical width family exceeds one million retained observations") }
            remaining -= data.count
            return .statisticalPlot(try MathStatisticalPlot(kind: kind, data: data,
                binWidth: values.count == 2 ? values[1] : .integer(1)))
        }
    }
}
