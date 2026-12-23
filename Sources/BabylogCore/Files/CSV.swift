import Foundation

/// RFC 4180 comma-separated values.
enum CSV {
    static func encode(_ rows: [[String]]) -> String {
        rows.map { $0.map(field).joined(separator: ",") + "\r\n" }.joined()
    }

    private static func field(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func decode(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = (text.first == "\u{FEFF}" ? String(text.dropFirst()) : text).makeIterator()
        var pending = iterator.next()

        func endRow() {
            row.append(field)
            if row != [""] { rows.append(row) }
            row = []
            field = ""
        }

        while let character = pending {
            pending = iterator.next()
            if quoted {
                if character == "\"" {
                    if pending == "\"" {
                        field.append("\"")
                        pending = iterator.next()
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"" {
                quoted = true
            } else if character == "," {
                row.append(field)
                field = ""
            } else if character.isNewline {
                endRow()
            } else {
                field.append(character)
            }
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}

struct CSVTable: Sendable {
    struct Row: Sendable {
        /// 1 for the first row after the header.
        let number: Int
        let cells: [(column: String, value: String)]
        let values: [String: String]

        subscript(column: String) -> String? {
            let value = values[column]?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
    }

    let rows: [Row]

    init(_ text: String) {
        let records = CSV.decode(text)
        guard let header = records.first?.map({ $0.trimmingCharacters(in: .whitespaces) }) else {
            rows = []
            return
        }
        rows = records.dropFirst().enumerated().map { index, record in
            Row(
                number: index + 1,
                cells: zip(header, record).map { ($0, $1) },
                values: Dictionary(zip(header, record), uniquingKeysWith: { first, _ in first })
            )
        }
    }
}
