import Foundation

extension MathNoteTokenizer {
    /// UTF-16 ranges of fenced code and matched backtick spans. Both note
    /// rendering and foreign Markdown import use these literal regions; math
    /// delimiters inside them remain editable source, never expressions.
    /// An unclosed fence protects the rest of the source. An unmatched inline
    /// backtick remains ordinary text, as required by Markdown code spans.
    public static func codeRanges(in source: String) -> [NSRange] {
        let units = Array(source.utf16)
        struct Line { var start: Int; var end: Int; var after: Int }
        struct Fence { var marker: UInt16; var length: Int; var start: Int }
        var lines: [Line] = []
        var lineStart = 0
        while lineStart < units.count {
            var lineEnd = lineStart
            while lineEnd < units.count, units[lineEnd] != 10, units[lineEnd] != 13 { lineEnd += 1 }
            var afterLine = lineEnd
            if afterLine < units.count {
                if units[afterLine] == 13, afterLine + 1 < units.count, units[afterLine + 1] == 10 { afterLine += 1 }
                afterLine += 1
            }
            lines.append(Line(start: lineStart, end: lineEnd, after: afterLine))
            lineStart = afterLine
        }

        var runs: [(start: Int, length: Int)] = [], cursor = 0
        while cursor < units.count {
            if units[cursor] == 96 {
                let start = cursor
                while cursor < units.count, units[cursor] == 96 { cursor += 1 }
                runs.append((start: start, length: cursor - start))
            } else { cursor += 1 }
        }
        // Index each next equally long run once. Literal regions are then
        // consumed in source order: an already opened inline span can close
        // at a line-start run without that run becoming a new fence. A real
        // fence encountered first ignores all inline-looking runs in its body.
        var next = Array<Int?>(repeating: nil, count: runs.count)
        var nearest: [Int: Int] = [:]
        for index in runs.indices.reversed() {
            next[index] = nearest[runs[index].length]
            nearest[runs[index].length] = index
        }

        func escaped(at position: Int) -> Bool {
            var start = position
            while start > 0, units[start - 1] == 92 { start -= 1 }
            return (position - start) % 2 == 1
        }
        var ranges: [NSRange] = [], open: Fence?
        var lineIndex = 0, runIndex = 0
        cursor = 0
        while cursor < units.count {
            while lineIndex < lines.count, lines[lineIndex].after <= cursor { lineIndex += 1 }
            let line = lines[lineIndex]
            if cursor == line.start {
                var markerStart = cursor
                while markerStart < line.end, markerStart - line.start < 3, units[markerStart] == 32 { markerStart += 1 }
                if markerStart < line.end, units[markerStart] == 96 || units[markerStart] == 126 {
                    let marker = units[markerStart]
                    var afterRun = markerStart
                    while afterRun < line.end, units[afterRun] == marker { afterRun += 1 }
                    let length = afterRun - markerStart
                    if let current = open {
                        if marker == current.marker, length >= current.length,
                           units[afterRun..<line.end].allSatisfy({ $0 == 32 || $0 == 9 }) {
                            ranges.append(NSRange(location: current.start, length: line.after - current.start))
                            open = nil
                            cursor = line.after; continue
                        }
                    } else if length >= 3, marker != 96 || !units[afterRun..<line.end].contains(96) {
                        open = Fence(marker: marker, length: length, start: line.start)
                    }
                }
            }
            if open != nil { cursor = line.after; continue }
            while runIndex < runs.count, runs[runIndex].start < cursor { runIndex += 1 }
            if runIndex < runs.count, runs[runIndex].start == cursor {
                if !escaped(at: cursor), let closing = next[runIndex] {
                    let after = runs[closing].start + runs[closing].length
                    ranges.append(NSRange(location: cursor, length: after - cursor))
                    cursor = after
                    runIndex = closing + 1
                } else { cursor += runs[runIndex].length; runIndex += 1 }
            } else { cursor += 1 }
        }
        if let open { ranges.append(NSRange(location: open.start, length: units.count - open.start)) }
        return ranges
    }
}
