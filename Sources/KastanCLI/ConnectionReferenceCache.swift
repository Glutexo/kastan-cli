import Foundation
import Kastan

/// Keeps the IDOS permanent link needed to look up a result in a later CLI invocation.
struct ConnectionReferenceCache {
    struct Reference: Codable {
        let id: String
        let timetable: TransitTimetable
        let shareURL: String
        let serviceIDs: [String]

        var connection: TransitConnection {
            // IDOS's detail request uses the scoped identity and permanent link, independently of the result rows.
            TransitConnection(
                dataSourceID: timetable.dataSourceID, timetableIdentifier: timetable.identifier,
                id: id, departureTime: "", departureStation: "", arrivalTime: "", arrivalStation: "",
                duration: "", legs: [], shareURL: shareURL
            )
        }
    }

    private struct ItineraryKey: Hashable {
        let timetable: String
        let shareURL: String
    }

    private let directory: URL?

    init(environment: [String: String]) {
        let home = [environment["HOME"], environment["USERPROFILE"]].compactMap(\.self).first { !$0.isEmpty }
        let defaultRoot = home.map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent(".cache") }
        let cacheHome = environment["XDG_CACHE_HOME"].flatMap {
            $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true)
        }
        directory = (cacheHome ?? defaultRoot)?
            .appendingPathComponent("kastan", isDirectory: true)
            .appendingPathComponent("connection-references", isDirectory: true)
    }

    /// Each result gets an atomic file so simultaneous searches can save different IDs independently.
    func remember(_ connections: [TransitConnection], timetable: TransitTimetable) {
        guard let directory = sourceDirectory(timetable.dataSourceID) else { return }
        let references = connections.compactMap { connection -> Reference? in
            guard let url = connection.shareURL, !url.isEmpty else { return nil }
            return Reference(
                id: connection.id, timetable: timetable, shareURL: url, serviceIDs: connection.legs.compactMap(\.id)
            )
        }
        guard !references.isEmpty else { return }
        #if os(Windows)
        let attributes: [FileAttributeKey: Any]? = nil
        #else
        let attributes: [FileAttributeKey: Any]? = [.posixPermissions: 0o700]
        #endif
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: attributes)
        let encoder = JSONEncoder()
        for reference in references {
            let name = Self.fileKey(reference.id) + "-" + Self.fileKey(timetable.identifier) + ".json"
            let url = directory.appendingPathComponent(name)
            if let data = try? encoder.encode(reference) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func matches(id: String, source: TransitDataSourceID, timetable: TransitTimetable?) -> [Reference] {
        guard let directory = sourceDirectory(source),
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles
              )
        else { return [] }

        let decoder = JSONDecoder()
        func reference(from url: URL) -> Reference? {
            guard url.pathExtension == "json",
                  let data = try? Data(contentsOf: url),
                  let reference = try? decoder.decode(Reference.self, from: data),
                  reference.timetable.dataSourceID == source,
                  timetable == nil || reference.timetable.identifier == timetable?.identifier
            else { return nil }
            return reference
        }

        let prefix = Self.fileKey(id) + "-"
        let connections = files.filter { $0.lastPathComponent.hasPrefix(prefix) }
            .compactMap(reference).filter { $0.id == id }
        if !connections.isEmpty { return connections }

        // A fresh IDOS search can assign a new result ID to the same permanent itinerary.
        let services = files.compactMap { url -> (reference: Reference, modified: Date)? in
            guard let match = reference(from: url), match.serviceIDs.contains(id) else { return nil }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            return (match, values?.contentModificationDate ?? .distantPast)
        }.sorted { first, second in
            if first.modified != second.modified {
                return first.modified > second.modified
            }
            return first.reference.id < second.reference.id
        }

        var seen = Set<ItineraryKey>()
        return services.map(\.reference).filter { reference in
            seen.insert(ItineraryKey(timetable: reference.timetable.identifier, shareURL: reference.shareURL)).inserted
        }
    }

    private func sourceDirectory(_ source: TransitDataSourceID) -> URL? {
        directory?.appendingPathComponent(Self.fileKey(source.rawValue), isDirectory: true)
    }

    /// Uses lowercase path components that also distinguish case-sensitive IDs on macOS filesystems.
    private static func fileKey(_ value: String) -> String {
        value.utf8.map { String(format: "%02x", $0) }.joined()
    }
}
