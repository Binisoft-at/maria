import Foundation

/// Small, forgiving RFC 4180 CSV reader/writer.
/// Handles quotes, escaped quotes, multi-line fields, `,` `;` or tab delimiters,
/// byte-order marks and Markdown code fences that AIs like to wrap CSV in.
public enum CSV {
    public struct Record: Hashable, Sendable {
        /// 1-based line number where the record starts (after sanitising).
        public var line: Int
        public var fields: [String]
    }

    /// Removes BOMs, normalises newlines and strips ``` fences and chatter around a fenced block.
    public static func sanitize(_ raw: String) -> String {
        var text = raw
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")

        let lines = text.components(separatedBy: "\n")
        let fenceIndices = lines.indices.filter { lines[$0].trimmed.hasPrefix("```") }
        if fenceIndices.count >= 2 {
            // Keep only the content of the first fenced block.
            let open = fenceIndices[0]
            let close = fenceIndices[1]
            text = lines[(open + 1)..<close].joined(separator: "\n")
        } else if fenceIndices.count == 1 {
            var copy = lines
            copy.remove(at: fenceIndices[0])
            text = copy.joined(separator: "\n")
        }
        return text
    }

    /// Picks the delimiter that occurs most often outside quotes in the first non-empty line.
    public static func detectDelimiter(_ text: String) -> Character {
        let firstLine = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        var counts: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var inQuotes = false
        for ch in firstLine {
            if ch == "\"" { inQuotes.toggle() }
            else if !inQuotes, counts[ch] != nil { counts[ch, default: 0] += 1 }
        }
        let best = counts.max { a, b in
            if a.value != b.value { return a.value < b.value }
            // Prefer comma on ties.
            return a.key != ","
        }
        return (best?.value ?? 0) > 0 ? best!.key : ","
    }

    public static func parse(_ raw: String, delimiter: Character? = nil) -> [Record] {
        let text = sanitize(raw)
        let sep = delimiter ?? detectDelimiter(text)
        var records: [Record] = []
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        var line = 1
        var recordLine = 1
        var fieldWasQuoted = false

        var iterator = Array(text).makeIterator()
        var pending: Character? = nil

        func endField() {
            fields.append(fieldWasQuoted ? field : field.trimmed)
            field = ""
            fieldWasQuoted = false
        }
        func endRecord() {
            endField()
            if !(fields.count == 1 && fields[0].isEmpty) {
                records.append(Record(line: recordLine, fields: fields))
            }
            fields = []
        }

        while let ch = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if ch == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" {
                            field.append("\"")
                        } else {
                            inQuotes = false
                            pending = next
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    if ch == "\n" { line += 1 }
                    field.append(ch)
                }
                continue
            }
            switch ch {
            case "\"":
                if field.trimmed.isEmpty {
                    field = ""
                    inQuotes = true
                    fieldWasQuoted = true
                } else {
                    field.append(ch)
                }
            case sep:
                endField()
            case "\n":
                endRecord()
                line += 1
                recordLine = line
            default:
                field.append(ch)
            }
        }
        if !field.isEmpty || !fields.isEmpty || fieldWasQuoted {
            endRecord()
        }
        return records
    }

    public static func escape(_ value: String, delimiter: Character = ",") -> String {
        // Scalars, not Characters: "\r\n" is one Character and would not match "\n" – such a field must be quoted
        // too, and so must one that starts or ends with any whitespace (unquoted fields are trimmed when read).
        let needsQuotes = value.contains(delimiter)
            || value.unicodeScalars.contains { $0 == "\"" || $0 == "\n" || $0 == "\r" }
            || (value.first?.isWhitespace ?? false) || (value.last?.isWhitespace ?? false)
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func serialize(_ rows: [[String]], delimiter: Character = ",") -> String {
        rows.map { row in row.map { escape($0, delimiter: delimiter) }.joined(separator: String(delimiter)) }
            .joined(separator: "\n") + "\n"
    }
}
