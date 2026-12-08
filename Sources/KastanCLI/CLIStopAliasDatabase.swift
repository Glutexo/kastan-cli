import Foundation
import Kastan

/// Keeps exact selections alongside legacy alias fields in the same file.
struct CLIStopAliasDatabase: Codable {
    private struct Record: Codable {
        var name: String
        var station: String
        var timetable: TransitTimetable
        var stationSelection: TransitPlaceSelection?

        var alias: StopAlias { StopAlias(name: name, station: station, timetable: timetable) }
    }

    private enum CodingKeys: String, CodingKey {
        case aliases
    }

    private var database: StopAliasDatabase
    private var selections: [String: TransitPlaceSelection] = [:]

    init() {
        database = StopAliasDatabase()
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let records = try container.decode([Record].self, forKey: .aliases)
        database = StopAliasDatabase(aliases: records.map(\.alias))
        for record in records {
            selections[record.name] = record.stationSelection
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let records = aliases.map {
            Record(name: $0.name, station: $0.station, timetable: $0.timetable, stationSelection: selections[$0.name])
        }
        try container.encode(records, forKey: .aliases)
    }

    var aliases: [StopAlias] { database.aliases }

    func alias(named name: String) -> StopAlias? {
        database.alias(named: name)
    }

    func stationSelection(for alias: StopAlias) -> TransitPlaceSelection? {
        selections[alias.name]
    }

    mutating func upsert(_ alias: StopAlias, stationSelection: TransitPlaceSelection?) throws {
        let previousName = database.alias(named: alias.name)?.name
        try database.upsert(alias)
        if let previousName {
            selections.removeValue(forKey: previousName)
        }
        if let savedName = database.alias(named: alias.name)?.name {
            selections[savedName] = stationSelection
        }
    }

    mutating func remove(name: String) throws -> StopAlias {
        let alias = try database.remove(name: name)
        selections.removeValue(forKey: alias.name)
        return alias
    }
}

enum CLIStopAliasFileError: Error {
    case invalidData(URL)
}

extension StopAliasFile {
    func loadWithSelections() throws -> CLIStopAliasDatabase {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return CLIStopAliasDatabase() }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { return CLIStopAliasDatabase() }
        do {
            return try JSONDecoder().decode(CLIStopAliasDatabase.self, from: data)
        } catch is DecodingError {
            throw CLIStopAliasFileError.invalidData(fileURL)
        }
    }

    func saveWithSelections(_ database: CLIStopAliasDatabase) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(database)
        try data.write(to: fileURL, options: [.atomic])
    }
}
