import Foundation

public enum WorkspaceMode: String, Codable, Sendable, CaseIterable { case learning, professional }
public enum BlockKind: String, Codable, Sendable, CaseIterable { case expression, plot2D, plot3D, geometry, table, note, image, slider, action }
public enum PlotColorScope: String, Codable, Sendable, CaseIterable { case samples, objects }

public struct BlockStyle: Codable, Equatable, Sendable {
    public var color: String
    public var lineWidth: Double
    public var opacity: Double
    /// Optional shared-engine color formula. Missing/blank uses the fixed color.
    public var colorExpression: String?
    /// Nil retains the original per-sample color-list semantics.
    public var colorScope: PlotColorScope?
    public init(color: String = "#0A84FF", lineWidth: Double = 2, opacity: Double = 1, colorExpression: String? = nil, colorScope: PlotColorScope? = nil) {
        self.color = color; self.lineWidth = lineWidth; self.opacity = opacity; self.colorExpression = colorExpression
        self.colorScope = colorScope
    }
}
public struct TableData: Codable, Equatable, Sendable {
    public var columns: [String]
    public var rows: [[String]]
    public var chart: StatisticalChartConfiguration?
    public init(columns: [String] = ["x", "y"], rows: [[String]] = [], chart: StatisticalChartConfiguration? = nil) { self.columns = columns; self.rows = rows; self.chart = chart }
    public func numericColumn(_ index: Int) throws -> [Double] {
        guard columns.indices.contains(index) else { throw DocumentError.invalid("Column index is outside the table") }
        return try rows.enumerated().map { row, cells in
            guard cells.indices.contains(index), let number = Double(cells[index]), number.isFinite else { throw DocumentError.invalid("Row \(row + 1), column \(index + 1) is not a finite number") }
            return number
        }
    }
}
public struct DocumentAsset: Codable, Equatable, Sendable {
    public var name: String
    public var mimeType: String
    public var data: Data
    public init(name: String, mimeType: String, data: Data) { self.name = name; self.mimeType = mimeType; self.data = data }
}
public struct MathBlock: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: BlockKind
    public var title: String
    public var source: String
    public var enabled: Bool
    public var style: BlockStyle
    public var table: TableData?
    public var asset: DocumentAsset?
    public var slider: SliderConfiguration?
    public var plotKind: String?
    /// An action's interval in seconds. Documents store configuration, never an automatically running timer.
    public var timerInterval: Double?
    /// Zero-based notebook column. Missing values place the block in the first column.
    public var column: Int?
    /// An explicit value assignment may bind a coordinate name such as x;
    /// ordinary expression equations keep their existing plotting semantics.
    public var isValueDefinition: Bool?
    public var interaction: PlotInteractionConfiguration?
    public var statisticalPlot: StatisticalPlotConfiguration?
    public init(id: UUID = UUID(), kind: BlockKind = .expression, title: String = "", source: String = "", enabled: Bool = true, style: BlockStyle = .init(), table: TableData? = nil, asset: DocumentAsset? = nil, slider: SliderConfiguration? = nil, plotKind: String? = nil, timerInterval: Double? = nil, column: Int? = nil, isValueDefinition: Bool? = nil, interaction: PlotInteractionConfiguration? = nil, statisticalPlot: StatisticalPlotConfiguration? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.source = source; self.enabled = enabled; self.style = style; self.table = table; self.asset = asset; self.slider = slider; self.plotKind = plotKind; self.timerInterval = timerInterval; self.column = column
        self.isValueDefinition = isValueDefinition
        self.interaction = interaction
        self.statisticalPlot = statisticalPlot
    }
}
public struct WorkspaceSettings: Codable, Equatable, Sendable {
    public var angleMode: String
    public var precision: Int
    /// Learning-mode display preference. Missing in older documents; the
    /// professional precision remains in the original `precision` field.
    public var learningPrecision: Int?
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double
    public var zMin: Double
    public var zMax: Double
    public var showGrid: Bool
    public var notebookColumns: Int?
    /// Decimal UInt64 text preserves the seed through JSON tools that use Double.
    /// Missing means zero; recalculation does not silently reseed a simulation.
    public var randomSeed: String?
    public var camera3D: CameraConfiguration?
    public init(angleMode: String = "radians", precision: Int = 15, xMin: Double = -10, xMax: Double = 10, yMin: Double = -10, yMax: Double = 10, zMin: Double = -10, zMax: Double = 10, showGrid: Bool = true, notebookColumns: Int? = nil, randomSeed: String? = nil, camera3D: CameraConfiguration? = nil, learningPrecision: Int? = nil) {
        self.angleMode = angleMode; self.precision = precision; self.xMin = xMin; self.xMax = xMax; self.yMin = yMin; self.yMax = yMax; self.zMin = zMin; self.zMax = zMax; self.showGrid = showGrid; self.notebookColumns = notebookColumns
        self.randomSeed = randomSeed
        self.camera3D = camera3D
        self.learningPrecision = learningPrecision
    }
}
public struct WorkspaceDocument: Codable, Identifiable, Equatable, Sendable {
    /// Independent of the application build and marketing version.
    public static let currentSchemaVersion = 1
    public var schemaVersion: Int
    public var id: UUID
    public var title: String
    public var revision: UUID
    public var mode: WorkspaceMode
    public var blocks: [MathBlock]
    public var variables: [String: Double]
    public var settings: WorkspaceSettings
    public var actionState: ActionExecutionState?
    public init(schemaVersion: Int = WorkspaceDocument.currentSchemaVersion, id: UUID = UUID(), title: String = "Untitled", revision: UUID = UUID(), mode: WorkspaceMode = .learning, blocks: [MathBlock] = [], variables: [String: Double] = [:], settings: WorkspaceSettings = .init(), actionState: ActionExecutionState? = nil) {
        self.schemaVersion = schemaVersion; self.id = id; self.title = title; self.revision = revision; self.mode = mode; self.blocks = blocks; self.variables = variables; self.settings = settings
        self.actionState = actionState
    }
    public func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion else { throw DocumentError.unsupportedVersion(schemaVersion) }
        _ = try actionState?.validated()
        _ = try settings.camera3D?.validated()
        guard Set(blocks.map(\.id)).count == blocks.count else { throw DocumentError.invalid("Block identifiers must be unique") }
        guard [settings.xMin, settings.xMax, settings.yMin, settings.yMax, settings.zMin, settings.zMax].allSatisfy(\.isFinite), settings.xMin < settings.xMax, settings.yMin < settings.yMax, settings.zMin < settings.zMax else { throw DocumentError.invalid("Plot bounds must be finite and ordered") }
        guard (1...256).contains(settings.precision), ["radians", "degrees"].contains(settings.angleMode) else { throw DocumentError.invalid("Precision must be 1...256 and angleMode radians or degrees") }
        if let precision = settings.learningPrecision, !(1...15).contains(precision) {
            throw DocumentError.invalid("Learning display precision must be 1...15")
        }
        if let seed = settings.randomSeed {
            guard !seed.isEmpty, seed.utf8.allSatisfy({ (48...57).contains($0) }), UInt64(seed) != nil else { throw DocumentError.invalid("randomSeed must be decimal UInt64 text") }
        }
        guard variables.values.allSatisfy(\.isFinite) else { throw DocumentError.invalid("Variables must be finite") }
        let columns = settings.notebookColumns ?? 1
        guard (1...4).contains(columns) else { throw DocumentError.invalid("Notebook columns must be 1...4") }
        for block in blocks {
            _ = try block.statisticalPlot?.validated()
            if let interaction = block.interaction {
                guard [.plot2D, .plot3D].contains(block.kind) else { throw DocumentError.invalid("Plot interactions require a graph block") }
                _ = try interaction.validated()
            }
            if block.isValueDefinition == true, block.kind != .expression { throw DocumentError.invalid("Explicit value definitions require an expression block") }
            guard (0..<columns).contains(block.column ?? 0) else { throw DocumentError.invalid("A block's column must exist in the notebook layout") }
            guard block.style.lineWidth.isFinite, block.style.lineWidth > 0, block.style.opacity.isFinite, (0...1).contains(block.style.opacity) else { throw DocumentError.invalid("Invalid block style") }
            if let expression = block.style.colorExpression, expression.utf8.count > 65_536 { throw DocumentError.invalid("A color formula may contain at most 65536 UTF-8 bytes") }
            if let table = block.table, !table.rows.allSatisfy({ $0.count == table.columns.count }) { throw DocumentError.invalid("Table rows have inconsistent column counts") }
            if let table = block.table, let chart = table.chart { _ = try chart.validated(columnCount: table.columns.count) }
            if let slider = block.slider { _ = try slider.validated() }
            if let interval = block.timerInterval {
                guard block.kind == .action, interval.isFinite, (0.02...86_400).contains(interval) else { throw DocumentError.invalid("Timer intervals require an action block and must be 0.02...86400 seconds") }
            }
        }
        return self
    }
    public func search(_ query: String) -> [MathBlock] {
        blocks.filter { block in
            block.title.localizedCaseInsensitiveContains(query)
                || block.source.localizedCaseInsensitiveContains(query)
                || (block.table?.columns.contains { $0.localizedCaseInsensitiveContains(query) } ?? false)
                || (block.table?.rows.contains { row in row.contains { $0.localizedCaseInsensitiveContains(query) } } ?? false)
        }
    }
}
public enum DocumentError: Error, LocalizedError, Sendable {
    case invalidVersionHeader
    case invalid(String), unsupportedVersion(Int), conflict(expected: UUID, actual: UUID), exists(String), missing(String)
    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .invalidVersionHeader: return "A workspace must declare an integer schemaVersion."
        case .unsupportedVersion(let version):
            if version > WorkspaceDocument.currentSchemaVersion {
                return "Document schema \(version) is newer than this reader supports"
            }
            return "Document schema \(version) is unsupported. This reader supports schema \(WorkspaceDocument.currentSchemaVersion)."
        case .conflict(let expected, let actual): return "External changes detected; expected revision \(expected), found \(actual). Reload before saving."
        case .exists(let path): return "A file already exists at \(path)"
        case .missing(let path): return "No document exists at \(path)"
        }
    }
}

