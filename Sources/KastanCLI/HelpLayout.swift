import Foundation

/// Formats terminal help at word boundaries while keeping command names and option values intact.
struct HelpLayout {
    private static let synopsisPattern = try? NSRegularExpression(pattern: #"\[[^\[\]]+\]|\S+"#)
    let width: Int

    func paragraph(_ text: String, indent: Int = 0, continuationIndent: Int? = nil) -> String {
        wrap(text.split(whereSeparator: \.isWhitespace), indent: indent, continuationIndent: continuationIndent)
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
    func section(_ text: String) -> String {
        text.split(separator: "\n").map { row in
            let columns = row.split(separator: "\t", maxSplits: 1)
            guard columns.count == 2 else { return paragraph(String(row)) }

            let option = "  " + columns[0]
            let description = String(columns[1])
            let descriptionColumn = 28
            if option.count + 2 <= descriptionColumn && descriptionColumn + description.count <= width {
                return option + String(repeating: " ", count: descriptionColumn - option.count) + description
            }
            return paragraph(String(columns[0]), indent: 2, continuationIndent: 4) + "\n" +
                paragraph(description, indent: 4)
        }.joined(separator: "\n")
    }
}
