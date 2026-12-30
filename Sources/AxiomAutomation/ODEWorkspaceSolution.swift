import Foundation
import AxiomMath
import AxiomNumerics
import AxiomDocument

public struct ODEWorkspaceSample: Codable, Equatable, Sendable {
    public let time: Double
    public let state: [Double]
    public init(time: Double, state: [Double]) { self.time = time; self.state = state }
}

public enum ODEPlotSelection: Codable, Equatable, Sendable {
    case none
    case timeSeries(states: [Int])
    case phase2D(x: Int, y: Int)
    case phase3D(x: Int, y: Int, z: Int)

    private enum CodingKeys: String, CodingKey { case kind, states, x, y, z }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(String.self, forKey: .kind) {
        case "none": self = .none
        case "timeSeries": self = .timeSeries(states: try values.decode([Int].self, forKey: .states))
        case "phase2D": self = .phase2D(x: try values.decode(Int.self, forKey: .x), y: try values.decode(Int.self, forKey: .y))
        case "phase3D": self = .phase3D(x: try values.decode(Int.self, forKey: .x), y: try values.decode(Int.self, forKey: .y), z: try values.decode(Int.self, forKey: .z))
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "ODE plot kind must be none, timeSeries, phase2D or phase3D")
        }
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none: try values.encode("none", forKey: .kind)
        case .timeSeries(let states):
            try values.encode("timeSeries", forKey: .kind); try values.encode(states, forKey: .states)
        case .phase2D(let x, let y):
            try values.encode("phase2D", forKey: .kind); try values.encode(x, forKey: .x); try values.encode(y, forKey: .y)
        case .phase3D(let x, let y, let z):
            try values.encode("phase3D", forKey: .kind); try values.encode(x, forKey: .x); try values.encode(y, forKey: .y); try values.encode(z, forKey: .z)
        }
    }
}

public struct ODEPlotBounds: Codable, Equatable, Sendable {
    public let xMin: Double
    public let xMax: Double
    public let yMin: Double
    public let yMax: Double
    public let zMin: Double?
    public let zMax: Double?
    public init(xMin: Double, xMax: Double, yMin: Double, yMax: Double, zMin: Double? = nil, zMax: Double? = nil) {
        self.xMin = xMin; self.xMax = xMax; self.yMin = yMin; self.yMax = yMax; self.zMin = zMin; self.zMax = zMax
    }
}

public struct ODEWorkspaceInsertion: Codable, Sendable {
    public let blocks: [MathBlock]
    /// The revision used by the calculation, never the revision at button time.
    public let expectedRevision: UUID
    public let bounds: ODEPlotBounds?
    public init(blocks: [MathBlock], expectedRevision: UUID, bounds: ODEPlotBounds? = nil) {
        self.blocks = blocks; self.expectedRevision = expectedRevision; self.bounds = bounds
    }

    /// The same atomic value transition is used by document undo and by agents.
    /// Callers that persist the returned value retain their usual disk-conflict
    /// coordination; this method performs no file write or hidden side effect.
    public func applying(to document: WorkspaceDocument) throws -> WorkspaceDocument {
        guard document.revision == expectedRevision else {
            throw DocumentError.conflict(expected: expectedRevision, actual: document.revision)
        }
        var result = document
        result.blocks += blocks
        if let bounds {
            let pairs = [(bounds.xMin, bounds.xMax), (bounds.yMin, bounds.yMax)]
            guard pairs.allSatisfy({ $0.0.isFinite && $0.1.isFinite && $0.0 < $0.1 && ($0.1 - $0.0).isFinite }),
                  (bounds.zMin == nil) == (bounds.zMax == nil) else {
                throw AutomationError.invalidArgument("ODE viewport bounds must be finite increasing intervals")
            }
            result.settings.xMin = bounds.xMin; result.settings.xMax = bounds.xMax
            result.settings.yMin = bounds.yMin; result.settings.yMax = bounds.yMax
            if let lower = bounds.zMin, let upper = bounds.zMax {
                guard lower.isFinite, upper.isFinite, lower < upper, (upper - lower).isFinite else {
                    throw AutomationError.invalidArgument("ODE depth bounds must be a finite increasing interval")
                }
                result.settings.zMin = lower; result.settings.zMax = upper
            }
        }
        result.revision = UUID()
        return try result.validated()
    }
}

/// Adapts returned samples to editable document data. It performs no ODE
/// integration and never substitutes trial/rejected steps for committed samples.
public struct ODEWorkspaceSolution: Sendable {
    public let request: AutomationRequest
    public let rawResult: JSONValue
    public let variable: String
    public let stateNames: [String]
    public let expressions: [String]
    public let samples: [ODEWorkspaceSample]
    public let method: String
    public let requestedEndTime: Double
    public let finalTime: Double
    public let adaptive: ODEResult?
    public let calculationDocumentID: UUID?
    public let calculationRevision: UUID?

    public init(value: JSONValue, request: AutomationRequest) throws {
        try Task.checkCancellation()
        guard request.operation == "ode" else { throw AutomationError.invalidArgument("This result is not an ODE calculation") }
        self.request = request
        rawResult = value
        calculationDocumentID = request.arguments["document"]?["id"].stringValue.flatMap(UUID.init(uuidString:))
        calculationRevision = request.arguments["document"]?["revision"].stringValue.flatMap(UUID.init(uuidString:))
        if value.arrayValue != nil {
            let points = try value.decode([ODEPoint].self)
            try Task.checkCancellation()
            guard let first = points.first, let last = points.last,
                  let requestedEnd = request.arguments["upper"]?.numberValue,
                  requestedEnd.isFinite, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                throw AutomationError.invalidArgument("RK4 result must retain finite returned samples and the requested endpoint")
            }
            let requestedMethod = request.arguments["method"]?.stringValue ?? (request.arguments["steps"] == nil ? "dormandPrince54" : "rk4")
            guard requestedMethod == "rk4", first.x == (request.arguments["x0"]?.numberValue ?? 0),
                  first.y == request.arguments["y0"]?.numberValue else {
                throw AutomationError.invalidArgument("RK4 samples do not match their original calculation request")
            }
            variable = "x"; stateNames = ["y"]
            expressions = [request.arguments["expression"]?.stringValue ?? ""]
            method = "rk4"
            requestedEndTime = requestedEnd
            finalTime = last.x
            samples = points.map { ODEWorkspaceSample(time: $0.x, state: [$0.y]) }
            adaptive = nil
        } else {
            let result = try value.decode(ODEResult.self)
            try Task.checkCancellation()
            guard let variable = value["variable"].stringValue,
                  let names = value["stateNames"].arrayValue,
                  let sources = value["expressions"].arrayValue else {
                throw AutomationError.invalidArgument("Adaptive ODE results must retain their variable, state names and derivative expressions")
            }
            let decodedVariable = try MathEngine.validatedIdentifier(variable)
            let decodedNames = try names.map {
                guard let text = $0.stringValue else { throw AutomationError.invalidArgument("An ODE state name is not text") }
                return try MathEngine.validatedIdentifier(text)
            }
            let decodedExpressions = try sources.map {
                guard let text = $0.stringValue else { throw AutomationError.invalidArgument("An ODE derivative expression is not text") }
                return text
            }
            guard !decodedNames.isEmpty, decodedNames.count == decodedExpressions.count,
                  Set(decodedNames).count == decodedNames.count, !decodedNames.contains(decodedVariable),
                  let first = result.samples.first, let last = result.samples.last,
                  first.time == result.initialTime, last.time == result.finalTime, last.state == result.finalState,
                  result.requestedEndTime.isFinite,
                  result.samples.allSatisfy({ $0.time.isFinite && $0.state.count == decodedNames.count && $0.state.allSatisfy(\.isFinite) }),
                  result.events.allSatisfy({ $0.time.isFinite && $0.state.count == decodedNames.count && $0.state.allSatisfy(\.isFinite) && $0.value.isFinite && $0.timeBracket.count == 2 && $0.timeBracket.allSatisfy(\.isFinite) }) else {
                throw AutomationError.invalidArgument("The ODE result has missing, nonfinite or inconsistent committed samples/event coordinates")
            }
            guard result.initialTime == (request.arguments["x0"]?.numberValue ?? 0),
                  result.requestedEndTime == request.arguments["upper"]?.numberValue,
                  decodedVariable == MathEngine.canonicalIdentifier(request.arguments["variable"]?.stringValue ?? "x") else {
                throw AutomationError.invalidArgument("The ODE result does not match its original independent variable and requested interval")
            }
            self.variable = decodedVariable
            stateNames = decodedNames
            expressions = decodedExpressions
            adaptive = result
            samples = result.samples.map { ODEWorkspaceSample(time: $0.time, state: $0.state) }
            method = result.method
            requestedEndTime = result.requestedEndTime
            finalTime = result.finalTime
        }
    }

    public var statusLabel: String {
        guard let result = adaptive else { return "固定步长返回结果（接口未报告停止状态）" }
        switch result.stopReason {
        case .reachedEnd: return "已到达请求终点"
        case .terminalEvent: return "已按终止事件停止"
        case .maximumSteps: return "达到步数上限，保留部分解"
        case .stepSizeUnderflow: return "步长无法继续缩小，保留部分解"
        case .nonFiniteDerivative: return "导数出现非有限值，保留部分解"
        case .nonFiniteState: return "状态出现非有限值，保留部分解"
        case .derivativeFailure: return "导数求值失败，保留部分解"
        case .eventFailure: return "事件求值失败，保留部分解"
        case .eventLocationFailed: return "事件定位失败，保留部分解"
        }
    }

    public var plotResourceMessage: String? {
        samples.count > PlotDataSource.maximumPointCount
            ? "返回样本超过点列表绘图的 \(PlotDataSource.maximumPointCount) 点限制；完整采样表与求解记录仍可保存。"
            : nil
    }

    public func insertion(in workspace: WorkspaceDocument, plot: ODEPlotSelection = .none, fitBounds: Bool = false) throws -> ODEWorkspaceInsertion {
        try Task.checkCancellation()
        guard let calculationRevision, let calculationDocumentID,
              calculationRevision == workspace.revision, calculationDocumentID == workspace.id else {
            throw AutomationError.invalidArgument("文档已不同于求解时的快照，请在当前文档中重新计算后保存结果。")
        }
        if plot != .none {
            if let plotResourceMessage { throw AutomationError.invalidArgument(plotResourceMessage) }
            let engine = try WorkspaceEvaluator.makeEngine(workspace).0
            guard !engine.functionNames.contains("polyline") else {
                throw AutomationError.invalidArgument("文档已定义同名 polyline 函数，连接样本的绘图指令无法使用；可选择仅保存表格。")
            }
        }
        let prefix = uniquePrefix(in: workspace)
        let columns = [prefix + "time_" + variable] + stateNames.map { prefix + "state_" + $0 }
        let rows = try samples.enumerated().map { index, sample -> [String] in
            if index & 255 == 0 { try Task.checkCancellation() }
            // Swift's round-trip Double representation retains each stored
            // binary64 value; display precision never rounds the saved data.
            return ([sample.time] + sample.state).map { String($0) }
        }
        var blocks = [MathBlock(kind: .table, title: "ODE 实际采样点", table: TableData(columns: columns, rows: rows))]
        let statusColumns = ["method", "stop_reason", "success", "requested_end", "actual_final", "samples", "accepted_steps", "rejected_steps", "message"].map { prefix + "report_" + $0 }
        let stopDescription: String = adaptive?.stopReason.rawValue ?? "notReported"
        let successDescription: String = adaptive.map { String($0.success) } ?? "notReported"
        let acceptedDescription: String = adaptive.map { String($0.acceptedSteps) } ?? "notReported"
        let rejectedDescription: String = adaptive.map { String($0.rejectedSteps) } ?? "notReported"
        let messageDescription: String = adaptive?.message ?? "The fixed-step RK4 API returned samples without a stop status or error estimate."
        let statusRow: [String] = [method, stopDescription, successDescription,
                                  String(requestedEndTime), String(finalTime), String(samples.count),
                                  acceptedDescription, rejectedDescription, messageDescription]
        blocks.append(MathBlock(kind: .table, title: "ODE 停止状态", table: TableData(columns: statusColumns, rows: [statusRow])))
        if let events = adaptive?.events, !events.isEmpty {
            let eventNames = (["event_id", "event_index", "event_time"] + stateNames.map { "event_state_" + $0 }
                + ["event_value", "bracket_lower", "bracket_upper", "iterations", "direction", "terminal", "at_initial"]).map { prefix + $0 }
            let eventRows = events.map { event in
                let coordinates = [event.id, String(event.index), String(event.time)] + event.state.map { String($0) }
                let metadata = [String(event.value), String(event.timeBracket[0]), String(event.timeBracket[1]), String(event.iterations),
                                event.crossingDirection.rawValue, String(event.terminal), String(event.atInitialPoint)]
                return coordinates + metadata
            }
            blocks.append(MathBlock(kind: .table, title: "ODE 已定位事件", table: TableData(columns: eventNames, rows: eventRows)))
        }
        let audit = JSONValue.object(["request": try .from(request), "result": rawResult])
        let mappings = zip([variable] + stateNames, columns).map { pair in "\(pair.0) → \(pair.1)" }.joined(separator: "\n")
        let note = """
        # ODE 求解记录

        \(statusLabel)

        采样表完整保留求解器实际返回的初始点与已提交端点。拒绝的试步没有加入轨迹；未返回的请求终点没有补齐。事件表保留求解器实际报告的事件坐标与数值定位区间。

        数值使用 binary64。自适应方法返回的误差估计仅用于局部误差控制，不是严格的全局误差证明。固定步长 RK4 接口没有提供误差估计。图形折线只连接已保存样本。

        变量与列名：
        \(mappings)

        下方保存本次请求的原始文档上下文及完整原始结果，包含试步、事件与诊断；编辑上方表格不会篡改这份计算记录。

        ```json
        \(try audit.json())
        ```
        """
        blocks.append(MathBlock(kind: .note, title: "ODE 原始请求与结果", source: note))
        let curves = try plotBlocks(plot, columns: columns)
        blocks += curves
        let bounds: ODEPlotBounds?
        if fitBounds, !curves.isEmpty { bounds = try plotBounds(plot) } else { bounds = nil }
        return ODEWorkspaceInsertion(blocks: blocks, expectedRevision: calculationRevision, bounds: bounds)
    }

    private func uniquePrefix(in document: WorkspaceDocument) -> String {
        var used = Set(document.variables.keys.map(MathEngine.canonicalIdentifier))
        used.formUnion(MathEngine.builtinFunctionNames); used.formUnion(MathEngine.builtinConstantNames)
        for block in document.blocks {
            used.formUnion(block.table?.columns.map(MathEngine.canonicalIdentifier) ?? [])
            if let slider = block.slider { used.insert(MathEngine.canonicalIdentifier(slider.variable)) }
            if block.kind == .expression, let equal = block.source.firstIndex(of: "=") {
                let left = String(block.source[..<equal]).trimmingCharacters(in: .whitespacesAndNewlines)
                let name = left.firstIndex(of: "(").map { String(left[..<$0]) } ?? left
                if let valid = try? MathEngine.validatedIdentifier(name) { used.insert(valid) }
            }
            // Also reserve regression coefficients and other named dependencies
            // that are present in expressions but not explicit assignments.
            if block.kind == .expression, let expression = try? MathEngine().parse(block.source) {
                used.formUnion(expression.symbols)
                used.formUnion(expression.functionCalls)
            }
        }
        var suffix = 1
        while used.contains(where: { $0.hasPrefix("ode_\(suffix)_") }) { suffix += 1 }
        return "ode_\(suffix)_"
    }

    private func plotBlocks(_ selection: ODEPlotSelection, columns: [String]) throws -> [MathBlock] {
        let palette = ["#0A84FF", "#FF9F0A", "#BF5AF2", "#30D158", "#FF453A", "#64D2FF"]
        func stateColumn(_ index: Int) throws -> String {
            guard stateNames.indices.contains(index) else { throw AutomationError.invalidArgument("The selected ODE state is outside this solution") }
            return columns[index + 1]
        }
        switch selection {
        case .none: return []
        case .timeSeries(let indices):
            guard !indices.isEmpty, Set(indices).count == indices.count else { throw AutomationError.invalidArgument("Select at least one distinct state for a time trajectory") }
            return try indices.enumerated().map { order, index in
                let state = try stateColumn(index)
                return MathBlock(kind: .plot2D, title: "ODE \(stateNames[index])(\(variable)) · 返回样本折线",
                    source: "polyline((\(columns[0]),\(state)))", style: BlockStyle(color: palette[order % palette.count]))
            }
        case .phase2D(let x, let y):
            let first = try stateColumn(x), second = try stateColumn(y)
            return [MathBlock(kind: .plot2D, title: "ODE 相轨迹 · \(stateNames[x]), \(stateNames[y])", source: "polyline((\(first),\(second)))")]
        case .phase3D(let x, let y, let z):
            let first = try stateColumn(x), second = try stateColumn(y), third = try stateColumn(z)
            return [MathBlock(kind: .plot3D, title: "ODE 相轨迹 · \(stateNames[x]), \(stateNames[y]), \(stateNames[z])",
                source: "polyline((\(first),\(second),\(third)))", plotKind: "curve")]
        }
    }

    private func plotBounds(_ selection: ODEPlotSelection) throws -> ODEPlotBounds? {
        let x: [Double], y: [Double], z: [Double]?
        switch selection {
        case .none: return nil
        case .timeSeries(let indices):
            x = samples.map(\.time)
            y = samples.flatMap { sample in indices.map { sample.state[$0] } }
            z = nil
        case .phase2D(let a, let b): x = samples.map { $0.state[a] }; y = samples.map { $0.state[b] }; z = nil
        case .phase3D(let a, let b, let c):
            x = samples.map { $0.state[a] }; y = samples.map { $0.state[b] }; z = samples.map { $0.state[c] }
        }
        let horizontal = try Self.fittedRange(x), vertical = try Self.fittedRange(y)
        let depth = try z.map(Self.fittedRange)
        return ODEPlotBounds(xMin: horizontal.0, xMax: horizontal.1, yMin: vertical.0, yMax: vertical.1, zMin: depth?.0, zMax: depth?.1)
    }

    private static func fittedRange(_ values: [Double]) throws -> (Double, Double) {
        guard let lower = values.min(), let upper = values.max(), lower.isFinite, upper.isFinite else {
            throw AutomationError.invalidArgument("No finite ODE samples are available to fit the viewport")
        }
        var start = lower, end = upper
        if start == end {
            let margin = max(1, abs(start) * 0.05)
            if (lower - margin).isFinite { start = lower - margin }
            if (upper + margin).isFinite { end = upper + margin }
        } else {
            let span = upper - lower
            guard span.isFinite else { throw AutomationError.invalidArgument("样本跨度超过单个有限视口范围；可关闭坐标适配，完整保存数据。") }
            let margin = span * 0.05
            if (lower - margin).isFinite, (upper + margin).isFinite, ((upper + margin) - (lower - margin)).isFinite {
                start = lower - margin; end = upper + margin
            }
        }
        guard start < end, (end - start).isFinite else { throw AutomationError.invalidArgument("The actual ODE samples cannot be fitted in a finite numerical viewport") }
        return (start, end)
    }
}
