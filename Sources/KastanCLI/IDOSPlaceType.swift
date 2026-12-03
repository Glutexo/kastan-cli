import Foundation
import Kastan

/// Types used in IDOS suggestions and accepted as qualifiers on CLI place names.
enum IDOSPlaceType: String, CaseIterable {
    case station, stop, municipality, borough, address
    case accessibleEntrance = "accessible-entrance"

    var label: LocalizationKey {
        switch self {
        case .station: .placeDescriptionStation
        case .stop: .placeDescriptionStop
        case .municipality: .placeDescriptionMunicipality
        case .borough: .placeDescriptionBorough
        case .address: .placeDescriptionAddress
        case .accessibleEntrance: .placeDescriptionAccessibleEntrance
        }
    }

    var helpDescription: LocalizationKey {
        switch self {
        case .station: .helpPlaceTypeStation
        case .stop: .helpPlaceTypeStop
        case .municipality: .helpPlaceTypeMunicipality
        case .borough: .helpPlaceTypeBorough
        case .address: .helpPlaceTypeAddress
        case .accessibleEntrance: .helpPlaceTypeAccessibleEntrance
        }
    }

    private static let labels: [String: Self] = {
        var labels: [String: Self] = [:]
        for language in AppLanguage.allCases {
            let localization = Localization(language: language)
            for kind in allCases {
                labels[normalized(localization.text(kind.label))] = kind
            }
        }
        return labels
    }()

    fileprivate static let qualifiers = labels.merging(["s": .station]) { _, abbreviation in abbreviation }

    init?(label: String) {
        guard let kind = Self.labels[Self.normalized(label)] else { return nil }
        self = kind
    }

    init?(suggestion: TransitSuggestion) {
        guard suggestion.dataSourceID == .idos,
              let label = suggestion.description?.components(separatedBy: ", ").first else { return nil }
        let qualifier = label.range(of: " (")?.lowerBound ?? label.endIndex
        self.init(label: String(label[..<qualifier]))
    }

    fileprivate static func normalized(_ label: String) -> String {
        label.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs_CZ"))
    }
}

struct IDOSPlaceTypeFilter {
    let operation: TransitConnectionFilterOperation
    let types: Set<IDOSPlaceType>

    func apply(to suggestions: [TransitSuggestion], lineStops: Bool) -> [TransitSuggestion] {
        suggestions.filter { suggestion in
            let matches: Bool
            if lineStops {
                // IDOS supplies the same generic type for all stops in a station timetable.
                matches = types.contains(.station) || types.contains(.stop)
            } else {
                matches = IDOSPlaceType(suggestion: suggestion).map(types.contains) ?? false
            }
            return operation == .only ? matches : !matches
        }
    }
}

/// Parses a trailing Czech or English type label in parentheses, after a comma, or after a space.
struct IDOSQualifiedPlace {
    let name: String
    let kind: IDOSPlaceType

    init?(_ value: String) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix(")"), let opening = value.lastIndex(of: "(") {
            let label = value[value.index(after: opening)..<value.index(before: value.endIndex)]
            self.init(name: value[..<opening], qualifier: label)
            return
        }
        if let comma = value.lastIndex(of: ","),
           let parsed = Self(name: value[..<comma], qualifier: value[value.index(after: comma)...]) {
            self = parsed
            return
        }
        for label in IDOSPlaceType.qualifiers.keys {
            guard let suffix = value.range(of: label, options: [.anchored, .backwards, .caseInsensitive, .diacriticInsensitive]),
                  suffix.lowerBound > value.startIndex,
                  value[value.index(before: suffix.lowerBound)].isWhitespace else { continue }
            self.init(name: value[..<suffix.lowerBound], qualifier: value[suffix])
            return
        }
        return nil
    }

    private init?(name: Substring, qualifier: Substring) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let kind = IDOSPlaceType.qualifiers[IDOSPlaceType.normalized(String(qualifier))] else {
            return nil
        }
        self.name = name
        self.kind = kind
    }
}
