import Foundation
import Kastan
import Testing
@testable import KastanCommandLine

/// Proves that the CLI consumes a provider-owned timetable catalog and suggestions through the neutral contract.
@Test func commandRunnerUsesACustomTransitDataSourceCatalogAndSuggestions() async throws {
    let source = MunicipalTransitDataSource()
    let runner = CommandRunner(
        dataSource: source,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let timetablesOutput = await runner.output(for: ["timetables", "--format", "json"])
    let timetables = try JSONDecoder().decode(
        TimetablesEnvelope.self,
        from: Data(timetablesOutput.utf8)
    )

    #expect(timetables.timetables == source.timetables)

    let suggestionsOutput = await runner.output(
        for: [
            "suggest", "River", "--timetable", "metro", "--limit", "1", "--format", "json",
        ]
    )
    let suggestions = try JSONDecoder().decode(
        SuggestionsEnvelope.self,
        from: Data(suggestionsOutput.utf8)
    )

    #expect(suggestions.query == "River")
    #expect(suggestions.timetable == MunicipalTransitDataSource.metro)
    #expect(suggestions.suggestions == [MunicipalTransitDataSource.riverMarket])
}

/// Resolves persisted alias identity through the active catalog after a provider renames its display label.
@Test func commandRunnerRefreshesAnAliasTimetableFromTheActiveProviderCatalog() async throws {
    let aliasFile = transitAliasFile()
    var database = StopAliasDatabase()
    let persistedMetro = TransitTimetable(
        dataSourceID: MunicipalTransitDataSource.sourceID,
        identifier: MunicipalTransitDataSource.metro.identifier,
        displayName: "Old Metro Name"
    )
    try database.upsert(StopAlias(name: "home", station: "River Market", timetable: persistedMetro))
    try database.upsert(StopAlias(name: "work", station: "Museum", timetable: persistedMetro))
    try aliasFile.save(database)
    let runner = CommandRunner(
        dataSource: MunicipalTransitDataSource(),
        aliasFile: aliasFile,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let output = await runner.output(
        for: ["connections", "--from", "home", "--to", "work", "--limit", "1", "--format", "json"]
    )

    #expect(!output.contains("❌"))
    #expect(output.contains("Metro Network"))
}

/// Refuses to route a persisted alias from another provider through a colliding local identifier.
@Test func commandRunnerRejectsAnAliasOwnedByAnotherProvider() async throws {
    let aliasFile = transitAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(
        name: "home",
        station: "River Market",
        timetable: TransitTimetable(slug: "metro", displayName: "Foreign Metro")
    ))
    try aliasFile.save(database)
    let runner = CommandRunner(
        dataSource: MunicipalTransitDataSource(),
        aliasFile: aliasFile,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let output = await runner.output(
        for: ["connections", "--from", "home", "--to", "Museum", "--limit", "1"]
    )

    #expect(output.contains("The transit value belongs to idos. The selected data source is municipal."))
}

/// Prevents an opaque identifier reused by another provider from receiving an unrelated IDOS catalog name.
@Test func cliLocalizesKnownTimetableIdentifiersOnlyForIDOS() {
    let providerTimetable = TransitTimetable(
        dataSourceID: "municipal",
        identifier: "vlaky",
        displayName: "Municipal Rail"
    )
    let idosTimetable = TransitTimetable(slug: "vlaky", displayName: "Trains")

    #expect(Localization(language: .english).timetableName(providerTimetable) == "Municipal Rail")
    #expect(Localization(language: .czech).timetableName(providerTimetable) == "Municipal Rail")
    #expect(Localization(language: .czech).timetableName(idosTimetable) == "Vlaky")
}

/// Converts documented CLI values semantically while leaving unrecognized legacy strings to the selected source.
@Test func cliAddsSemanticDateAndTimeWithoutRejectingLegacyProviderInput() {
    #expect(
        CLITransitRequestFormatting.serviceDate(from: "7.9.2026") ==
            TransitDate(year: 2026, month: 9, day: 7)
    )
    #expect(
        CLITransitRequestFormatting.serviceDate(from: "2026-09-07") ==
            TransitDate(year: 2026, month: 9, day: 7)
    )
    #expect(CLITransitRequestFormatting.serviceDate(from: "31.2.2026") == nil)
    #expect(CLITransitRequestFormatting.serviceDate(from: "tomorrow") == nil)
    #expect(CLITransitRequestFormatting.serviceTime(from: "5:04") == TransitTime(hour: 5, minute: 4))
    #expect(CLITransitRequestFormatting.serviceTime(from: "24:00") == nil)
}

/// A custom provider used to exercise CLI routing through the public library API.
private struct MunicipalTransitDataSource: TransitDataSource {
    static let sourceID: TransitDataSourceID = "municipal"
    static let metro = TransitTimetable(
        dataSourceID: sourceID,
        identifier: "metro",
        displayName: "Metro Network"
    )
    static let ferry = TransitTimetable(
        dataSourceID: sourceID,
        identifier: "ferry",
        displayName: "River Ferry"
    )
    static let riverMarket = TransitSuggestion(
        dataSourceID: sourceID,
        timetableIdentifier: metro.identifier,
        identifier: "place:river-market",
        selectedText: "River Market",
        text: "River Market",
        description: "metro station"
    )

    let descriptor = TransitDataSourceDescriptor(
        id: sourceID,
        displayName: "Municipal Transit",
        capabilities: [.timetables, .placeSuggestions, .connections]
    )

    var timetables: [TransitTimetable] {
        [Self.metro, Self.ferry]
    }

    var defaultTimetable: TransitTimetable {
        Self.metro
    }

    func suggest(
        prefix: String,
        limit: Int,
        timetable: TransitTimetable
    ) async throws -> [TransitSuggestion] {
        guard prefix == "River", timetable == Self.metro else {
            throw MunicipalFixtureError.unexpectedSuggestionRequest
        }
        return Array([Self.riverMarket].prefix(limit))
    }

    func findConnections(request: TransitConnectionRequest) async throws -> [TransitConnection] {
        guard request.timetable == Self.metro,
              request.from == Self.riverMarket.text,
              request.to == "Museum",
              request.fromSelection == nil || (
                  request.fromSelection?.dataSourceID == Self.sourceID &&
                      request.fromSelection?.identifier == Self.riverMarket.identifier
              )
        else {
            throw MunicipalFixtureError.unexpectedConnectionRequest
        }
        return [TransitConnection(
            dataSourceID: Self.sourceID,
            timetableIdentifier: request.timetable.identifier,
            id: "connection:1",
            departureTime: "08:00",
            departureStation: request.from,
            arrivalTime: "08:10",
            arrivalStation: request.to,
            duration: "10 min",
            legs: []
        )]
    }
}

/// Detects accidental CLI routing to the wrong catalog or query in the provider fixture.
private enum MunicipalFixtureError: Error {
    case unexpectedSuggestionRequest
    case unexpectedConnectionRequest
}

/// Decodes the public timetable result shape emitted by the command runner.
private struct TimetablesEnvelope: Decodable {
    let timetables: [TransitTimetable]
}

/// Decodes the public suggestion result shape emitted by the command runner.
private struct SuggestionsEnvelope: Decodable {
    let query: String
    let timetable: TransitTimetable
    let suggestions: [TransitSuggestion]
}

private func transitAliasFile() -> StopAliasFile {
    StopAliasFile(fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent("kastan-transit-source-tests-\(UUID().uuidString)")
        .appendingPathComponent("aliases.json"))
}
