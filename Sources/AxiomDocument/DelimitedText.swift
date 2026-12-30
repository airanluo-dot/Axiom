import Foundation

public enum DelimitedText {
    /// RFC 4180 quoted fields, embedded newlines, escaped quotes, CRLF, and trailing empty cells.
    public static func decode(_ input: String, delimiter: Character = ",", hasHeader: Bool = true) throws -> TableData {
        var rows: [[String]] = []; var row: [String] = []; var field = ""
        var quoted = false; var afterQuote = false; var atStart = true
        let chars = Array(input.hasPrefix("\u{FEFF}") ? String(input.dropFirst()) : input)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { quoted = false; afterQuote = true }
                } else { field.append(c) }
            } else if c == delimiter { row.append(field); field = ""; atStart = true; afterQuote = false }
            else if c == "\n" || c == "\r" || c == "\r\n" {
                row.append(field); rows.append(row); row = []; field = ""; atStart = true; afterQuote = false
                if c == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
            } else if c == "\"" && atStart { quoted = true; atStart = false }
            else {
                guard !afterQuote && c != "\"" else { throw DocumentError.invalid("Unexpected text or quotation mark in delimited field") }
                field.append(c); atStart = false
            }
            i += 1
        }
        guard !quoted else { throw DocumentError.invalid("Unclosed quoted CSV/TSV field") }
        if !row.isEmpty || !field.isEmpty || chars.last == delimiter || afterQuote { row.append(field); rows.append(row) }
        guard !rows.isEmpty else { return TableData(columns: [], rows: []) }
        let width = rows[0].count
        guard rows.allSatisfy({ $0.count == width }) else { throw DocumentError.invalid("CSV/TSV rows have inconsistent column counts") }
        let columns = hasHeader ? rows.removeFirst() : (1...width).map { "Column \($0)" }
        return TableData(columns: columns, rows: rows)
    }
    public static func encode(_ table: TableData, delimiter: Character = ",") -> String {
        func escaped(_ s: String) -> String {
            s.contains(delimiter) || s.contains("\"") || s.contains("\n") || s.contains("\r") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        return ([table.columns] + table.rows).map { $0.map(escaped).joined(separator: String(delimiter)) }.joined(separator: "\r\n") + "\r\n"
    }
}
