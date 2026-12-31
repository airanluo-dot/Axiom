import Foundation

public enum DelimitedText {
    /// RFC 4180 quoting, embedded newlines, escaped quotes, CRLF and trailing empty cells.
    /// Delimiters are syntax even when a following scalar combines with them
    /// into one displayed character. Cell contents keep their original spelling.
    public static func decode(_ input: String, delimiter: Character = ",", hasHeader: Bool = true) throws -> TableData {
        let scalars = input.unicodeScalars
        let separator = Array(String(delimiter).unicodeScalars)
        var i = scalars.startIndex
        if scalars.first == "\u{FEFF}" { scalars.formIndex(after: &i) }
        var rows: [[String]] = [], row: [String] = []
        var field = ""
        enum State { case start, unquoted, quoted, closed }
        var state = State.start
        var steps = 0

        func finishField() {
            row.append(field)
            field = ""
            state = .start
        }
        func finishRow() throws {
            finishField()
            if let first = rows.first, first.count != row.count {
                throw DocumentError.invalid("CSV/TSV rows have inconsistent column counts")
            }
            rows.append(row)
            row = []
        }

        while i != scalars.endIndex {
            if steps.isMultiple(of: 4096) { try Task.checkCancellation() }
            steps += 1
            let scalar = scalars[i]
            let start = i
            scalars.formIndex(after: &i)
            if state == .quoted {
                if scalar == "\"" {
                    if i != scalars.endIndex, scalars[i] == "\"" {
                        field.unicodeScalars.append(scalar)
                        scalars.formIndex(after: &i)
                    } else {
                        state = .closed
                    }
                } else {
                    field.unicodeScalars.append(scalar)
                }
            } else if scalar == separator.first, separator.count == 1 || scalars[start...].starts(with: separator) {
                if separator.count > 1 { scalars.formIndex(&i, offsetBy: separator.count - 1) }
                finishField()
            } else if scalar == "\n" || scalar == "\r" {
                if scalar == "\r", i != scalars.endIndex, scalars[i] == "\n" { scalars.formIndex(after: &i) }
                try finishRow()
            } else if scalar == "\"", state == .start {
                state = .quoted
            } else {
                guard state != .closed, scalar != "\"" else {
                    throw DocumentError.invalid("Unexpected text or quotation mark in delimited field")
                }
                field.unicodeScalars.append(scalar)
                state = .unquoted
            }
        }
        guard state != .quoted else { throw DocumentError.invalid("Unclosed quoted CSV/TSV field") }
        if !row.isEmpty || state != .start { try finishRow() }
        guard let first = rows.first else { return TableData(columns: [], rows: []) }
        let columns = hasHeader ? rows.removeFirst() : (1...first.count).map { "Column \($0)" }
        return TableData(columns: columns, rows: rows)
    }

    public static func encode(_ table: TableData, delimiter: Character = ",") -> String {
        if table.columns.isEmpty && table.rows.isEmpty { return "" }
        let separator = Array(String(delimiter).unicodeScalars)
        var output = ""
        func write(_ fields: [String]) {
            for (position, value) in fields.enumerated() {
                if position > 0 { output.append(delimiter) }
                let scalars = value.unicodeScalars
                // An unquoted first U+FEFF is indistinguishable from a file
                // signature. An empty record is ambiguous in other CSV readers.
                let quote = (output.isEmpty && scalars.first == "\u{FEFF}") ||
                    (fields.count == 1 && value.isEmpty) || scalars.indices.contains { index in
                        switch scalars[index] {
                        case "\r", "\n", "\"": return true
                        default: return scalars[index] == separator.first && (separator.count == 1 || scalars[index...].starts(with: separator))
                        }
                    }
                if quote {
                    output.append("\"")
                    for scalar in scalars {
                        if scalar == "\"" { output.append("\"") }
                        output.unicodeScalars.append(scalar)
                    }
                    output.append("\"")
                } else {
                    output.append(value)
                }
            }
            output.append("\r\n")
        }
        write(table.columns)
        for row in table.rows { write(row) }
        return output
    }
}
