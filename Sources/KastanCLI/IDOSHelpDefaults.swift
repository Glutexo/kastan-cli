import Foundation
import Kastan
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads concrete defaults from IDOS select controls. The library's search-options API exposes availability only.
enum IDOSHelpDefaults {
    private static let selectPattern = try? NSRegularExpression(
        pattern: #"<select\b([^>]*)>(.*?)</select\s*>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let optionPattern = try? NSRegularExpression(pattern: #"<option\b([^>]*)>"#, options: .caseInsensitive)
    private static let attributePattern = try? NSRegularExpression(
        pattern: #"(?:^|\s)([\w:-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>]+)))?"#
    )

    private static let optionsByField = [
        "AdvancedForm.MaxChange": "--max-transfers",
        "AdvancedForm.MinTime": "--min-transfer-time",
        "AdvancedForm.MaxTime": "--max-transfer-time",
        "AdvancedForm.MaxArcLength": "--max-walking-time",
        "AdvancedForm.MaxArcLengthCity": "--max-city-walking-time",
        "AdvancedForm.UseBeds": "--bed-or-couchette-preference",
    ]

    static func fetch(
        from baseURL: URL?, timetable: TransitTimetable, language: TransitLanguage
    ) async -> [String: String] {
        guard let baseURL, var endpoint = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return [:]
        }
        let languagePrefix = language == .english ? "/en" : ""
        endpoint.path = "\(languagePrefix)/\(timetable.identifier)/spojeni/"
        guard let url = endpoint.url,
              let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5)),
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8)
        else { return [:] }
        return values(in: html)
    }

    static func values(in html: String) -> [String: String] {
        var defaults: [String: String] = [:]
        for select in captures(selectPattern, in: html) {
            let selectAttributes = attributes(in: select[0])
            guard selectAttributes["disabled"] == nil,
                  let field = selectAttributes["name"],
                  let optionName = optionsByField[field]
            else { continue }
            let options = captures(optionPattern, in: select[1])
                .map { attributes(in: $0[0]) }
                .filter { $0["disabled"] == nil }
            let selected = options.first { $0["selected"] != nil } ?? options.first
            guard let value = selected?["value"] else { continue }
            if field == "AdvancedForm.UseBeds" {
                defaults[optionName] = ["0": "no-limitation", "1": "use", "2": "do-not-use"][value]
            } else if let minutes = Int(value), minutes >= (field == "AdvancedForm.MinTime" ? -1 : 0) {
                defaults[optionName] = String(minutes)
            }
        }
        return defaults
    }

    private static func attributes(in tag: String) -> [String: String] {
        captures(attributePattern, in: tag).reduce(into: [:]) { result, attribute in
            result[attribute[0].lowercased()] = attribute.dropFirst().first { !$0.isEmpty } ?? ""
        }
    }

    private static func captures(_ expression: NSRegularExpression?, in text: String) -> [[String]] {
        expression?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
        } ?? []
    }
}
