import Foundation
import Kastan

/// A language supported by Kaštan's human-readable command-line output.
enum AppLanguage: String, CaseIterable {
    case english = "en"
    case czech = "cs"

    /// Selects the matching IDOS language for platform-supplied detail text.
    var idosLanguage: TransitLanguage {
        switch self {
        case .english:
            return .english
        case .czech:
            return .czech
        }
    }

    /// Resolves a command-line or locale identifier, including regional variants such as `cs-CZ`.
    init?(identifier: String) {
        let normalized = identifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        let languageCode = normalized
            .split(separator: ".", maxSplits: 1)
            .first?
            .split(separator: "-", maxSplits: 1)
            .first

        switch languageCode {
        case "en":
            self = .english
        case "cs", "cz":
            self = .czech
        default:
            return nil
        }
    }

    /// Selects the first supported system language and falls back to English.
    static func preferred(
        languageIdentifiers: [String],
        environment: [String: String]
    ) -> AppLanguage {
        let environmentIdentifiers = ["LC_ALL", "LC_MESSAGES", "LANGUAGE", "LANG"]
            .compactMap { environment[$0] }
            .flatMap { $0.split(separator: ":").map(String.init) }

        return (languageIdentifiers + environmentIdentifiers)
            .lazy
            .compactMap(AppLanguage.init(identifier:))
            .first ?? .english
    }
}

/// Typed keys keep product copy centralized in the localized resource files.
enum LocalizationKey: String, CaseIterable {
    case appDescription = "app.description"
    case appHelpHint = "app.helpHint"
    case helpUsageHeading = "help.usageHeading"
    case helpRootSynopsis = "help.rootSynopsis"
    case helpCommandsHeading = "help.commandsHeading"
    case helpOverview = "help.overview"
    case helpCommandHint = "help.commandHint"
    case helpShorthandHint = "help.shorthandHint"
    case helpSuggestSummary = "help.suggestSummary"
    case helpConnectionsSummary = "help.connectionsSummary"
    case helpCalendarSummary = "help.calendarSummary"
    case usageCalendar = "usage.calendar"
    case helpCalendarLookup = "help.calendarLookup"
    case helpCalendarExample = "help.calendarExample"
    case helpSelectedMonth = "help.selectedMonth"
    case helpCalendarVerbose = "help.calendarVerbose"
    case calendarMonthUnavailable = "output.calendarMonthUnavailable"
    case operatingCalendar = "output.operatingCalendar"
    case calendarWeekdays = "output.calendarWeekdays"
    case calendarBracketLegend = "output.calendarBracketLegend"
    case calendarToday = "output.calendarToday"
    case calendarSelectedDay = "output.calendarSelectedDay"
    case serviceRuns = "output.serviceRuns"
    case serviceDoesNotRun = "output.serviceDoesNotRun"
    case serviceDayUnknown = "output.serviceDayUnknown"
    case serviceReferenceRequired = "error.serviceReferenceRequired"
    case invalidCalendarDate = "error.invalidCalendarDate"
    case helpDelayHistorySummary = "help.delayHistorySummary"
    case helpDetailSummary = "help.detailSummary"
    case helpDeparturesSummary = "help.departuresSummary"
    case helpArrivalsSummary = "help.arrivalsSummary"
    case helpStationTimetablesSummary = "help.stationTimetablesSummary"
    case helpAliasesSummary = "help.aliasesSummary"
    case helpTimetablesSummary = "help.timetablesSummary"
    case unknownCommand = "command.unknown"
    case fallbackError = "error.fallback"
    case errorLabel = "error.label"
    case invalidLanguage = "error.invalidLanguage"
    case missingLanguage = "error.missingLanguage"
    case unknownSource = "error.unknownSource"
    case missingSource = "error.missingSource"
    case sourceRequired = "error.sourceRequired"
    case unsupportedConnectionOption = "error.unsupportedConnectionOption"
    case unsupportedConnectionOptionForTimetable = "error.unsupportedConnectionOptionForTimetable"
    case unsupportedTransportModeForTimetable = "error.unsupportedTransportModeForTimetable"
    case invalidOutputFormat = "error.invalidOutputFormat"
    case invalidNonNegativeInteger = "error.invalidNonNegativeInteger"
    case invalidIntegerMinimum = "error.invalidIntegerMinimum"
    case invalidOptionValue = "error.invalidOptionValue"
    case conflictingOptions = "error.conflictingOptions"
    case ambiguousTimetable = "error.ambiguousTimetable"
    case aliasTimetableMismatch = "error.aliasTimetableMismatch"
    case conflictingAliasTimetables = "error.conflictingAliasTimetables"
    case calendarImportUnavailable = "error.calendarImportUnavailable"
    case delayHistoryUnavailable = "error.delayHistoryUnavailable"
    case connectionDetailsUnavailable = "error.connectionDetailsUnavailable"
    case invalidConnectionReference = "error.invalidConnectionReference"
    case invalidDetailReference = "error.invalidDetailReference"
    case timetableInReference = "error.timetableInReference"
    case unresolvedConnectionReference = "error.unresolvedConnectionReference"
    case unknownOption = "error.unknownOption"
    case missingOptionValue = "error.missingOptionValue"
    case unsupportedOutputFormat = "error.unsupportedOutputFormat"
    case usageLine = "usage.line"
    case usageSuggest = "usage.suggest"
    case usageConnections = "usage.connections"
    case usageDelayHistory = "usage.delayHistory"
    case usageDetail = "usage.detail"
    case usageDepartures = "usage.departures"
    case usageArrivals = "usage.arrivals"
    case usageStationTimetables = "usage.stationTimetables"
    case usageServiceDetail = "usage.serviceDetail"
    case usageAliasesPath = "usage.aliasesPath"
    case usageAliases = "usage.aliases"
    case usageAliasesAdd = "usage.aliasesAdd"
    case usageAliasesRemove = "usage.aliasesRemove"
    case usageTimetables = "usage.timetables"
    case idosNoConnections = "error.idosNoConnections"
    case idosInvalidResponse = "error.idosInvalidResponse"
    case idosInvalidURL = "error.idosInvalidURL"
    case idosInvalidJSONP = "error.idosInvalidJSONP"
    case idosInvalidTimetable = "error.idosInvalidTimetable"
    case invalidStationTimetableMunicipality = "error.invalidStationTimetableMunicipality"
    case timetableWithoutMunicipality = "error.timetableWithoutMunicipality"
    case networkTimeout = "error.networkTimeout"
    case unsupportedSourceOperation = "error.unsupportedSourceOperation"
    case invalidSourceTimetable = "error.invalidSourceTimetable"
    case invalidSourceMunicipality = "error.invalidSourceMunicipality"
    case invalidSourceValue = "error.invalidSourceValue"
    case differentValueSource = "error.differentValueSource"
    case differentValueTimetable = "error.differentValueTimetable"
    case differentPageSource = "error.differentPageSource"
    case networkOffline = "error.networkOffline"
    case networkHostNotFound = "error.networkHostNotFound"
    case networkServerUnreachable = "error.networkServerUnreachable"
    case networkConnectionLost = "error.networkConnectionLost"
    case networkSecureConnectionFailed = "error.networkSecureConnectionFailed"
    case networkInvalidResponse = "error.networkInvalidResponse"
    case operationCancelled = "error.operationCancelled"
    case fileNotFound = "error.fileNotFound"
    case fileReadDenied = "error.fileReadDenied"
    case fileWriteDenied = "error.fileWriteDenied"
    case fileNoSpace = "error.fileNoSpace"
    case fileCorrupt = "error.fileCorrupt"
    case invalidAliasFile = "error.invalidAliasFile"
    case networkUnavailable = "error.networkUnavailable"
    case emailUnavailable = "error.emailUnavailable"
    case emailSendingFailed = "error.emailSendingFailed"
    case calendarUnavailable = "error.calendarUnavailable"
    case dateLimitsUnavailable = "error.dateLimitsUnavailable"
    case pdfUnavailable = "error.pdfUnavailable"
    case invalidServiceIdentifier = "error.invalidServiceIdentifier"
    case serviceDetailUnavailable = "error.serviceDetailUnavailable"
    case stationTimetableUnavailable = "error.stationTimetableUnavailable"
    case aliasNotFound = "error.aliasNotFound"
    case invalidAliasName = "error.invalidAliasName"
    case invalidAliasStation = "error.invalidAliasStation"
    case noSuggestedPlaces = "output.noSuggestedPlaces"
    case suggestedPlaces = "output.suggestedPlaces"
    case noStations = "output.noStations"
    case stations = "output.stations"
    case connections = "output.connections"
    case delayHistory = "output.delayHistory"
    case delayHistoryLeg = "output.delayHistoryLeg"
    case noDelayHistory = "output.noDelayHistory"
    case delayHistoryFailed = "output.delayHistoryFailed"
    case connectionDetail = "output.connectionDetail"
    case serviceDetailReference = "output.serviceDetailReference"
    case noConnections = "output.noConnections"
    case noConnectionFares = "output.noConnectionFares"
    case noConnectionRestrictions = "output.noConnectionRestrictions"
    case noConnectionFaresOrRestrictions = "output.noConnectionFaresOrRestrictions"
    case connectionRouteUnavailable = "output.connectionRouteUnavailable"
    case connectionRouteUnmatched = "output.connectionRouteUnmatched"
    case boarding = "output.boarding"
    case alighting = "output.alighting"
    case basicFares = "output.basicFares"
    case trafficRestrictions = "output.trafficRestrictions"
    case arrivals = "output.arrivals"
    case departures = "output.departures"
    case stationTimetable = "output.stationTimetable"
    case lockoutTimetable = "output.lockoutTimetable"
    case service = "output.service"
    case route = "output.route"
    case information = "output.information"
    case noArrivals = "output.noArrivals"
    case noDepartures = "output.noDepartures"
    case idosNoArrivals = "output.idosNoArrivals"
    case idosNoDepartures = "output.idosNoDepartures"
    case timetables = "output.timetables"
    case customTimetableHint = "output.customTimetableHint"
    case noStopAliases = "output.noStopAliases"
    case stopAliases = "output.stopAliases"
    case aliasDatabase = "output.aliasDatabase"
    case aliasDatabaseText = "output.aliasDatabaseText"
    case aliasMutation = "output.aliasMutation"
    case stopAliasMutation = "output.stopAliasMutation"
    case calendarOpened = "output.calendarOpened"
    case calendarImport = "output.calendarImport"
    case direct = "output.direct"
    case shortest = "output.shortest"
    case added = "output.added"
    case updated = "output.updated"
    case removed = "output.removed"
    case yes = "output.yes"
    case no = "output.no"
    case ambiguousStation = "error.ambiguousStation"
    case ambiguousPlace = "error.ambiguousPlace"
    case chooseOne = "error.chooseOne"
    case placeMatches = "error.placeMatches"
    case placeChoiceUnavailable = "error.placeChoiceUnavailable"
    case placeTypeNotFound = "error.placeTypeNotFound"
    case placeTypeFilterNoMatches = "error.placeTypeFilterNoMatches"
    case unsupportedPlaceTypeFilter = "error.unsupportedPlaceTypeFilter"
    case invalidPlaceSelection = "error.invalidPlaceSelection"
    case placeSelectionContext = "error.placeSelectionContext"
    case timetable = "label.timetable"
    case municipality = "label.municipality"
    case place = "label.place"
    case details = "label.details"
    case serviceIdentifier = "label.serviceIdentifier"
    case from = "label.from"
    case to = "label.to"
    case via = "label.via"
    case line = "label.line"
    case hour = "label.hour"
    case minutes = "label.minutes"
    case selected = "label.selected"
    case fromTariffZone = "label.fromTariffZone"
    case fromPlatform = "label.fromPlatform"
    case departure = "label.departure"
    case toTariffZone = "label.toTariffZone"
    case toPlatform = "label.toPlatform"
    case arrival = "label.arrival"
    case carrier = "label.carrier"
    case delay = "label.delay"
    case currentlyNoDelay = "delay.currentlyNoDelay"
    case currentDelay = "delay.currentDelay"
    case departureTendsToBeOnTime = "delay.departureTendsToBeOnTime"
    case arrivalTendsToBeOnTime = "delay.arrivalTendsToBeOnTime"
    case departureTendsToBeDelayed = "delay.departureTendsToBeDelayed"
    case arrivalTendsToBeDelayed = "delay.arrivalTendsToBeDelayed"
    case station = "label.station"
    case time = "label.time"
    case destination = "label.destination"
    case tariffZone = "label.tariffZone"
    case platform = "label.platform"
    case stationTimetablePlatform = "label.stationTimetablePlatform"
    case track = "label.track"
    case platformTrack = "label.platformTrack"
    case distance = "label.distance"
    case explanations = "label.explanations"
    case notes = "label.notes"
    case date = "label.date"
    case slug = "label.slug"
    case timetableSpellings = "label.timetableSpellings"
    case name = "label.name"
    case alias = "label.alias"
    case database = "label.database"
    case connection = "label.connection"
    case file = "label.file"
    case viaInline = "inline.via"
    case tariffZoneInline = "inline.tariffZone"
    case platformInline = "inline.platform"
    case stationTimetablePlatformInline = "inline.stationTimetablePlatform"
    case trackInline = "inline.track"
    case platformTrackInline = "inline.platformTrack"
    case minutesInline = "inline.minutes"
    case timetableAll = "timetable.all"
    case timetableTrainsBusesMHD = "timetable.trainsBusesMHD"
    case timetableTrains = "timetable.trains"
    case timetableBuses = "timetable.buses"
    case timetableTrainsBuses = "timetable.trainsBuses"
    case timetablePraguePID = "timetable.praguePID"
    case timetableMHD = "timetable.mhd"
    case placeDescriptionStation = "placeDescription.station"
    case placeDescriptionStop = "placeDescription.stop"
    case placeDescriptionMunicipality = "placeDescription.municipality"
    case placeDescriptionBorough = "placeDescription.borough"
    case placeDescriptionAddress = "placeDescription.address"
    case placeDescriptionAccessibleEntrance = "placeDescription.accessibleEntrance"
    case placeDescriptionDistrict = "placeDescription.district"
    case placeDescriptionTrains = "placeDescription.trains"
    case placeDescriptionBuses = "placeDescription.buses"
    case placeDescriptionUrbanTransit = "placeDescription.urbanTransit"
    case helpSourceOptional = "help.sourceOptional"
    case helpSourceRequired = "help.sourceRequired"
    case helpDefaultValue = "help.defaultValue"
    case helpDefaultToday = "help.defaultToday"
    case helpDefaultNow = "help.defaultNow"
    case helpDefaultSelectedDay = "help.defaultSelectedDay"
    case helpGeneralOptions = "help.generalOptions"
    case helpSearchOptions = "help.searchOptions"
    case helpPlaceTypeExample = "help.placeTypeExample"
    case helpPlaceTypes = "help.placeTypes"
    case helpPlaceTypeStation = "help.placeType.station"
    case helpPlaceTypeStop = "help.placeType.stop"
    case helpPlaceTypeMunicipality = "help.placeType.municipality"
    case helpPlaceTypeBorough = "help.placeType.borough"
    case helpPlaceTypeAddress = "help.placeType.address"
    case helpPlaceTypeAccessibleEntrance = "help.placeType.accessibleEntrance"
    case helpConnectionOptions = "help.connectionOptions"
    case helpTransferOptions = "help.transferOptions"
    case helpAccessibilityOptions = "help.accessibilityOptions"
    case helpTravelOptions = "help.travelOptions"
    case helpStationTimetableOptions = "help.stationTimetableOptions"
    case helpOutputOptions = "help.outputOptions"
    case helpSuggestVerbose = "help.suggestVerbose"
    case helpTimetablesVerbose = "help.timetablesVerbose"
    case helpStationTimetableVerbose = "help.stationTimetableVerbose"
    case helpHistoryVerbose = "help.historyVerbose"
    case helpAliasesVerbose = "help.aliasesVerbose"
    case helpStationCommands = "help.stationCommands"
    case helpAliasCommands = "help.aliasCommands"
    case helpHistoryCommands = "help.historyCommands"
    case helpTimetableCommands = "help.timetableCommands"
    case coordinates = "label.coordinates"
    case municipalities = "label.municipalities"
    case delayMaximum = "label.delayMaximum"
    case stopCount = "label.stopCount"
    case departureCount = "label.departureCount"
    case helpVerbose = "help.verbose"
    case helpConnectionDetailVerbose = "help.connectionDetailVerbose"
    case helpConnectionVerboseLabels = "help.connectionVerboseLabels"
    case helpBoardDetail = "help.boardDetail"
    case helpServiceLinks = "help.serviceLinks"
    case helpConnectionDetailHint = "help.connectionDetailHint"
    case helpConnectionDetailWorkflow = "help.connectionDetailWorkflow"
    case helpConnectionDetailSearchCommand = "help.connectionDetailSearchCommand"
    case helpConnectionDetailExampleOutput = "help.connectionDetailExampleOutput"
    case helpConnectionDetailExampleCommand = "help.connectionDetailExampleCommand"
    case helpConnectionDetailShorthand = "help.connectionDetailShorthand"
    case helpConnectionCalendarExportExample = "help.connectionCalendarExportExample"
    case helpConnectionCalendarImportExample = "help.connectionCalendarImportExample"
    case helpDelayHistoryLookup = "help.delayHistoryLookup"
    case helpConnectionDetailLookup = "help.connectionDetailLookup"
    case helpAliasLocation = "help.aliasLocation"
    case helpTimetableFiltersHint = "help.timetableFiltersHint"
    case helpTimetableFiltersReference = "help.timetableFiltersReference"
    case helpTimetableShortcutExample = "help.timetableShortcutExample"
    case helpTimetableShortcuts = "help.timetableShortcuts"
    case helpTimetableValues = "help.timetableValues"
    case helpTimetableSelectSource = "help.timetableSelectSource"
    case helpTimetableFilters = "help.timetableFilters"
    case helpNoTimetableFilters = "help.noTimetableFilters"
    case helpTimetableTransportModes = "help.timetableTransportModes"
    case helpFilterOperationValues = "help.filterOperationValues"
    case helpAccommodationValues = "help.accommodationValues"
    case helpLanguageValues = "help.languageValues"
    case helpOutputFormatValues = "help.outputFormatValues"
    case helpCalendarFormatValue = "help.calendarFormatValue"
    case helpAllConnectionOptions = "help.allConnectionOptions"
}

/// Provides localized product text without changing command names, option names, or JSON keys.
struct Localization {
    let language: AppLanguage
    let isPlain: Bool
    var usesColor: Bool { !isPlain }
    var usesEmoji: Bool { !isPlain }

    private var dateLocale: Locale { Locale(identifier: language == .czech ? "cs_CZ" : "en_US") }

    func date(_ date: TransitDate) -> String? {
        AppDatePresentation.date(date, locale: dateLocale)
    }

    func calendarSummaryDate(_ date: TransitDate) -> String? {
        AppDatePresentation.date(date, locale: dateLocale, style: .long)
    }

    func providerDateLabel(_ value: String) -> String {
        AppDatePresentation.providerLabel(value, locale: dateLocale)
    }

    func providerNote(_ value: String) -> String {
        AppDatePresentation.providerLabel(value, locale: dateLocale, inProse: true)
    }

    func historyDate(_ value: String) -> String {
        AppDatePresentation.historyLabel(value, locale: dateLocale)
    }

    private static let idosTransportDescriptionLabels: [String: LocalizationKey] = [
        "trains": .placeDescriptionTrains,
        "buses": .placeDescriptionBuses,
        "PT": .placeDescriptionUrbanTransit,
        "urban public transport": .placeDescriptionUrbanTransit,
    ]

    private let bundle: Bundle

    let executableName: String

    init(language: AppLanguage, executableName: String = "kastan", isPlain: Bool = false) {
        self.language = language
        self.isPlain = isPlain
        self.executableName = executableName

        if let path = Bundle.module.path(forResource: language.rawValue, ofType: "lproj"),
           let localizedBundle = Bundle(path: path)
        {
            bundle = localizedBundle
        } else {
            bundle = Bundle.module
        }
    }

    func selectingLanguage(_ language: AppLanguage) -> Self {
        Self(language: language, executableName: executableName, isPlain: isPlain)
    }

    func connectionModeDescription(_ mode: TransitConnectionTransportMode) -> String {
        let key = "help.transportMode.\(mode.connectionCommandValue)"
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    /// Looks up a localized template and replaces the command name and ordered arguments.
    func text(_ key: LocalizationKey, _ arguments: String...) -> String {
        let template = bundle.localizedString(forKey: key.rawValue, value: key.rawValue, table: nil)
        var result = ""
        var cursor = template.startIndex

        while let openingBrace = template[cursor...].firstIndex(of: "{") {
            result += template[cursor..<openingBrace]
            guard let closingBrace = template[openingBrace...].firstIndex(of: "}") else {
                result += template[openingBrace...]
                return result
            }

            let numberStart = template.index(after: openingBrace)
            let placeholder = template[numberStart..<closingBrace]
            if placeholder == "command" {
                result += executableName
            } else if let index = Int(placeholder), arguments.indices.contains(index) {
                result += arguments[index]
            } else {
                result += template[openingBrace...closingBrace]
            }
            cursor = template.index(after: closingBrace)
        }

        result += template[cursor...]
        return result
    }

    /// Localizes stable IDOS catalog names without interpreting another provider's opaque identifier.
    func timetableName(_ timetable: TransitTimetable) -> String {
        guard timetable.dataSourceID == .idos else {
            return timetable.displayName
        }

        switch timetable.slug {
        case "vlakyautobusymhdvse":
            return text(.timetableAll)
        case "vlakyautobusymhd":
            return text(.timetableTrainsBusesMHD)
        case "vlaky":
            return text(.timetableTrains)
        case "autobusy":
            return text(.timetableBuses)
        case "vlakyautobusy":
            return text(.timetableTrainsBuses)
        case "pid":
            return text(.timetablePraguePID)
        default:
            let prefix = "Urban Public Transport "
            if timetable.displayName.hasPrefix(prefix) {
                return text(.timetableMHD, String(timetable.displayName.dropFirst(prefix.count)))
            }
            return timetable.displayName
        }
    }

    /// Localizes IDOS autocomplete labels while keeping place names and free-form descriptions intact.
    func placeDescription(_ value: String, dataSourceID: TransitDataSourceID) -> String {
        guard language == .czech, dataSourceID == .idos else { return value }
        let districtPrefix = "district "
        return value.components(separatedBy: ", ").map { part in
            if part.hasPrefix(districtPrefix) {
                return text(.placeDescriptionDistrict, String(part.dropFirst(districtPrefix.count)))
            }
            let qualifier = part.range(of: " (")?.lowerBound ?? part.endIndex
            let name = String(part[..<qualifier])
            guard let label = IDOSPlaceType(label: name)?.label ?? Self.idosTransportDescriptionLabels[name] else { return part }
            return text(label) + part[qualifier...]
        }.joined(separator: ", ")
    }

    /// Localizes stable Czech or English IDOS punctuality states while retaining other details verbatim.
    func delayStatus(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }

        if language == .czech, value.range(of: #"^Current delay of [0-9]+ minutes?$"#, options: .regularExpression) != nil {
            return text(.currentDelay, String(value.filter(\.isNumber)))
        }
        let knownStates: [(sourceVariants: [String], key: LocalizationKey)] = [
            (["Currently no delay", "Aktuálně bez zpoždění"], .currentlyNoDelay),
            (["Departure tends to be on time", "Odjezd bývá včas"], .departureTendsToBeOnTime),
            (["Arrival tends to be on time", "Příjezd bývá včas"], .arrivalTendsToBeOnTime),
            (["Departure tends to be delayed", "Odjezd bývá zpožděn"], .departureTendsToBeDelayed),
            (["Arrival tends to be delayed", "Příjezd bývá zpožděn"], .arrivalTendsToBeDelayed),
        ]
        if let state = knownStates.first(where: { state in
            state.sourceVariants.contains {
                value.compare($0, options: .caseInsensitive) == .orderedSame
            }
        }) {
            return text(state.key)
        }
        return value
    }

    /// Rounds stop distances to whole kilometres unless the reader requests the published precision.
    func serviceDistance(_ value: String?, verbose: Bool) -> String {
        guard let value else { return "" }
        guard value.hasSuffix("km") else { return value }
        let number = value.dropLast(2).trimmingCharacters(in: .whitespaces)
        guard number.range(of: #"^[0-9]+[.,][0-9]+$"#, options: .regularExpression) != nil else { return value }
        let decimal = number.replacingOccurrences(of: ",", with: ".")
        if verbose {
            let localized = language == .czech ? decimal.replacingOccurrences(of: ".", with: ",") : decimal
            return "\(localized) km"
        }
        guard let km = Double(decimal), let rounded = Int(exactly: km.rounded()) else { return value }
        return "\(rounded) km"
    }

    /// Expands the compact platform/track notation used by railway results while leaving ordinary
    /// platform or stand identifiers unchanged for other transport modes.
    func connectionPlatform(_ value: String, transportMode: TransitTransportMode?) -> String {
        guard transportMode == .train, platformTrackComponents(value) != nil else {
            return text(.platformInline, value)
        }
        return platformTrack(value)
    }

    /// Presents one semantic IDOS platform/track value as separate passenger-facing labels.
    func platformTrack(_ value: String) -> String {
        guard let components = platformTrackComponents(value) else {
            return text(.platformTrackInline, value)
        }
        return platformAndTrack(platform: components.platform, track: components.track)
    }

    /// Keeps separately supplied platform and track fields in the same localized phrase as a
    /// compact combined value.
    func platformAndTrack(platform: String, track: String) -> String {
        return [
            text(.platformInline, platform),
            text(.trackInline, track),
        ].joined(separator: " ")
    }

    private func platformTrackComponents(
        _ value: String
    ) -> (platform: String, track: String)? {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        let platform = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let track = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !platform.isEmpty, !track.isEmpty else { return nil }
        return (platform, track)
    }
}
