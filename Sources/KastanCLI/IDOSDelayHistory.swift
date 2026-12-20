import Foundation
import Kastan
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

protocol IDOSDelayHistoryProviding {
    func delayHistory(for reference: IDOSConnectionReference, language: TransitLanguage) async throws -> [IDOSDelayHistoryLeg]
}

extension IDOSDataSource: IDOSDelayHistoryProviding {
    func delayHistory(for reference: IDOSConnectionReference, language: TransitLanguage) async throws -> [IDOSDelayHistoryLeg] {
        try await IDOSDelayHistoryRequest(reference: reference, baseURL: baseURL, language: language).load()
    }
}

struct IDOSDelayHistoryLeg: Encodable, Sendable {
    enum Status: String, Encodable, Sendable {
        case available, unavailable, failed
    }

    let number: Int
    let status: Status
    let history: IDOSDelayHistory?
}

/// Uses the connection's current IDOS search handle and endpoint keys to query the exact boarded segment.
struct IDOSDelayHistoryRequest {
    let permalink: URL
    private let endpoint: URL

    init(reference: IDOSConnectionReference, baseURL: URL, language: TransitLanguage) throws {
        guard let permalink = reference.permalink(baseURL: baseURL, language: language),
              var components = URLComponents(url: permalink, resolvingAgainstBaseURL: false)
        else { throw IDOSError.invalidURL }

        let prefix = language == .english ? "/en" : ""
        components.path = "\(prefix)/\(reference.timetable)/Ajax/TrainPosition"
        components.queryItems = [URLQueryItem(name: "callback", value: "idosCallback")]
        guard let endpoint = components.url else { throw IDOSError.invalidURL }
        self.permalink = permalink
        self.endpoint = endpoint
    }

    func load() async throws -> [IDOSDelayHistoryLeg] {
        let page = try await data(for: URLRequest(url: permalink, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
        let requests = try reportRequests(from: String(decoding: page, as: UTF8.self))
        var legs: [IDOSDelayHistoryLeg] = []
        var firstFailure: (any Error)?
        for (index, request) in requests.enumerated() {
            try Task.checkCancellation()
            let number = index + 1
            guard let request else {
                legs.append(.init(number: number, status: .unavailable, history: nil))
                continue
            }
            do {
                let report = try await data(for: request)
                let history = try IDOSDelayHistory.parse(report)
                legs.append(.init(number: number, status: history == nil ? .unavailable : .available, history: history))
            } catch {
                try Task.checkCancellation()
                firstFailure = firstFailure ?? error
                legs.append(.init(number: number, status: .failed, history: nil))
            }
        }
        if let firstFailure, legs.allSatisfy({ $0.status == .failed }) {
            throw firstFailure
        }
        return legs
    }

    func reportRequests(from html: String) throws -> [URLRequest?] {
        guard let payload = html.captures(#"new\s+Conn\.ConnResult\(\s*params,\s*null,\s*(\{[\s\S]+?\})\s*\)\s*;"#).first,
              let page = try? JSONDecoder().decode(ConnectionPage.self, from: Data(payload.utf8)),
              page.connData.count == 1, let connection = page.connData.first
        else { throw IDOSError.invalidResponse }

        return connection.trains.enumerated().map { index, run in
            guard let ttIndex = run.ttIndex, let train = run.train,
                  let dateFrom = run.dateFrom, let dateFromValue = run.dateFromValue,
                  let timeFrom = run.timeFrom, let timeTo = run.timeTo,
                  let fromKey = run.fromKey, let toKey = run.toKey
            else { return nil }
            let fields: [(String, String)] = [
                ("ttIndex", String(ttIndex)), ("train", String(train)),
                ("dateFrom", dateFrom), ("dateFromValue", dateFromValue),
                ("timeFrom", timeFrom), ("timeTo", timeTo),
                ("fromKey", String(fromKey)), ("toKey", String(toKey)),
                ("delayQuery", run.delayQuery ?? ""),
                ("connId", String(connection.connId)), ("trainIndex", String(index)),
                ("absCombId", page.absCombId ?? ""),
            ]
            var form = URLComponents()
            form.queryItems = fields.map { URLQueryItem(name: "trainDetail[\($0.0)]", value: $0.1) } + [
                URLQueryItem(name: "handle", value: String(page.handle)),
                URLQueryItem(name: "combID", value: page.searchItem.sCombId),
                URLQueryItem(name: "format", value: "json"),
            ]
            var request = URLRequest(url: endpoint, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            request.setValue(permalink.absoluteString, forHTTPHeaderField: "Referer")
            request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
            return request
        }
    }

    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
              response.url?.scheme == permalink.scheme, response.url?.host?.lowercased() == permalink.host?.lowercased(),
              response.url?.port == permalink.port
        else { throw IDOSError.invalidResponse }
        return data
    }

    private struct ConnectionPage: Decodable {
        struct Leg: Decodable {
            let ttIndex: Int?
            let train: Int?
            let dateFrom: String?
            let dateFromValue: String?
            let timeFrom: String?
            let timeTo: String?
            let fromKey: Int?
            let toKey: Int?
            let delayQuery: String?
        }

        struct Connection: Decodable {
            let connId: Int
            let trains: [Leg]
        }

        struct SearchItem: Decodable {
            let sCombId: String
        }

        let handle: Int
        let absCombId: String?
        let connData: [Connection]
        let searchItem: SearchItem
    }
}

struct IDOSDelayHistory: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable {
        let date: String
        let departureDelay: Int?
        let arrivalDelay: Int?
    }

    let departureStop: String
    let arrivalStop: String
    let days: [Day]

    static func parse(_ data: Data) throws -> Self? {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = text.captures(#"^idosCallback\(([\s\S]+)\)\s*;?$"#).first.map { Data($0.utf8) } ?? data
        guard let response = try? JSONDecoder().decode(Response.self, from: payload) else {
            throw IDOSError.invalidResponse
        }
        // IDOS sometimes reports missing vehicle data instead of returning a panel without a history table.
        if response.hasError == true, response.content == nil, let message = response.error,
           message.hasPrefix("Aktuální polohu vybraného spoje se nám nyní nepodařilo zjistit")
            || message.contains("information about the current location for the means of transport on the route") {
            return nil
        }
        guard response.hasError != true, let html = response.content else { throw IDOSError.invalidResponse }

        guard let table = html.captures(#"<table\b[^>]*\bclass="[^"]*\bhistory_position__table\b[^"]*"[^>]*>([\s\S]*?)</table>"#).first
        else { return nil }
        let rows = table.captures(#"<tr\b[^>]*>([\s\S]*?)</tr>"#).map { row in
            row.captures(#"<t[dh]\b[^>]*>([\s\S]*?)</t[dh]>"#).map(plainText)
        }
        guard let header = rows.first, header.count >= 3, !header[1].isEmpty, !header[2].isEmpty else {
            throw IDOSError.invalidResponse
        }
        let days = rows.dropFirst().compactMap { cells -> Day? in
            guard cells.count >= 3, !cells[0].isEmpty else { return nil }
            let departure = minutes(from: cells[1])
            let arrival = minutes(from: cells[2])
            guard departure != nil || arrival != nil else { return nil }
            return Day(date: cells[0], departureDelay: departure, arrivalDelay: arrival)
        }
        return days.isEmpty ? nil : Self(departureStop: header[1], arrivalStop: header[2], days: days)
    }

    private struct Response: Decodable {
        let content: String?
        let hasError: Bool?
        let error: String?
    }

    private static func minutes(from value: String) -> Int? {
        value.captures(#"^([−+-]?\d+)\s*(?:min\.?|minutes?)$"#).first.flatMap {
            Int($0.replacingOccurrences(of: "−", with: "-"))
        }
    }

    private static func plainText(_ html: String) -> String {
        let text = html.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        let entities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "minus": "−"]
        var decoded = ""
        var start = text.startIndex
        let pattern = #"&(#x[0-9A-Fa-f]+|#[0-9]+|[a-z]+);"#
        for match in text.regexMatches(pattern) {
            guard let matchRange = Range(match.range, in: text),
                  let nameRange = Range(match.range(at: 1), in: text)
            else { continue }
            decoded += text[start..<matchRange.lowerBound]
            let name = text[nameRange]
            let hexadecimal = name.hasPrefix("#x")
            if let value = entities[String(name)] {
                decoded += value
            } else if name.hasPrefix("#"),
                      let value = UInt32(name.dropFirst(hexadecimal ? 2 : 1), radix: hexadecimal ? 16 : 10),
                      let scalar = UnicodeScalar(value) {
                decoded.unicodeScalars.append(scalar)
            } else {
                decoded += text[matchRange]
            }
            start = matchRange.upperBound
        }
        decoded += text[start...]
        return decoded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private extension String {
    func regexMatches(_ pattern: String) -> [NSTextCheckingResult] {
        let expression = try? NSRegularExpression(pattern: pattern)
        return expression?.matches(in: self, range: NSRange(startIndex..., in: self)) ?? []
    }

    func captures(_ pattern: String) -> [String] {
        regexMatches(pattern).compactMap { match in
            Range(match.range(at: 1), in: self).map { String(self[$0]) }
        }
    }
}
