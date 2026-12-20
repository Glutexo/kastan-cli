import Foundation
import Kastan
import Testing
@testable import KastanCommandLine

@Test func delayHistoryRequestsUseTheBoardingAndAlightingKeysOfEachLeg() throws {
    let baseURL = try #require(URL(string: "https://idos.cz"))
    let reference = try #require(try IDOSConnectionReference(argument: "vlaky:abc.123", baseURL: baseURL))
    let lookup = try IDOSDelayHistoryRequest(reference: reference, baseURL: baseURL, language: .english)
    let html = """
    var connResult = new Conn.ConnResult(params, null, {"handle":987,"absCombId":"catalog","searchItem":{"sCombId":"Vlak"},
    "connData":[{"connId":123,"trains":[
    {"ttIndex":0,"train":42,"dateFrom":"2.12.","dateFromValue":"2026-12-02T00:00:00","timeFrom":"4:16",
    "timeTo":"5:00","fromKey":100,"toKey":101,"delayQuery":"X1+0#56:142"},
    {},
    {"ttIndex":0,"train":42,"dateFrom":"2.12.","dateFromValue":"2026-12-02T00:00:00","timeFrom":"5:16",
    "timeTo":"6:00","fromKey":200,"toKey":201,"delayQuery":"X1+0#56:142"}]}]});
    """
    let requests = try lookup.reportRequests(from: html)
    #expect(requests.count == 3)
    #expect(requests[1] == nil)
    #expect(lookup.permalink.absoluteString == "https://idos.cz/en/vlaky/spojeni/prehled/?p=abc.123")
    for (index, fromKey, toKey) in [(0, "100", "101"), (2, "200", "201")] {
        let request = try #require(requests[index])
        #expect(request.url?.absoluteString == "https://idos.cz/en/vlaky/Ajax/TrainPosition?callback=idosCallback")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Referer") == lookup.permalink.absoluteString)
        let body = try #require(request.httpBody)
        var form = URLComponents()
        form.percentEncodedQuery = String(decoding: body, as: UTF8.self)
        let items = try #require(form.queryItems)
        #expect(items.contains(URLQueryItem(name: "trainDetail[trainIndex]", value: String(index))))
        #expect(items.contains(URLQueryItem(name: "trainDetail[fromKey]", value: fromKey)))
        #expect(items.contains(URLQueryItem(name: "trainDetail[toKey]", value: toKey)))
        #expect(items.contains(URLQueryItem(name: "trainDetail[delayQuery]", value: "X1+0#56:142")))
        #expect(form.percentEncodedQuery?.contains("%2B") == true)
        #expect(items.contains(URLQueryItem(name: "handle", value: "987")))
        #expect(items.contains(URLQueryItem(name: "combID", value: "Vlak")))
    }
    #expect(throws: IDOSError.self) {
        try lookup.reportRequests(from: html.replacingOccurrences(of: "}]}]});", with: "}]},{\"connId\":9,\"trains\":[]}]});"))
    }
}

@Test func delayHistoryPreservesZeroEarlyAndMissingValues() throws {
    let html = """
    <table class="history_position__table">
    <tr><th>Date</th><th>Frýdek-Místek</th><th>Ve&#345;ovice &amp; okolí</th></tr>
    <tr><td></td><td>departure delay</td><td>arrival delay</td></tr>
    <tr><td>7.12. po</td><td><span>+5 min</span></td><td>0&nbsp;min</td></tr>
    <tr><td>6.12. ne</td><td></td><td>&minus;2 min</td></tr>
    <tr><td>5.12. so</td><td>—</td><td></td></tr>
    </table>
    """
    let json = try JSONSerialization.data(withJSONObject: ["content": html, "hasError": false])
    let jsonp = Data("idosCallback(\(String(decoding: json, as: UTF8.self)));".utf8)
    let history = try #require(try IDOSDelayHistory.parse(jsonp))
    #expect(history.departureStop == "Frýdek-Místek")
    #expect(history.arrivalStop == "Veřovice & okolí")
    #expect(history.days == [
        .init(date: "7.12. po", departureDelay: 5, arrivalDelay: 0),
        .init(date: "6.12. ne", departureDelay: nil, arrivalDelay: -2),
    ])
    #expect(try IDOSDelayHistory.parse(Data(#"{"hasError":false,"content":"<p>No history</p>"}"#.utf8)) == nil)
    for message in [
        "Aktuální polohu vybraného spoje se nám nyní nepodařilo zjistit. Zkuste to, prosím, později.",
        "We didn´t reached the information about the current location for the means of transport on the route",
    ] {
        let missing = #"idosCallback({"content":null,"error":"\#(message)","hasError":true});"#
        #expect(try IDOSDelayHistory.parse(Data(missing.utf8)) == nil)
    }
    #expect(throws: IDOSError.self) {
        try IDOSDelayHistory.parse(Data(#"{"hasError":true,"content":null,"error":"Unknown error"}"#.utf8))
    }
    #expect(throws: IDOSError.self) {
        try IDOSDelayHistory.parse(Data(#"{"hasError":true,"content":""}"#.utf8))
    }
}
