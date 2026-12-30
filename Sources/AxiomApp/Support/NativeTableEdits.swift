#if os(macOS)
import Foundation
import AxiomDocument

/// Each edit returns one complete table so undo and autosave never observe a
/// header count that disagrees with the cells or a stale chart column index.
enum NativeTableEdits {
    static func removingColumn(_ index: Int, from source: TableData) throws -> TableData {
        guard source.columns.indices.contains(index), source.rows.allSatisfy({ $0.count == source.columns.count }) else {
            throw DocumentError.invalid("The selected table column does not exist or the rows are inconsistent")
        }
        var result = source
        result.columns.remove(at: index)
        for row in result.rows.indices { result.rows[row].remove(at: index) }
        if var chart = result.chart {
            if chart.column == index { result.chart = nil }
            else if chart.column > index { chart.column -= 1; result.chart = chart }
        }
        return result
    }

    static func addingColumn(to source: TableData) -> TableData {
        var result = source
        var number = source.columns.count + 1
        while result.columns.contains("c\(number)") { number += 1 }
        result.columns.append("c\(number)")
        for row in result.rows.indices { result.rows[row].append("") }
        return result
    }

    static func addingRow(to source: TableData) -> TableData {
        var result = source
        if result.columns.isEmpty {
            result.columns = ["x", "y"]
            result.rows = result.rows.map { _ in ["", ""] }
        }
        result.rows.append(Array(repeating: "", count: result.columns.count))
        return result
    }

    static func replacing(_ replacement: TableData, preservingChartFrom source: TableData) -> TableData {
        var result = replacement
        guard var chart = source.chart, source.columns.indices.contains(chart.column) else { return result }
        let previousName = source.columns[chart.column]
        guard source.columns.filter({ $0 == previousName }).count == 1 else { return result }
        let matches = replacement.columns.indices.filter { replacement.columns[$0] == previousName }
        guard matches.count == 1, let newIndex = matches.first else { return result }
        chart.column = newIndex
        result.chart = chart
        return result
    }
}
#endif
