import Foundation
import Kastan

/// A published IDOS itinerary or a dated run from a station board.
struct IDOSConnectionReference {
    let timetable: String
    let token: String

    /// A board links to one service, whose share URL may lead to an empty itinerary search.
    /// The @ is shell-safe and never occurs in an IDOS itinerary token.
    let serviceID: String?

    /// The ID from JSON can also be supplied without its timetable via -T.
    static func isServiceID(_ input: String) -> Bool {
        serviceDate(from: input) != nil
    }

    /// The dated run can fall on a different day than the start of the published calendar.
    static func serviceDate(from input: String) -> TransitDate? {
        let pattern = #"^(?:[A-Za-z0-9-]+:)?[0-9]+-[0-9]+-[0-9]{2}\.[0-9]{2}\.[0-9]{4} (?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]\z"#
        guard input.range(of: pattern, options: .regularExpression) != nil,
              let date = input.split(separator: " ").first?.split(separator: "-").last else { return nil }
        return CLITransitRequestFormatting.serviceDate(from: String(date))
    }

    init?(serviceID: String) {
        let parts = serviceID.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[0].unicodeScalars.allSatisfy(Self.slugCharacters.contains),
              Self.isServiceID(serviceID) else { return nil }
        timetable = parts[0].lowercased()
        let run = parts[1]
        token = run.replacingOccurrences(of: " ", with: "@")
        self.serviceID = "\(timetable):\(run)"
    }

    var compact: String { "\(timetable):\(token)" }

    private init?(timetable: String, token: String) {
        guard !timetable.isEmpty, timetable.unicodeScalars.allSatisfy(Self.slugCharacters.contains),
              !token.isEmpty, token.unicodeScalars.allSatisfy(Self.tokenCharacters.contains)
        else { return nil }
        self.timetable = timetable.lowercased()
        self.token = token
        self.serviceID = nil
    }

    /// Only a compact reference can use a shortcut. Keep the timetable path of a published URL intact.
    init?(
        argument: String, baseURL: URL, expandTimetable: (String) throws -> String = { $0 }
    ) rethrows {
        if argument.contains("://") {
            self.init(permalink: argument, baseURL: baseURL)
        } else {
            let parts = argument.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let timetable = try expandTimetable(String(parts[0]))
            let token = String(parts[1])
            if token.contains("@") {
                self.init(serviceID: "\(timetable):" + token.replacingOccurrences(of: "@", with: " "))
            } else {
                self.init(timetable: timetable, token: token)
            }
        }
    }

    init?(permalink: String, baseURL: URL) {
        guard let url = URL(string: permalink, relativeTo: baseURL)?.absoluteURL,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == baseURL.scheme?.lowercased(),
              components.host?.lowercased() == baseURL.host?.lowercased(),
              components.port == baseURL.port, components.user == nil, components.password == nil
        else { return nil }

        var path = components.path.split(separator: "/")
        if path.first == "en" { path.removeFirst() }
        let tokens = components.queryItems?.filter { $0.name == "p" } ?? []
        guard path.count == 3, path[1] == "spojeni", path[2] == "prehled",
              tokens.count == 1, let token = tokens[0].value
        else { return nil }
        self.init(timetable: String(path[0]), token: token)
    }

    func permalink(baseURL: URL, language: TransitLanguage = .czech) -> URL? {
        guard serviceID == nil,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let encodedToken = token.addingPercentEncoding(withAllowedCharacters: Self.queryValueCharacters)
        else { return nil }
        let languagePrefix = language == .english ? "/en" : ""
        components.path = "\(languagePrefix)/\(timetable)/spojeni/prehled/"
        components.percentEncodedQuery = "p=\(encodedToken)"
        components.fragment = nil
        return components.url
    }

    private static let slugCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-"
    )
    private static let queryValueCharacters = slugCharacters.union(CharacterSet(charactersIn: "._~:"))
    // Include IDOS's separators and the characters used by URL-safe and standard base64.
    private static let tokenCharacters = queryValueCharacters.union(CharacterSet(charactersIn: "+/="))
}
