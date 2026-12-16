import Foundation
import Kastan

/// The two variable parts of an IDOS itinerary link. The locale is chosen when the link is opened.
struct IDOSConnectionReference {
    let timetable: String
    let token: String

    var compact: String { "\(timetable):\(token)" }

    private init?(timetable: String, token: String) {
        guard !timetable.isEmpty, timetable.unicodeScalars.allSatisfy(Self.slugCharacters.contains),
              !token.isEmpty, token.unicodeScalars.allSatisfy(Self.tokenCharacters.contains)
        else { return nil }
        self.timetable = timetable.lowercased()
        self.token = token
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
            self.init(timetable: try expandTimetable(String(parts[0])), token: String(parts[1]))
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
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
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
