import Foundation

/// Formats terminal help at word boundaries while keeping command names and option values intact.
struct HelpLayout {
    private static let synopsisPattern = try? NSRegularExpression(pattern: #"\[[^\[\]]+\]|\S+"#)
    let width: Int

    func paragraph(_ text: String, indent: Int = 0, continuationIndent: Int? = nil) -> String {
        wrap(text.split(whereSeparator: \.isWhitespace), indent: indent, continuationIndent: continuationIndent)
    }

    /// Keeps wrapped examples pasteable into a POSIX shell.
    func shellExample(_ text: String, indent: Int) -> String {
        if indent + text.count <= width {
            return String(repeating: " ", count: indent) + text
        }

        return HelpLayout(width: width - 2)
            .paragraph(text, indent: indent, continuationIndent: indent + 2)
            .replacingOccurrences(of: "\n", with: " \\\n")
    }

    func synopsis(_ text: Substring) -> String {
        let line = String(text)
        let matches = Self.synopsisPattern?.matches(in: line, range: NSRange(line.startIndex..., in: line))
        let tokens = matches?.compactMap { match in
            Range(match.range, in: line).map { line[$0] }
        } ?? text.split(whereSeparator: \.isWhitespace)
        return wrap(tokens, indent: 2, continuationIndent: 4)
    }

    private func wrap(_ words: [Substring], indent: Int, continuationIndent: Int?) -> String {
        var prefix = String(repeating: " ", count: indent)
        let continuation = String(repeating: " ", count: continuationIndent ?? indent)
        var lines: [String] = []
        var line = prefix
        for word in words {
            if line == prefix {
                line += word
            } else if line.count + word.count + 1 <= width {
                line += " " + word
            } else {
                lines.append(line)
                prefix = continuation
                line = prefix + word
            }
        }
        if line != prefix {
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// Localized sections contain a heading followed by tab-separated option names and descriptions.
    func section(
        _ text: String,
        including optionNames: Set<String>? = nil,
        defaultNotes: [String: String] = [:],
        additions: [String: String] = [:]
    ) -> String? {
        let rows = text.split(separator: "\n")
        guard let heading = rows.first else { return nil }
        let entries = rows.dropFirst().compactMap { row -> String? in
            let columns = row.split(separator: "\t", maxSplits: 1)
            guard columns.count == 2 else { return nil }
            let syntax = String(columns[0])
            let names = syntax.split { $0 == "," || $0.isWhitespace }.map(String.init)
            if let optionNames, !names.contains(where: optionNames.contains) {
                return nil
            }
            let defaultNote = names.lazy.compactMap { defaultNotes[$0] }.first
            return ([entry(syntax, description: String(columns[1]), defaultNote: defaultNote)]
                + names.compactMap { additions[$0] })
                .joined(separator: "\n")
        }
        guard !entries.isEmpty else { return nil }
        return ([paragraph(String(heading))] + entries).joined(separator: "\n")
    }

    func valueList(_ text: String) -> String {
        let rows = text.split(separator: "\n")
        guard let heading = rows.first else { return "" }
        let entries = rows.dropFirst().compactMap { row -> (String, String)? in
            let columns = row.split(separator: "\t", maxSplits: 1)
            guard columns.count == 2 else { return nil }
            return (String(columns[0]), String(columns[1]))
        }
        return valueList(heading: String(heading), entries: entries)
    }

    func valueList(heading: String, entries: [(String, String)], separator: String = "—") -> String {
        let lines = entries.map { value, description in
            paragraph("\(value) \(separator) \(description)", indent: 6, continuationIndent: 8)
        }
        return ([paragraph(heading, indent: 4)] + lines).joined(separator: "\n")
    }

    /// Aligns command and option descriptions, moving them below the label in narrow terminals.
    func entry(_ syntax: String, description: String, defaultNote: String? = nil) -> String {
        let label = "  " + syntax
        let descriptionColumn = 28
        let body = [description, defaultNote].compactMap { $0 }.joined(separator: " ")
        if label.count + 2 <= descriptionColumn && descriptionColumn + body.count <= width {
            return label + String(repeating: " ", count: descriptionColumn - label.count) + body
        }
        var words = description.split(whereSeparator: \.isWhitespace)
        if let defaultNote {
            words += defaultNote.count <= width - 4
                ? [defaultNote[...]]
                : defaultNote.split(whereSeparator: \.isWhitespace)
        }
        return paragraph(syntax, indent: 2, continuationIndent: 4) + "\n" +
            wrap(words, indent: 4, continuationIndent: nil)
    }
}
