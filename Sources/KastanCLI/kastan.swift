import Foundation
import Kastan
#if os(Windows)
import ucrt
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension TransitConnectionOption {
    /// Maps every provider-neutral journey option to the stable English spellings accepted by `connections`.
    var connectionCommandNames: Set<String> {
        switch self {
        case .onlyDirect:
            ["--direct", "--only-direct", "-x"]
        case .via:
            ["--via", "-V"]
        case .transportModeFilters:
            ["--transport-mode"]
        case .carrierFilter:
            ["--carrier"]
        case .lineFilter:
            ["--line"]
        case .maximumTransfers:
            ["--max-transfers", "-X"]
        case .minimumTransferTime:
            ["--min-transfer-time", "-M"]
        case .maximumTransferTime:
            ["--max-transfer-time"]
        case .maximumWalkingTime:
            ["--max-walking-time"]
        case .maximumCityWalkingTime:
            ["--max-city-walking-time"]
        case .walkToNearbyStops:
            ["--walk-to-nearby-stops"]
        case .sameNameWalkingTransfersOnly:
            ["--same-name-walking-transfers-only"]
        case .wheelchairAccessibleConnectionsOnly:
            ["--wheelchair-accessible-connections-only"]
        case .lowFloorConnectionsOnly:
            ["--low-floor-connections-only"]
        case .preferTrainsOverBuses:
            ["--prefer-trains-over-buses"]
        case .trainConnectionsForWheelchairPassengers:
            ["--train-connections-for-wheelchair-passengers"]
        case .trainConnectionsForPassengersWithChildren:
            ["--train-connections-for-passengers-with-children"]
        case .connectionsForPassengersWithBicycles:
            ["--connections-for-passengers-with-bicycles"]
        case .preferBusyRoutes:
            ["--prefer-busy-routes"]
        case .bedOrCouchettePreference:
            ["--bed-or-couchette-preference"]
        case .trainsWithoutCompulsoryReservationOnly:
            ["--trains-without-compulsory-reservation-only"]
        }
    }

    /// Direct-only is the sole flag; every other option carries a value and preserves its full library domain.
    var connectionCommandTakesValue: Bool {
        self != .onlyDirect
    }
}

extension TransitConnectionTransportMode {
    /// Supplies an unambiguous kebab-case value for the repeatable CLI transport-mode option.
    var connectionCommandValue: String {
        switch self {
        case .highestQualityTrain: "highest-quality-train"
        case .higherQualityTrain: "higher-quality-train"
        case .interregionalTrain: "interregional-train"
        case .regionalTrain: "regional-train"
        case .bus: "bus"
        case .ship: "ship"
        case .other: "other"
        case .localBus: "local-bus"
        case .longDistanceBus: "long-distance-bus"
        case .internationalBus: "international-bus"
        case .cityTram: "city-tram"
        case .cityBus: "city-bus"
        case .cityCableway: "city-cableway"
        case .cityTrolleybus: "city-trolleybus"
        case .cityMetro: "city-metro"
        case .cityRegionalBus: "city-regional-bus"
        case .cityAccessibleLine: "city-accessible-line"
        case .cityShip: "city-ship"
        case .cityNightBus: "city-night-bus"
        case .cityNightTram: "city-night-tram"
        case .cityReplacementBus: "city-replacement-bus"
        case .citySchoolBus: "city-school-bus"
        case .cityContractBus: "city-contract-bus"
        case .cityRailReplacement: "city-rail-replacement"
        case .cityTrain: "city-train"
        case .cityReplacementTram: "city-replacement-tram"
        case .cityRegionalNightBus: "city-regional-night-bus"
        case .cityOther: "city-other"
        case .cityDemandResponsive: "city-demand-responsive"
        }
    }

    /// Resolves one documented CLI spelling without accepting private provider values.
    static func connectionCommandMode(for value: String) -> Self? {
        allCases.first { $0.connectionCommandValue == value.lowercased() }
    }
}

private extension TransitDataSource {
    /// Expand shortcuts in user input while keeping saved identifiers and published URLs intact.
    func expandTimetableShortcut(_ value: String) throws -> String {
        guard descriptor.id == .idos else { return value }
        let matches = IDOSTimetableShortcuts.identifiers(for: value)
        if matches.count > 1 {
            throw CommandError.ambiguousTimetable(value, try matches.map(resolveTimetable))
        }
        return matches.first ?? value
    }

    func resolveTimetableArgument(_ value: String?) throws -> TransitTimetable {
        guard descriptor.id == .idos, let value else { return try resolveTimetable(value) }

        // Prefer known IDs, names and shortcuts (including "vla" for Vlašim). IDOS also accepts
        // arbitrary custom slugs, so only fall back to those after checking the catalog.
        let expanded = try expandTimetableShortcut(value)
        let resolved = Result { try resolveTimetable(expanded) }
        if let exact = try? resolved.get(), timetables.contains(where: { $0.identifier == exact.identifier }) {
            return exact
        }

        let matches = IDOSTimetableShortcuts.matchingNames(value, in: timetables)
        if matches.count > 1 {
            throw CommandError.ambiguousTimetable(value, matches)
        }
        return try matches.first ?? resolved.get()
    }

    func connectionReference(_ input: String, baseURL: URL) throws -> IDOSConnectionReference? {
        try IDOSConnectionReference(argument: input, baseURL: baseURL, expandTimetable: expandTimetableShortcut)
    }
}

/// Quote provider and alias values as a single shell word. Omit multi-line commands.
private func shellArgument(_ value: String) -> String? {
    guard !value.isEmpty, value.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else { return nil }
    if value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.:".contains($0)) }) {
        return value
    }
    return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

private extension TransitTimetable {
    var commandOptions: String? {
        guard let id = shellArgument(identifier), let source = shellArgument(dataSourceID.rawValue) else { return nil }
        return (dataSourceID == .idos ? "" : "--source \(source) ") + "-T \(id)"
    }

    /// Help and timetable lists show the ID first, followed by any IDOS shortcuts.
    var listedSpellings: String {
        guard dataSourceID == .idos, let shortcuts = IDOSTimetableShortcuts.byIdentifier[identifier] else {
            return identifier
        }
        return ([identifier] + shortcuts).joined(separator: ", ")
    }
}

@main
struct KastanApp {
    static func main() async {
        let runner = CommandRunner(dataSourceRegistry: .builtIn)
        switch await runner.run(
            CommandLine.arguments.dropFirst(),
            executableName: ProcessInfo.processInfo.processName
        ) {
        case .success(let output):
            print(output, terminator: output.utf8.last == UInt8(ascii: "\n") ? "" : "\n")
        case .failure(let message):
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }
}

enum CommandResult {
    case success(String)
    case failure(String)
}

/// Executes one Kaštan CLI invocation and renders its human-readable output in the selected language.
struct CommandRunner {
    let version = "0.20.0"
    let dataSource: any TransitDataSource
    let dataSourceRegistry: TransitDataSourceRegistry
    let aliasFile: StopAliasFile
    let calendarImporter: CalendarImporting
    let preferredLanguageIdentifiers: [String]
    let environment: [String: String]

    private static let defaultPlaceLimit = 8
    private static let defaultConnectionLimit = 5
    private static let defaultDepartureLimit = 10
    private static let detailExampleReference = "vlaky:abc.123"

    private enum Command: String {
        case suggest, connections, detail, calendar
        case delayHistory = "delay-history"
        case departures, arrivals
        case stationTimetables = "station-timetables"
        case aliases, timetables

        init?(argument: String) {
            switch argument {
            case "stations": self = .suggest
            case "station-timetable": self = .stationTimetables
            default: self.init(rawValue: argument)
            }
        }

        var summary: LocalizationKey {
            switch self {
            case .suggest: .helpSuggestSummary
            case .connections: .helpConnectionsSummary
            case .detail: .helpDetailSummary
            case .calendar: .helpCalendarSummary
            case .delayHistory: .helpDelayHistorySummary
            case .departures: .helpDeparturesSummary
            case .arrivals: .helpArrivalsSummary
            case .stationTimetables: .helpStationTimetablesSummary
            case .aliases: .helpAliasesSummary
            case .timetables: .helpTimetablesSummary
            }
        }

        var synopses: [LocalizationKey] {
            switch self {
            case .suggest: [.usageSuggest]
            case .connections: [.usageConnections]
            case .detail: [.usageDetail, .usageServiceDetail]
            case .calendar: [.usageCalendar]
            case .delayHistory: [.usageDelayHistory]
            case .departures: [.usageDepartures]
            case .arrivals: [.usageArrivals]
            case .stationTimetables: [.usageStationTimetables]
            case .aliases: [.usageAliases, .usageAliasesAdd, .usageAliasesRemove, .usageAliasesPath]
            case .timetables: [.usageTimetables]
            }
        }

        var optionNames: Set<String> {
            switch self {
            case .suggest: placeValueOptions.union([stationsOnlyOption]).union(displayFlags)
            case .connections: connectionValueOptions.union(connectionFlags)
            case .departures, .arrivals: departureValueOptions.union(departureFlags)
            case .stationTimetables: stationTimetableValueOptions.union(stationTimetableFlags)
            case .aliases: aliasAddValueOptions.union(displayFlags)
            case .detail: serviceValueOptions.union(detailFlags)
            case .calendar: calendarValueOptions.union(displayFlags)
            case .delayHistory, .timetables: formatOptions.union(displayFlags)
            }
        }

        var defaultLimit: Int? {
            switch self {
            case .suggest: defaultPlaceLimit
            case .connections: defaultConnectionLimit
            case .departures, .arrivals: defaultDepartureLimit
            default: nil
            }
        }
    }

    private static let timetableOptions: Set<String> = ["--timetable", "-T"]
    private static let formatOptions: Set<String> = ["--format", "-o"]
    private static let plainOption = "--plain"
    private static let limitOptions: Set<String> = ["--limit", "-l"]
    private static let stationsOnlyOption = "--stations-only"
    private static let placeTypeOption = "--place-type"
    private static let serviceValueOptions = timetableOptions.union(formatOptions)
    private static let placeValueOptions = serviceValueOptions.union(limitOptions).union([placeTypeOption])
    private static let aliasAddValueOptions = serviceValueOptions.union(["--station", "-s", placeTypeOption])
    private static let displayFlags: Set<String> = ["--verbose", "-v", "--detail"]
    private static let departureFlags = displayFlags.union(["--arrival", "-a", "--departure", "-p"])
    private static let departureValueOptions = placeValueOptions.union([
        "--station", "-s", "--from", "-f", "--date", "-d", "--time", "-m",
    ])
    private static let stationTimetableFlags = displayFlags.union(["--whole-week", "-w"])
    private static let detailFlags = displayFlags.union(["--add-to-calendar", "-c"])
    private static let calendarValueOptions = serviceValueOptions.union(["--date", "-d"])
    private static let stationTimetableValueOptions = serviceValueOptions.union([
        "--line", "-L", "--from", "-f", "--to", "-t", "--municipality", "-u", "--date", "-d",
        placeTypeOption,
    ])
    private static let connectionFlags = departureFlags.union(
        TransitConnectionOption.allCases
            .filter { !$0.connectionCommandTakesValue }
            .flatMap(\.connectionCommandNames)
    )
    private static let connectionOptionValueOptions = Set(
        TransitConnectionOption.allCases
            .filter(\.connectionCommandTakesValue)
            .flatMap(\.connectionCommandNames)
    )
    private static let connectionValueOptions = placeValueOptions.union([
        "--from", "-f", "--to", "-t", "--date", "-d", "--time", "-m",
    ]).union(connectionOptionValueOptions)

    init(
        dataSource: any TransitDataSource = IDOSDataSource(),
        aliasFile: StopAliasFile = StopAliasFile(),
        calendarImporter: CalendarImporting = SystemCalendarImporter(),
        preferredLanguageIdentifiers: [String] = Locale.preferredLanguages,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.dataSource = dataSource
        do {
            self.dataSourceRegistry = try TransitDataSourceRegistry(
                dataSources: [dataSource],
                defaultDataSourceID: dataSource.descriptor.id
            )
        } catch {
            preconditionFailure("Invalid command-line data source: \(error.localizedDescription)")
        }
        self.aliasFile = aliasFile
        self.calendarImporter = calendarImporter
        self.preferredLanguageIdentifiers = preferredLanguageIdentifiers
        self.environment = environment
    }

    /// Creates a runner that can select any registered provider through the global `--source` option.
    init(
        dataSourceRegistry: TransitDataSourceRegistry,
        aliasFile: StopAliasFile = StopAliasFile(),
        calendarImporter: CalendarImporting = SystemCalendarImporter(),
        preferredLanguageIdentifiers: [String] = Locale.preferredLanguages,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.dataSource = dataSourceRegistry.defaultDataSource
        self.dataSourceRegistry = dataSourceRegistry
        self.aliasFile = aliasFile
        self.calendarImporter = calendarImporter
        self.preferredLanguageIdentifiers = preferredLanguageIdentifiers
        self.environment = environment
    }

    /// Reuses the invocation environment while routing one parsed command to its selected provider.
    private init(activeDataSource: any TransitDataSource, copying runner: CommandRunner) {
        dataSource = activeDataSource
        dataSourceRegistry = runner.dataSourceRegistry
        aliasFile = runner.aliasFile
        calendarImporter = runner.calendarImporter
        preferredLanguageIdentifiers = runner.preferredLanguageIdentifiers
        environment = runner.environment
    }

    /// Preserves source compatibility for test harnesses and integrations that used the original client label.
    init(
        client: any TransitDataSource,
        aliasFile: StopAliasFile = StopAliasFile(),
        calendarImporter: CalendarImporting = SystemCalendarImporter(),
        preferredLanguageIdentifiers: [String] = Locale.preferredLanguages,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.init(
            dataSource: client,
            aliasFile: aliasFile,
            calendarImporter: calendarImporter,
            preferredLanguageIdentifiers: preferredLanguageIdentifiers,
            environment: environment
        )
    }

    func output<S: Sequence<String>>(for arguments: S) async -> String {
        switch await run(arguments) {
        case .success(let output), .failure(let output):
            return output
        }
    }

    func run<S: Sequence<String>>(_ arguments: S, executableName: String = "kastan") async -> CommandResult {
        let originalArguments = CommandOptions.normalized(Array(arguments))
        var arguments = originalArguments.filter { $0 != Self.plainOption }
        var localization = Localization(
            language: AppLanguage.preferred(
                languageIdentifiers: preferredLanguageIdentifiers,
                environment: environment
            ),
            executableName: executableName,
            isPlain: originalArguments.contains(Self.plainOption)
        )

        func present(_ output: String, as format: OutputFormat = .text) -> String {
            guard localization.isPlain, format != .json, format != .ics else { return output }
            return removingEmoji(from: output)
        }

        do {
            let invocation = try localizedInvocation(arguments, localization: localization)
            localization = invocation.localization
            arguments = invocation.arguments

            let sourceInvocation = try dataSourceInvocation(arguments)
            arguments = sourceInvocation.arguments

            if arguments.contains("--help") || arguments.contains("-h") {
                let commandArguments = arguments.drop(while: { $0 == "--help" || $0 == "-h" })
                let command = commandArguments.first.flatMap(Command.init(argument:))
                let options = CommandOptions(Array(commandArguments.dropFirst()))
                let wantsTimetableFilters = command == .connections
                    && options.firstOption(named: Self.timetableOptions) != nil
                guard let dataSource = sourceInvocation.dataSource else {
                    if wantsTimetableFilters {
                        throw CommandError.sourceRequired(availableDataSourceIDs)
                    }
                    return .success(present(help(
                        localization: localization, command: command, includesSelectedDataSource: false
                    )))
                }
                let activeRunner = CommandRunner(activeDataSource: dataSource, copying: self)
                if wantsTimetableFilters {
                    let output = try await activeRunner.connectionFilterHelp(options, localization: localization)
                    return .success(present(output))
                }
                return .success(present(activeRunner.help(localization: localization, command: command)))
            }

            if arguments.contains("--version") {
                return .success(version)
            }

            guard let command = arguments.first else {
                let layout = helpLayout
                let overview = [
                    "🌰 Kaštan",
                    layout.paragraph(localization.text(.appDescription)),
                    commandList(localization: localization, layout: layout),
                    layout.section(localization.text(.helpOverview)),
                ].compactMap { $0 }
                return .success(present(overview.joined(separator: "\n\n")))
            }
            guard let dataSource = sourceInvocation.dataSource else {
                throw CommandError.sourceRequired(availableDataSourceIDs)
            }
            let activeRunner = CommandRunner(activeDataSource: dataSource, copying: self)
            let output = try await activeRunner.commandOutput(
                for: command, arguments: arguments, localization: localization
            )
            return .success(present(output, as: OutputFormat.requested(in: arguments)))
        } catch {
            let format = OutputFormat.requested(in: arguments)
            let message = format.renderError(
                Self.errorMessage(for: error, localization: localization),
                localization: localization
            )
            if format == .text, case .unknownCommand(_, let usage)? = error as? CommandError {
                return .failure(present("\(message)\n\n\(usage)"))
            }
            return .failure(present(message, as: format == .ics ? .text : format))
        }
    }

    private func commandOutput(
        for command: String, arguments: [String], localization: Localization
    ) async throws -> String {
        let commandArguments = Array(arguments.dropFirst())
        switch Command(argument: command) {
        case .suggest:
            return try await suggestOutput(
                for: commandArguments, legacyStations: command == "stations", localization: localization
            )
        case .connections:
            return try await connectionsOutput(for: commandArguments, localization: localization)
        case .detail:
            return try await detailOutput(for: commandArguments, localization: localization)
        case .calendar:
            return try await calendarOutput(for: commandArguments, localization: localization)
        case .delayHistory:
            return try await delayHistoryOutput(for: commandArguments, localization: localization)
        case .departures:
            return try await stationBoardOutput(for: commandArguments, command: .departures, localization: localization)
        case .arrivals:
            return try await stationBoardOutput(for: commandArguments, command: .arrivals, localization: localization)
        case .stationTimetables:
            return try await stationTimetablesOutput(for: commandArguments, localization: localization)
        case .aliases:
            return try await aliasesOutput(for: commandArguments, localization: localization)
        case .timetables:
            return try timetablesOutput(for: commandArguments, localization: localization)
        case nil:
            if let output = try await shorthandOutput(for: arguments, localization: localization) {
                return output
            }
            throw CommandError.unknownCommand(command, usage: help(localization: localization))
        }
    }

    /// Removes the provider selector before command-specific parsing and resolves an explicit or sole regular source.
    ///
    /// Multiple regular sources intentionally remain unresolved so help and version can work without a selection;
    /// commands turn that unresolved state into a localized required-source error.
    private func dataSourceInvocation(
        _ arguments: [String]
    ) throws -> (arguments: [String], dataSource: (any TransitDataSource)?) {
        var remaining: [String] = []
        var requestedSourceID: TransitDataSourceID?
        var index = 0

        while index < arguments.count {
            let argument = arguments[index]
            if argument == "--source" {
                guard arguments.indices.contains(index + 1),
                      !arguments[index + 1].hasPrefix("-"),
                      !arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else {
                    throw CommandError.missingSource(argument, availableDataSourceIDs)
                }

                requestedSourceID = TransitDataSourceID(
                    arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                )
                index += 2
                continue
            }

            if argument.hasPrefix("--source=") {
                let value = String(argument.dropFirst("--source=".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else {
                    throw CommandError.missingSource("--source", availableDataSourceIDs)
                }

                requestedSourceID = TransitDataSourceID(value)
                index += 1
                continue
            }

            remaining.append(argument)
            index += 1
        }

        guard let requestedSourceID else {
            let dataSource = dataSourceRegistry.descriptors.count == 1
                ? dataSourceRegistry.defaultDataSource
                : nil
            return (remaining, dataSource)
        }
        guard let dataSource = dataSourceRegistry.dataSource(for: requestedSourceID) else {
            throw CommandError.unknownSource(requestedSourceID.rawValue, availableDataSourceIDs)
        }
        return (remaining, dataSource)
    }

    private var availableDataSourceIDs: String {
        dataSourceRegistry.descriptors.map(\.id.rawValue).joined(separator: ", ")
    }

    private var helpLayout: HelpLayout {
        HelpLayout(width: max(40, environment["COLUMNS"].flatMap(Int.init) ?? 80))
    }

    private func journeyHelpSections(localization: Localization) -> [String] {
        [
            localization.text(.helpConnectionOptions),
            localization.text(.helpTransferOptions),
            localization.text(.helpAccessibilityOptions),
            localization.text(.helpTravelOptions),
        ]
    }

    private func journeyHelpAdditions(localization: Localization, layout: HelpLayout) -> [String: String] {
        [
            "--transport-mode": layout.valueList(localization.text(.helpFilterOperationValues)),
            "--bed-or-couchette-preference": layout.valueList(localization.text(.helpAccommodationValues)),
        ]
    }

    private func placeTypeHelpExamples(
        localization: Localization, layout: HelpLayout, stationTimetable: Bool = false
    ) -> [String: String] {
        let examples: [(String, String, IDOSPlaceType)] = stationTimetable ? [
            ("--from", "Strašnická", .stop),
            ("--to", "Sídliště Libuš", .stop),
        ] : [
            ("--from", "Frýdek-Místek", .station),
            ("--to", "Veřovice", .municipality),
            ("--via", "Frýdlant n.Ostr.", .station),
            ("--station", "Frýdek-Místek", .station),
        ]
        return Dictionary(uniqueKeysWithValues: examples.map { option, place, kind in
            let example = "\(option) '\(place) (\(localization.text(kind.label)))'"
            return (option, placeTypeHelpExample(example, localization: localization, layout: layout))
        })
    }

    private func placeTypeHelpExample(_ example: String, localization: Localization, layout: HelpLayout) -> String {
        let heading = layout.paragraph(localization.text(.helpPlaceTypeExample), indent: 4)
        let indent = example.count + 6 <= layout.width ? "      " : "    "
        return "\(heading)\n\(indent)\(example)"
    }

    private func placeTypeFilterHelp(localization: Localization, layout: HelpLayout) -> String {
        let operations = layout.valueList(localization.text(.helpFilterOperationValues))
        let types = layout.valueList(
            heading: localization.text(.helpPlaceTypes),
            entries: IDOSPlaceType.allCases.map { ($0.rawValue, localization.text($0.helpDescription)) }
        )
        let example = placeTypeHelpExample("\(Self.placeTypeOption) only:station", localization: localization, layout: layout)
        return [operations, types, example].joined(separator: "\n")
    }

    private func helpDefaults(
        localization: Localization, command: Command?, includesSelectedDataSource: Bool
    ) -> [String: String] {
        let preferredLanguage = AppLanguage.preferred(
            languageIdentifiers: preferredLanguageIdentifiers,
            environment: environment
        )
        var defaults = [
            "--language": preferredLanguage.rawValue,
            "--format": OutputFormat.defaultFormat.rawValue,
        ]
        if let limit = command?.defaultLimit {
            defaults["--limit"] = String(limit)
        }
        if command == .arrivals {
            defaults["--arrival"] = localization.text(.arrival).lowercased()
        } else if command == .connections || command == .departures {
            defaults["--departure"] = localization.text(.departure).lowercased()
        }
        if command == .stationTimetables {
            defaults["--whole-week"] = localization.text(.helpDefaultSelectedDay)
        }
        if dataSourceRegistry.descriptors.count == 1 {
            defaults["--source"] = dataSourceRegistry.defaultDataSourceID.rawValue
        }
        if includesSelectedDataSource, let command {
            if command != .aliases, command.optionNames.contains("--timetable") {
                defaults["--timetable"] = dataSource.defaultTimetable.identifier
            }
            if command == .calendar {
                defaults["--date"] = localization.text(.helpSelectedMonth)
            } else if dataSource.descriptor.id == .idos, command.optionNames.contains("--date") {
                defaults["--date"] = localization.text(.helpDefaultToday)
            }
            if dataSource.descriptor.id == .idos, command.optionNames.contains("--time") {
                defaults["--time"] = localization.text(.helpDefaultNow)
            }
        }
        return defaults.mapValues { localization.text(.helpDefaultValue, $0) }
    }

    private func connectionDetailHelpExample(
        localization: Localization, layout: HelpLayout, indent: Int
    ) -> String {
        let reference = Self.detailExampleReference
        return [
            layout.paragraph(localization.text(.helpConnectionDetailWorkflow), indent: indent),
            layout.shellExample(localization.text(.helpConnectionDetailSearchCommand), indent: indent + 2),
            layout.paragraph(localization.text(.helpConnectionDetailExampleOutput), indent: indent),
            layout.shellExample("\(localization.executableName) detail \(reference)", indent: indent + 2),
            layout.paragraph(localization.text(.helpConnectionDetailHint), indent: indent),
            layout.paragraph(localization.text(.helpConnectionDetailShorthand, reference), indent: indent),
        ].joined(separator: "\n")
    }

    private func connectionCalendarHelpExamples(
        localization: Localization, layout: HelpLayout
    ) -> (export: String, calendarImport: String) {
        let command = localization.text(.helpConnectionDetailExampleCommand, "<reference>")
        let export = layout.paragraph(localization.text(.helpConnectionCalendarExportExample), indent: 4)
        let calendarImport = layout.paragraph(localization.text(.helpConnectionCalendarImportExample), indent: 4)
        return (
            export + "\n" + layout.shellExample("\(command) --format ics > connection.ics", indent: 6),
            calendarImport + "\n" + layout.shellExample("\(command) -c", indent: 6)
        )
    }

    private func commandList(localization: Localization, layout: HelpLayout) -> String {
        let groups: [[Command]] = [
            [.connections, .departures, .arrivals, .stationTimetables],
            [.timetables, .suggest, .detail, .calendar, .delayHistory],
            [.aliases],
        ]
        let rows = groups.map { group in
            group.map { layout.entry($0.rawValue, description: localization.text($0.summary)) }
                .joined(separator: "\n")
        }.joined(separator: "\n\n")
        let heading = layout.paragraph(localization.text(.helpCommandsHeading))
        return heading + "\n" + rows
    }

    /// Shows shared options in the command overview and detailed options in individual command help.
    private func help(
        localization: Localization,
        command: Command? = nil,
        includesSelectedDataSource: Bool = true
    ) -> String {
        let sourceDescription = if dataSourceRegistry.descriptors.count == 1 {
            localization.text(.helpSourceOptional, availableDataSourceIDs)
        } else {
            localization.text(.helpSourceRequired, availableDataSourceIDs)
        }
        let defaults = helpDefaults(
            localization: localization, command: command, includesSelectedDataSource: includesSelectedDataSource
        )
        let layout = helpLayout
        var sections = [localization.text(.helpGeneralOptions, sourceDescription)]
        let formatValues = localization.text(.helpOutputFormatValues)
        var additions = [
            "--language": layout.valueList(localization.text(.helpLanguageValues)),
            "--format": layout.valueList(formatValues),
        ]
        var content: [String] = []
        let showsIDOSExamples = includesSelectedDataSource ? dataSource.descriptor.id == .idos
            : dataSourceRegistry.descriptors.contains { $0.id == .idos }

        if let command {
            sections.append(localization.text(.helpSearchOptions))
            var timetableHelp: [String] = []
            if showsIDOSExamples {
                if command.optionNames.contains(Self.placeTypeOption) {
                    additions[Self.placeTypeOption] = placeTypeFilterHelp(localization: localization, layout: layout)
                }
                switch command {
                case .connections, .departures, .arrivals, .stationTimetables, .aliases:
                    additions.merge(placeTypeHelpExamples(
                        localization: localization, layout: layout, stationTimetable: command == .stationTimetables
                    )) { _, example in example }
                case .suggest:
                    let example = "'Frýdek-Místek (\(localization.text(.placeDescriptionStation)))'"
                    content.append(placeTypeHelpExample(example, localization: localization, layout: layout))
                case .timetables:
                    content.append(layout.paragraph(localization.text(.helpTimetableShortcuts)))
                case .detail, .calendar, .delayHistory:
                    break
                }
            }
            if command == .connections {
                sections.append(contentsOf: journeyHelpSections(localization: localization))
                additions.merge(journeyHelpAdditions(localization: localization, layout: layout)) { _, new in new }
                additions["--verbose"] = layout.paragraph(localization.text(.helpConnectionVerboseLabels), indent: 4)
                let examples = connectionCalendarHelpExamples(localization: localization, layout: layout)
                additions["--detail"] = [
                    connectionDetailHelpExample(localization: localization, layout: layout, indent: 4),
                    layout.paragraph(localization.text(.helpServiceLinks), indent: 4),
                    examples.export,
                    examples.calendarImport,
                ].joined(separator: "\n")
                additions["--help"] = localization.text(.helpTimetableFiltersHint).split(separator: "\n")
                    .enumerated().map { index, line in
                        let indent = index == 0 ? 4 : 6
                        return layout.paragraph(String(line), indent: indent, continuationIndent: indent + 2)
                    }.joined(separator: "\n")
                timetableHelp.append(layout.paragraph(localization.text(.helpTimetableFiltersReference), indent: 4))
            }
            if command == .departures || command == .arrivals {
                additions["--detail"] = layout.paragraph(localization.text(.helpBoardDetail), indent: 4)
            }
            if command == .stationTimetables {
                sections.append(localization.text(.helpStationTimetableOptions))
            }
            if command == .detail {
                let examples = connectionCalendarHelpExamples(localization: localization, layout: layout)
                let formats = layout.valueList(formatValues + "\n" + localization.text(.helpCalendarFormatValue))
                additions["--format"] = formats + "\n" + examples.export
                additions["--add-to-calendar"] = examples.calendarImport
                content.append(connectionDetailHelpExample(localization: localization, layout: layout, indent: 0))
                content.append(layout.paragraph(localization.text(.helpConnectionDetailLookup)))
                content.append(layout.paragraph(localization.text(.helpServiceLinks)))
            }
            if command == .delayHistory {
                content.append(layout.paragraph(localization.text(.helpDelayHistoryLookup)))
            }
            if command == .calendar {
                content.append(layout.paragraph(localization.text(.helpCalendarLookup)))
                content.append(layout.shellExample(localization.text(.helpCalendarExample), indent: 2))
            }
            if command != .detail, command != .calendar, command.optionNames.contains("--timetable") {
                if includesSelectedDataSource {
                    let entries = dataSource.timetables.map { timetable in
                        (timetable.listedSpellings, localization.timetableName(timetable))
                    }
                    if !entries.isEmpty {
                        if showsIDOSExamples {
                            timetableHelp.append(layout.paragraph(localization.text(.helpTimetableShortcuts), indent: 4))
                        }
                        timetableHelp.append(layout.valueList(
                            heading: localization.text(.helpTimetableValues), entries: entries, separator: "–"
                        ))
                    }
                } else {
                    timetableHelp.append(layout.paragraph(localization.text(.helpTimetableSelectSource), indent: 4))
                }
            }
            if !timetableHelp.isEmpty {
                additions["--timetable"] = timetableHelp.joined(separator: "\n")
            }
        } else {
            content.append(commandList(localization: localization, layout: layout))
            content.append(layout.paragraph(localization.text(.helpCommandHint)))
            content.append(layout.paragraph(localization.text(.helpShorthandHint)))
            if includesSelectedDataSource && showsIDOSExamples {
                content.append(layout.paragraph(localization.text(.helpConnectionDetailShorthand, Self.detailExampleReference)))
                content.append(layout.paragraph(localization.text(.helpTimetableShortcutExample)))
            }
        }

        let verboseDescription: LocalizationKey = switch command {
        case .detail: .helpConnectionDetailVerbose
        case .calendar: .helpCalendarVerbose
        case .suggest: .helpSuggestVerbose
        case .timetables: .helpTimetablesVerbose
        case .stationTimetables: .helpStationTimetableVerbose
        case .delayHistory: .helpHistoryVerbose
        case .aliases: .helpAliasesVerbose
        default: .helpVerbose
        }
        let followUp: LocalizationKey? = switch command {
        case .suggest, .stationTimetables: .helpStationCommands
        case .aliases: .helpAliasCommands
        case .delayHistory: .helpHistoryCommands
        case .timetables: .helpTimetableCommands
        default: nil
        }
        if let followUp {
            additions["--detail"] = layout.paragraph(localization.text(followUp), indent: 4)
        }
        sections.append(localization.text(.helpOutputOptions, localization.text(verboseDescription)))
        var optionNames = Self.formatOptions.union(command?.optionNames ?? [])
            .union(["--help", "--version", "--language", "--source", Self.plainOption])
        if !showsIDOSExamples {
            optionNames.remove(Self.placeTypeOption)
        }
        content += sections.compactMap {
            layout.section($0, including: optionNames, defaultNotes: defaults, additions: additions)
        }
        if command == .aliases {
            content.append(layout.paragraph(localization.text(.helpAliasLocation)))
        }

        let synopses = (command?.synopses ?? [.helpRootSynopsis]).map { layout.synopsis(localization.text($0)[...]) }
        let usage = ([localization.text(.helpUsageHeading)] + synopses).joined(separator: "\n")
        return ([usage] + content).joined(separator: "\n\n")
    }

    private func connectionFilterHelp(_ options: CommandOptions, localization: Localization) async throws -> String {
        try requireCapability(.connections)
        try options.rejectUnknownOptions(
            allowedFlags: Self.connectionFlags.union(["--help", "-h"]),
            allowedValueOptions: Self.connectionValueOptions
        )
        let timetable = try options.timetable(dataSource: dataSource)
        let language = localization.language.idosLanguage
        let idosBaseURL = (dataSource as? IDOSDataSource)?.baseURL
        async let publishedDefaults = IDOSHelpDefaults.fetch(
            from: idosBaseURL, timetable: timetable, language: language
        )
        let available: TransitConnectionSearchOptions
        if let known = dataSource.knownConnectionSearchOptions(for: timetable) {
            available = known
        } else {
            available = try await dataSource.connectionSearchOptions(
                for: timetable, language: language
            )
        }
        let filters = TransitConnectionOption.allCases.filter { option in
            available.options.contains(option)
                && dataSource.descriptor.supports(option)
                && dataSource.supportsConnectionOption(option, for: timetable)
        }
        let layout = helpLayout
        let heading = layout.paragraph(
            localization.text(.helpTimetableFilters, localization.timetableName(timetable), timetable.identifier)
        )
        let modes = TransitConnectionTransportMode.allCases
            .filter { available.transportModes.contains($0) }
            .map { ($0.connectionCommandValue, localization.connectionModeDescription($0)) }
        var additions = journeyHelpAdditions(localization: localization, layout: layout)
        if dataSource.descriptor.id == .idos {
            additions.merge(placeTypeHelpExamples(localization: localization, layout: layout)) { _, example in example }
        }
        if !modes.isEmpty {
            let modeDescriptions = layout.valueList(
                heading: localization.text(.helpTimetableTransportModes),
                entries: modes
            )
            additions["--transport-mode", default: ""] += "\n" + modeDescriptions
        }
        let optionNames = Set(filters.flatMap(\.connectionCommandNames))
        let defaults = await publishedDefaults.mapValues { localization.text(.helpDefaultValue, $0) }
        let groups = journeyHelpSections(localization: localization).compactMap {
            layout.section($0, including: optionNames, defaultNotes: defaults, additions: additions)
        }
        let content = groups.isEmpty
            ? [layout.paragraph(localization.text(.helpNoTimetableFilters), indent: 2)]
            : groups
        let footer = layout.paragraph(localization.text(.helpAllConnectionOptions))
        return ([heading] + content + [footer]).joined(separator: "\n\n")
    }

    /// Removes global language options before command parsing and resolves the invocation's output language.
    private func localizedInvocation(
        _ arguments: [String],
        localization: Localization
    ) throws -> (arguments: [String], localization: Localization) {
        var remaining: [String] = []
        var requestedLanguage: AppLanguage?
        var index = 0

        while index < arguments.count {
            let argument = arguments[index]
            if argument == "--language" || argument == "--lang" {
                guard arguments.indices.contains(index + 1), !arguments[index + 1].hasPrefix("-") else {
                    throw CommandError.missingLanguage(argument)
                }

                let value = arguments[index + 1]
                guard let language = AppLanguage(identifier: value) else {
                    throw CommandError.invalidLanguage(value)
                }

                requestedLanguage = language
                index += 2
                continue
            }

            if argument.hasPrefix("--language=") || argument.hasPrefix("--lang=") {
                let value = argument
                    .split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                    .last
                    .map(String.init) ?? ""
                guard !value.isEmpty else {
                    throw CommandError.missingLanguage(String(argument.prefix { $0 != "=" }))
                }
                guard let language = AppLanguage(identifier: value) else {
                    throw CommandError.invalidLanguage(value)
                }

                requestedLanguage = language
                index += 1
                continue
            }

            remaining.append(argument)
            index += 1
        }

        return (remaining, requestedLanguage.map(localization.selectingLanguage) ?? localization)
    }

    /// Presents known failures in the requested language and preserves stable diagnostic identifiers.
    private static func errorMessage(for error: Error, localization: Localization) -> String {
        if let error = error as? CommandError {
            return error.message(localization: localization)
        }

        if let error = error as? TransitDataSourceError {
            switch error {
            case .unsupportedConnectionOption(let option, let timetable):
                return CommandError.unsupportedConnectionOptionForTimetable(
                    option.connectionCommandNames.sorted().first ?? option.rawValue,
                    timetableName: localization.timetableName(timetable),
                    timetableIdentifier: timetable.identifier
                ).message(localization: localization)
            case .unsupportedConnectionTransportMode(let mode, let timetable):
                return localization.text(
                    .unsupportedTransportModeForTimetable,
                    mode.connectionCommandValue,
                    localization.timetableName(timetable),
                    timetable.identifier
                )
            case .unsupported(_, let source):
                return localization.text(.unsupportedSourceOperation, source.displayName)
            case .invalidTimetable(let value, let source):
                return localization.text(.invalidSourceTimetable, value, source.displayName)
            case .invalidStationTimetableMunicipality(let value, let source):
                return localization.text(.invalidSourceMunicipality, value, source.displayName)
            case .invalidDataSourceValue(let source):
                return localization.text(.invalidSourceValue, source.displayName)
            case .valueBelongsToDifferentSource(let expected, let actual):
                return localization.text(.differentValueSource, actual.rawValue, expected.rawValue)
            case .valueBelongsToDifferentTimetable(let expected, let actual, let source):
                return localization.text(.differentValueTimetable, actual, source.rawValue, expected)
            case .pageBelongsToDifferentSource(let expected, let actual):
                return localization.text(.differentPageSource, actual.rawValue, expected.rawValue)
            }
        }

        if let error = error as? IDOSError {
            switch error {
            case .invalidResponse:
                return localization.text(.idosInvalidResponse)
            case .invalidURL:
                return localization.text(.idosInvalidURL)
            case .invalidJSONP:
                return localization.text(.idosInvalidJSONP)
            case .invalidTimetable(let value):
                return localization.text(.idosInvalidTimetable, value)
            case .invalidStationTimetableMunicipality(let value, let timetable):
                let timetableName = localization.timetableName(timetable)
                let available = TransitStationTimetableMunicipality.available(for: timetable)
                    .map(\.name)
                    .joined(separator: ", ")
                return available.isEmpty
                    ? localization.text(.timetableWithoutMunicipality, timetableName)
                    : localization.text(
                        .invalidStationTimetableMunicipality,
                        value,
                        timetableName,
                        available
                    )
            case .networkUnavailable(let detail):
                let detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
                // The IDOS library's completion-handler transport retains only the platform message.
                if detail == "The request timed out." || detail == URLError(.timedOut).localizedDescription {
                    return localization.text(.networkTimeout)
                }
                return localization.text(.networkUnavailable)
            case .emailUnavailable:
                return localization.text(.emailUnavailable)
            case .emailSendingFailed:
                return localization.text(.emailSendingFailed)
            case .calendarUnavailable:
                return localization.text(.calendarUnavailable)
            case .dateLimitsUnavailable:
                return localization.text(.dateLimitsUnavailable)
            case .pdfUnavailable:
                return localization.text(.pdfUnavailable)
            case .stationTimetableUnavailable:
                return localization.text(.stationTimetableUnavailable)
            case .invalidServiceIdentifier(let value):
                return localization.text(.invalidServiceIdentifier, value)
            case .serviceDetailUnavailable:
                return localization.text(.serviceDetailUnavailable)
            }
        }

        if let error = error as? StopAliasError {
            switch error {
            case .aliasNotFound(let name):
                return localization.text(.aliasNotFound, name)
            case .invalidAliasName:
                return localization.text(.invalidAliasName)
            case .invalidStation:
                return localization.text(.invalidAliasStation)
            }
        }

        if case .invalidData(let url)? = error as? CLIStopAliasFileError {
            return localization.text(.invalidAliasFile, url.path)
        }

        if let error = error as? URLError {
            return localization.text(networkErrorKey(error.code))
        }

        if error is CancellationError {
            return localization.text(.operationCancelled)
        }

        if let cocoa = error as? CocoaError, let key = fileErrorKey(cocoa.code) {
            let message = localization.text(key)
            return cocoa.filePath.map { "\(message) (\($0))" } ?? message
        }

        let diagnostic = error as NSError
        return localization.text(.fallbackError, diagnostic.domain, String(diagnostic.code))
    }

    private static func networkErrorKey(_ code: URLError.Code) -> LocalizationKey {
        switch code {
        case .timedOut: .networkTimeout
        case .notConnectedToInternet: .networkOffline
        case .cannotFindHost, .dnsLookupFailed: .networkHostNotFound
        case .cannotConnectToHost: .networkServerUnreachable
        case .networkConnectionLost: .networkConnectionLost
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: .networkSecureConnectionFailed
        case .badServerResponse, .cannotParseResponse: .networkInvalidResponse
        case .cancelled: .operationCancelled
        default: .networkUnavailable
        }
    }

    private static func fileErrorKey(_ code: CocoaError.Code) -> LocalizationKey? {
        switch code {
        case .fileNoSuchFile, .fileReadNoSuchFile: .fileNotFound
        case .fileReadNoPermission: .fileReadDenied
        case .fileWriteNoPermission, .fileWriteVolumeReadOnly: .fileWriteDenied
        case .fileWriteOutOfSpace: .fileNoSpace
        case .fileReadCorruptFile: .fileCorrupt
        default: nil
        }
    }

    private func boardOptions(_ options: CommandOptions) -> DisplayOptions {
        DisplayOptions(options, supportsDetail: dataSource.descriptor.supports(.departures))
    }

    private func suggestOutput(
        for arguments: [String], legacyStations: Bool, localization: Localization
    ) async throws -> String {
        let options = CommandOptions(arguments)
        let stationsOnly = legacyStations || options.contains(Self.stationsOnlyOption)
        try requireCapability(stationsOnly ? .stationSearch : .placeSuggestions)
        try options.rejectUnknownOptions(allowedFlags: Self.displayFlags.union([Self.stationsOnlyOption]), allowedValueOptions: Self.placeValueOptions)
        let format = try options.outputFormat(for: legacyStations ? "stations" : "suggest")
        let limit = try options.integerValue(for: "--limit", short: "-l", minimum: 1) ?? Self.defaultPlaceLimit
        let typeFilter = try placeTypeFilter(in: options)
        let timetable = try options.timetable(dataSource: dataSource)
        let prefix = options.positional(valueOptions: Self.placeValueOptions)
            .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !prefix.isEmpty else {
            throw CommandError.usage(.usageSuggest)
        }

        let matches = try await placeSuggestions(
            for: prefix, timetable: timetable, limit: limit, stationsOnly: stationsOnly, typeFilter: typeFilter
        )
        let suggestions = Array(matches.suggestions.prefix(limit))
        // Preserve the original JSON key for scripts that still invoke the stations alias.
        if legacyStations && format == .json {
            return try JSON.write(StationsOutput(query: prefix, timetable: timetable, stations: suggestions))
        }
        return try format.renderSuggestions(
            SuggestedPlacesOutput(query: prefix, timetable: timetable, suggestions: suggestions),
            stationsOnly: stationsOnly, display: boardOptions(options), localization: localization
        )
    }

    private func connectionsOutput(for arguments: [String], localization: Localization) async throws -> String {
        try requireCapability(.connections)
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(
            allowedFlags: Self.connectionFlags,
            allowedValueOptions: Self.connectionValueOptions
        )
        let format = try options.outputFormat(for: "connections")
        let showDetail = options.contains("--detail")
        let limit = try options.integerValue(for: "--limit", short: "-l", minimum: 1) ?? Self.defaultConnectionLimit
        let isArrival = try options.isArrivalTimeMode()
        let typeFilter = try placeTypeFilter(in: options)

        let aliasDatabase = try aliasFile.loadWithSelections()

        let input = try journeyInput(in: options, placeCount: 2)
        let endpoints = try connectionEndpoints(
            from: options.value(for: "--from", short: "-f"),
            to: options.value(for: "--to", short: "-t"),
            positional: input.places
        )

        let fromPlace = resolvePlace(endpoints.from, in: aliasDatabase)
        let toPlace = resolvePlace(endpoints.to, in: aliasDatabase)
        let viaPlaces = options.values(for: "--via", short: "-V").map { resolvePlace($0, in: aliasDatabase) }
        let transportModeFilter = try options.transportModeFilter(for: "--transport-mode")
        let carrierFilter = try options.nameFilter(for: "--carrier")
        let lineFilter = try options.nameFilter(for: "--line")
        let timetable = try resolveTimetable(
            explicitValue: input.timetable,
            aliases: ([fromPlace, toPlace] + viaPlaces).compactMap(\.alias)
        )
        let maxTransfers = try options.nonNegativeIntegerValue(for: "--max-transfers", short: "-X")
        let minimumTransferTime = try options.integerValue(
            for: "--min-transfer-time",
            short: "-M",
            minimum: -1
        )
        let maximumTransferTime = try options.nonNegativeIntegerValue(for: "--max-transfer-time")
        let maximumWalkingTime = try options.nonNegativeIntegerValue(for: "--max-walking-time")
        let maximumCityWalkingTime = try options.nonNegativeIntegerValue(for: "--max-city-walking-time")
        let walkToNearbyStops = try options.booleanValue(for: "--walk-to-nearby-stops")
        let sameNameWalkingTransfersOnly = try options.booleanValue(
            for: "--same-name-walking-transfers-only"
        )
        let wheelchairAccessibleConnectionsOnly = try options.booleanValue(
            for: "--wheelchair-accessible-connections-only"
        )
        let lowFloorConnectionsOnly = try options.booleanValue(for: "--low-floor-connections-only")
        let preferTrainsOverBuses = try options.booleanValue(for: "--prefer-trains-over-buses")
        let trainConnectionsForWheelchairPassengers = try options.booleanValue(
            for: "--train-connections-for-wheelchair-passengers"
        )
        let trainConnectionsForPassengersWithChildren = try options.booleanValue(
            for: "--train-connections-for-passengers-with-children"
        )
        let connectionsForPassengersWithBicycles = try options.booleanValue(
            for: "--connections-for-passengers-with-bicycles"
        )
        let preferBusyRoutes = try options.booleanValue(for: "--prefer-busy-routes")
        let bedOrCouchettePreference = try options.bedOrCouchettePreferenceValue(
            for: "--bed-or-couchette-preference"
        )
        let trainsWithoutCompulsoryReservationOnly = try options.booleanValue(
            for: "--trains-without-compulsory-reservation-only"
        )
        try requireConnectionOptions(in: options, timetable: timetable)
        let fromSelection = try await placeSelection(for: fromPlace, argument: .from, timetable: timetable, typeFilter: typeFilter)
        let toSelection = try await placeSelection(for: toPlace, argument: .to, timetable: timetable, typeFilter: typeFilter)
        var viaSelections: [TransitPlaceSelection?] = []
        for place in viaPlaces {
            let selection = try await placeSelection(for: place, argument: .via, timetable: timetable, typeFilter: typeFilter)
            viaSelections.append(selection)
        }
        let via = zip(viaPlaces, viaSelections).map { place, selection in selection?.text ?? place.station }

        let date = options.value(for: "--date", short: "-d")
        let time = options.value(for: "--time", short: "-m")
        let request = TransitConnectionRequest(
            timetable: timetable,
            from: fromSelection?.text ?? fromPlace.station,
            to: toSelection?.text ?? toPlace.station,
            fromSelection: fromSelection,
            toSelection: toSelection,
            date: date,
            time: time,
            serviceDate: CLITransitRequestFormatting.serviceDate(from: date),
            serviceTime: CLITransitRequestFormatting.serviceTime(from: time),
            isArrival: isArrival,
            onlyDirect: options.contains("--direct", short: "-x") || options.contains("--only-direct"),
            via: via,
            viaSelections: viaSelections.contains { $0 != nil } ? viaSelections : nil,
            transportModeFilter: transportModeFilter,
            carrierFilter: carrierFilter,
            lineFilter: lineFilter,
            maxTransfers: maxTransfers,
            minimumTransferTime: minimumTransferTime,
            maximumTransferTime: maximumTransferTime,
            maximumWalkingTime: maximumWalkingTime,
            maximumCityWalkingTime: maximumCityWalkingTime,
            walkToNearbyStops: walkToNearbyStops,
            sameNameWalkingTransfersOnly: sameNameWalkingTransfersOnly,
            wheelchairAccessibleConnectionsOnly: wheelchairAccessibleConnectionsOnly,
            lowFloorConnectionsOnly: lowFloorConnectionsOnly,
            preferTrainsOverBuses: preferTrainsOverBuses,
            trainConnectionsForWheelchairPassengers: trainConnectionsForWheelchairPassengers,
            trainConnectionsForPassengersWithChildren: trainConnectionsForPassengersWithChildren,
            connectionsForPassengersWithBicycles: connectionsForPassengersWithBicycles,
            preferBusyRoutes: preferBusyRoutes,
            bedOrCouchettePreference: bedOrCouchettePreference,
            trainsWithoutCompulsoryReservationOnly: trainsWithoutCompulsoryReservationOnly,
            resultLimit: limit
        )
        let connections = try await dataSource.findConnections(request: request)

        var results = Array(connections.prefix(limit))
        let verbose = options.contains("--verbose", short: "-v")
        if verbose, format != .json {
            let services = results.flatMap(\.legs).map { ($0.id, $0.name, $0.transportMode) }
            let numbers = try await fullBusLineNumbers(
                for: services, timetable: timetable, language: localization.language.idosLanguage
            )
            for index in results.indices {
                results[index].legs = results[index].legs.map { leg in
                    guard leg.transportMode == .bus, let id = leg.id, let number = numbers[id] else { return leg }
                    var displayed = leg
                    displayed.name = BusLineName.withFullNumber(number, in: leg.name)
                    return displayed
                }
            }
        }
        return try format.renderConnections(
            ConnectionsOutput(
                request: request, connections: results, verbose: verbose,
                detailBaseURL: showDetail ? connectionDetailBaseURL : nil,
                showServiceLinks: showDetail && supportsServiceLinks
            ),
            localization: localization
        )
    }

    private var connectionDetailBaseURL: URL? {
        guard dataSource.descriptor.id == .idos, dataSource is any TransitConnectionDetailProviding else { return nil }
        return (dataSource as? IDOSDataSource)?.baseURL ?? IDOSDataSource().baseURL
    }

    private var supportsServiceLinks: Bool {
        connectionDetailBaseURL != nil && dataSource.descriptor.capabilities.contains(.serviceDetails)
    }

    /// Detail and operating calendars resolve the same dated service links and raw IDs.
    private func resolveDetail(
        _ input: String, options: CommandOptions
    ) throws -> (IDOSConnectionReference?, TransitTimetable, String?) {
        let reference = try connectionDetailBaseURL.flatMap { try dataSource.connectionReference(input, baseURL: $0) }
        if let reference {
            // A link already identifies its timetable. Only a raw service ID needs a fallback.
            if options.firstOption(named: Self.timetableOptions) != nil {
                throw CommandError.timetableInReference
            }
            return (reference, try dataSource.resolveTimetable(reference.timetable), reference.serviceID)
        }
        if dataSource.descriptor.id == .idos {
            guard IDOSConnectionReference.isServiceID(input) || options.firstOption(named: Self.timetableOptions) != nil else {
                throw CommandError.invalidDetailReference
            }
        } else if input.contains("://") || input.hasPrefix("\(dataSource.descriptor.id.rawValue):connection:") {
            throw CommandError.connectionDetailsUnavailable(dataSource.descriptor.displayName)
        }
        return (nil, try options.timetable(dataSource: dataSource), input)
    }

    /// Keep the original run date in calendar commands, including for raw IDs supplied with -T.
    private func calendarReference(_ serviceID: String, timetable: TransitTimetable) -> String? {
        guard supportsServiceLinks else { return nil }
        return IDOSConnectionReference(serviceID: serviceID)?.compact
            ?? IDOSConnectionReference(serviceID: "\(timetable.identifier):\(serviceID)")?.compact
    }

    private func calendarOutput(for arguments: [String], localization: Localization) async throws -> String {
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(allowedFlags: Self.displayFlags, allowedValueOptions: Self.calendarValueOptions)
        let format = try options.outputFormat(for: Command.calendar.rawValue)
        let positional = positionalValues(in: options)
        guard positional.count == 1, let input = positional.first else {
            throw CommandError.usage(.usageCalendar)
        }
        let date = try options.value(for: "--date", short: "-d").map { value in
            let pattern = #"^(?:[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}|[0-9]{4}-[0-9]{2}-[0-9]{2})\z"#
            guard value.range(of: pattern, options: .regularExpression) != nil,
                  let date = CLITransitRequestFormatting.serviceDate(from: value), date.year > 0
            else { throw CommandError.invalidCalendarDate(value) }
            return date
        }
        try requireCapability(.serviceDetails)
        try requireCapability(.serviceDateLimits)
        let (_, timetable, serviceID) = try resolveDetail(input, options: options)
        guard let serviceID, dataSource.descriptor.id != .idos || IDOSConnectionReference.isServiceID(serviceID) else {
            throw CommandError.serviceReferenceRequired
        }
        let language = localization.language.idosLanguage
        let service = try await dataSource.serviceDetail(id: serviceID, timetable: timetable, language: language)
        let limits = try await dataSource.serviceDateLimits(for: service, language: language)
        guard !limits.days.isEmpty || date != nil else { throw IDOSError.dateLimitsUnavailable }
        let verbose = options.contains("--verbose", short: "-v")
        return try format.renderCalendar(
            ServiceCalendar(service: service, limits: limits, date: date, allMonths: format == .json || verbose),
            reference: options.contains("--detail") ? calendarReference(serviceID, timetable: timetable) : nil,
            verbose: verbose, localization: localization
        )
    }

    private func detailOutput(for arguments: [String], localization: Localization) async throws -> String {
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(allowedFlags: Self.detailFlags, allowedValueOptions: Self.serviceValueOptions)
        let format = try options.outputFormat(for: Command.detail.rawValue)
        let addToCalendar = options.contains("--add-to-calendar", short: "-c")
        if addToCalendar && format == .ics {
            throw CommandError.conflictingOptions("--add-to-calendar", "--format ics")
        }
        let positional = positionalValues(in: options)
        guard positional.count == 1, let input = positional.first, !input.isEmpty else {
            throw CommandError.usage(.usageDetail)
        }
        let baseURL = connectionDetailBaseURL
        let (reference, timetable, serviceID) = try resolveDetail(input, options: options)
        let language = localization.language.idosLanguage
        let verbose = options.contains("--verbose", short: "-v")
        let showDetail = options.contains("--detail") && supportsServiceLinks
        let exporting = addToCalendar || format == .ics
        func export(_ calendar: String, timetable: TransitTimetable) throws -> String {
            if format == .ics { return calendar }
            let url = try calendarImporter.add(calendar: calendar, fileName: "kastan.ics")
            return try format.renderCalendarImport(
                CalendarImportOutput(reference: reference?.compact ?? input, timetable: timetable, path: url.path),
                localization: localization
            )
        }

        if let serviceID {
            try requireCapability(.serviceDetails)
            if exporting { try requireCapability(.serviceCalendarExport) }
            let service = try await dataSource.serviceDetail(id: serviceID, timetable: timetable, language: language)
            if exporting {
                let calendar = try await dataSource.serviceCalendar(for: service, language: language)
                return try export(calendar, timetable: service.timetable)
            }
            var calendarCommand: String?
            if showDetail, dataSource.descriptor.capabilities.contains(.serviceDateLimits),
               let run = calendarReference(serviceID, timetable: timetable) {
                calendarCommand = format.referenceCommand(run, command: "calendar", localization: localization, inline: true)
            }
            return try format.renderServiceDetail(
                ServiceDetailOutput(service: service, detailReference: reference?.compact),
                verbose: verbose, showDetail: showDetail, calendarCommand: calendarCommand, localization: localization
            )
        }

        guard let provider = dataSource as? any TransitConnectionDetailProviding,
              let baseURL, let reference, let permalink = reference.permalink(baseURL: baseURL)
        else {
            throw CommandError.invalidDetailReference
        }
        if exporting {
            try requireCapability(.connectionCalendarExport)
            guard let exporter = dataSource as? any IDOSPermanentCalendarProviding else {
                throw IDOSError.calendarUnavailable
            }
            let calendar = try await exporter.connectionCalendar(at: permalink, timetable: timetable, language: language)
            return try export(calendar, timetable: timetable)
        }

        // The IDOS provider reloads the actual itinerary behind the permalink.
        let connection = TransitConnection(
            dataSourceID: timetable.dataSourceID, timetableIdentifier: timetable.identifier,
            id: reference.compact, departureTime: "", departureStation: "", arrivalTime: "", arrivalStation: "",
            duration: "", legs: [], shareURL: permalink.absoluteString
        )
        let detail: TransitConnectionDetail
        do {
            detail = try await provider.connectionDetail(for: connection, timetable: timetable, language: language)
        } catch IDOSError.invalidResponse {
            throw CommandError.unresolvedConnectionReference
        }
        let legs = (detail.connection?.legs ?? []).map { ConnectionLegOutput($0, showDetail: showDetail) }
        let routes = format == .json ? [] : try await connectionDetailLegs(legs, timetable: timetable, language: language)
        return try format.renderConnectionDetail(
            ConnectionDetailOutput(id: reference.compact, timetable: timetable, detail: detail, legs: legs, routes: routes),
            showHistory: options.contains("--detail") && dataSource is any IDOSDelayHistoryProviding,
            verbose: verbose,
            localization: localization
        )
    }

    private func delayHistoryOutput(for arguments: [String], localization: Localization) async throws -> String {
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(allowedFlags: Self.displayFlags, allowedValueOptions: Self.formatOptions)
        let format = try options.outputFormat(for: Command.delayHistory.rawValue)
        let positional = positionalValues(in: options)
        guard positional.count == 1, let input = positional.first, !input.isEmpty else {
            throw CommandError.usage(.usageDelayHistory)
        }
        guard let provider = dataSource as? any IDOSDelayHistoryProviding, let baseURL = connectionDetailBaseURL else {
            throw CommandError.delayHistoryUnavailable(dataSource.descriptor.displayName)
        }
        guard let reference = try dataSource.connectionReference(input, baseURL: baseURL), reference.serviceID == nil else {
            throw CommandError.invalidConnectionReference
        }
        let timetable = try dataSource.resolveTimetable(reference.timetable)
        let legs = try await provider.delayHistory(for: reference, language: localization.language.idosLanguage)
        return try format.renderDelayHistory(
            DelayHistoryOutput(reference: reference.compact, timetable: timetable, legs: legs),
            display: DisplayOptions(options),
            localization: localization
        )
    }

    private func connectionDetailLegs(
        _ legs: [ConnectionLegOutput], timetable: TransitTimetable, language: TransitLanguage
    ) async throws -> [ConnectionDetailOutput.Leg] {
        var routes: [String: (name: String?, stops: [TransitServiceStop])] = [:]
        var result: [ConnectionDetailOutput.Leg] = []
        for item in legs {
            try Task.checkCancellation()
            let leg = item.service
            guard let id = leg.id, !id.isEmpty, leg.transportMode != .walk,
                  dataSource.descriptor.capabilities.contains(.serviceDetails)
            else {
                result.append(.init(item: item, route: []))
                continue
            }
            if routes[id] == nil {
                do {
                    let service = try await dataSource.serviceDetail(id: id, timetable: timetable, language: language)
                    routes[id] = (service.name, service.stops)
                } catch {
                    try Task.checkCancellation()
                    routes[id] = (nil, [])
                }
            }
            let route = routes[id]
            result.append(.init(item: item, route: route?.stops ?? [], detailedName: route?.name))
        }
        return result
    }

    private func fullBusLineNumbers(
        for services: [(id: String?, name: String, mode: TransitTransportMode?)],
        timetable: TransitTimetable,
        language: TransitLanguage
    ) async throws -> [String: String] {
        guard dataSource.descriptor.id == .idos, dataSource.descriptor.capabilities.contains(.serviceDetails) else {
            return [:]
        }
        var requested = Set<String>()
        var numbers: [String: String] = [:]
        for service in services {
            guard service.mode == .bus, let id = service.id, !id.isEmpty,
                  BusLineName.number(in: service.name) == nil, requested.insert(id).inserted
            else { continue }
            try Task.checkCancellation()
            do {
                let detail = try await dataSource.serviceDetail(id: id, timetable: timetable, language: language)
                numbers[id] = BusLineName.number(in: detail.name)
            } catch {
                try Task.checkCancellation()
            }
        }
        return numbers
    }

    /// Both station boards use the same search and output formats. The command sets the default direction.
    private func stationBoardOutput(
        for arguments: [String], command: Command, localization: Localization
    ) async throws -> String {
        try requireCapability(.departures)
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(
            allowedFlags: Self.departureFlags,
            allowedValueOptions: Self.departureValueOptions
        )
        let format = try options.outputFormat(for: command.rawValue)
        let limit = try options.integerValue(for: "--limit", short: "-l", minimum: 1) ?? Self.defaultDepartureLimit
        let isArrival = try options.isArrivalTimeMode(defaultArrival: command == .arrivals)
        let typeFilter = try placeTypeFilter(in: options)
        let aliasDatabase = try aliasFile.loadWithSelections()

        let input = try journeyInput(in: options, placeCount: 1)
        guard let station = departureStation(in: options, positional: input.places), !station.isEmpty else {
            throw CommandError.usage(command == .arrivals ? .usageArrivals : .usageDepartures)
        }

        let stationPlace = resolvePlace(station, in: aliasDatabase)
        let timetable = try resolveTimetable(
            explicitValue: input.timetable,
            aliases: [stationPlace.alias].compactMap(\.self)
        )
        let selection = try await placeSelection(for: stationPlace, argument: .station, timetable: timetable, typeFilter: typeFilter)

        let date = options.value(for: "--date", short: "-d")
        let time = options.value(for: "--time", short: "-m")
        let request = TransitDeparturesRequest(
            timetable: timetable,
            station: selection?.text ?? stationPlace.station,
            stationSelection: selection,
            date: date,
            time: time,
            serviceDate: CLITransitRequestFormatting.serviceDate(from: date),
            serviceTime: CLITransitRequestFormatting.serviceTime(from: time),
            isArrival: isArrival
        )
        let departures = try await dataSource.findDepartures(request: request)
        let results = departures.prefix(limit)
        let verbose = options.contains("--verbose", short: "-v")
        let showDetail = options.contains("--detail") && supportsServiceLinks
        var numbers: [String: String] = [:]
        if verbose, format != .json {
            let services = results.map { (Optional($0.id), $0.lineName, $0.transportMode) }
            numbers = try await fullBusLineNumbers(
                for: services, timetable: timetable, language: localization.language.idosLanguage
            )
        }
        let items = results.map { departure in
            var displayed = departure
            if departure.transportMode == .bus, let number = numbers[departure.id] {
                displayed.lineName = BusLineName.withFullNumber(number, in: departure.lineName)
            }
            let reference = showDetail && departure.transportMode != .walk
                ? IDOSConnectionReference(serviceID: departure.id)?.compact : nil
            return DeparturesOutput.Item(departure: displayed, detailReference: reference)
        }
        return try format.renderDepartures(
            DeparturesOutput(request: request, departures: items, verbose: verbose),
            localization: localization
        )
    }

    /// Searches station timetables using the selected urban-transit line, direction, and service date.
    private func stationTimetablesOutput(
        for arguments: [String],
        localization: Localization
    ) async throws -> String {
        try requireCapability(.stationTimetables)
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(
            allowedFlags: Self.stationTimetableFlags,
            allowedValueOptions: Self.stationTimetableValueOptions
        )
        let format = try options.outputFormat(for: "station-timetables")
        let typeFilter = try placeTypeFilter(in: options)
        let aliasDatabase = try aliasFile.loadWithSelections()
        guard let line = options.value(for: "--line", short: "-L")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !line.isEmpty,
            let from = options.value(for: "--from", short: "-f")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !from.isEmpty,
            let to = options.value(for: "--to", short: "-t")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !to.isEmpty
        else {
            throw CommandError.usage(.usageStationTimetables)
        }

        let fromPlace = resolvePlace(from, in: aliasDatabase)
        let toPlace = resolvePlace(to, in: aliasDatabase)
        let timetable = try resolveTimetable(
            explicitValue: options.value(for: "--timetable", short: "-T"),
            aliases: [fromPlace.alias, toPlace.alias].compactMap(\.self)
        )
        let municipality = try dataSource.resolveStationTimetableMunicipality(
            options.value(for: "--municipality", short: "-u"),
            timetable: timetable
        )
        let origin = try await stationTimetableStopName(
            fromPlace.station, argument: .from, timetable: timetable, line: line, municipality: municipality,
            typeFilter: fromPlace.alias == nil ? typeFilter : nil
        )
        let direction = try await stationTimetableStopName(
            toPlace.station, argument: .to, timetable: timetable, line: line, municipality: municipality,
            typeFilter: toPlace.alias == nil ? typeFilter : nil
        )
        let date = options.value(for: "--date", short: "-d")
        let request = TransitStationTimetableRequest(
            timetable: timetable,
            municipality: municipality,
            line: line,
            from: origin,
            to: direction,
            date: date,
            serviceDate: CLITransitRequestFormatting.serviceDate(from: date),
            wholeWeek: options.contains("--whole-week", short: "-w")
        )
        let stationTimetable = try await dataSource.findStationTimetable(
            request: request,
            language: localization.language.idosLanguage
        )
        return try format.renderStationTimetable(
            StationTimetableOutput(request: request, stationTimetable: stationTimetable),
            display: boardOptions(options),
            localization: localization
        )
    }

    private func timetablesOutput(for arguments: [String], localization: Localization) throws -> String {
        try requireCapability(.timetables)
        let options = CommandOptions(arguments)
        try options.rejectUnknownOptions(allowedFlags: Self.displayFlags, allowedValueOptions: Self.formatOptions)
        let format = try options.outputFormat(for: "timetables")
        return try format.renderTimetables(
            TimetablesOutput(timetables: dataSource.timetables),
            display: DisplayOptions(options, supportsDetail: dataSource.descriptor.supports(.connections)),
            localization: localization
        )
    }

    private func shorthandOutput(for arguments: [String], localization: Localization) async throws -> String? {
        let options = CommandOptions(arguments)
        let positional = positionalValues(in: options)
        // A detail token can contain hyphens. Recognize it before splitting a route or looking up a station.
        if positional.count == 1, let input = positional.first,
           options.firstOption(named: ["--from", "-f", "--to", "-t"]) == nil,
           let baseURL = connectionDetailBaseURL,
           input.contains(":"), try aliasFile.loadWithSelections().alias(named: input) == nil,
           let reference = try dataSource.connectionReference(input, baseURL: baseURL),
           input.contains("://") || dataSource.timetables.contains(where: { $0.identifier == reference.timetable }) {
            return try await detailOutput(for: arguments, localization: localization)
        }

        if try await isConnectionShorthand(options) {
            return try await connectionsOutput(for: arguments, localization: localization)
        }

        if positional.count == 1 {
            return try await stationBoardOutput(for: arguments, command: .departures, localization: localization)
        }

        return nil
    }

    private func aliasesOutput(for arguments: [String], localization: Localization) async throws -> String {
        guard let action = arguments.first else {
            throw CommandError.usage(.usageAliases)
        }

        let actionArguments = Array(arguments.dropFirst())
        let options = CommandOptions(actionArguments)

        switch action {
        case "list":
            try options.rejectUnknownOptions(allowedFlags: Self.displayFlags, allowedValueOptions: Self.formatOptions)
            let format = try options.outputFormat(for: "aliases")
            return try format.renderStopAliases(
                StopAliasesOutput(
                    aliases: aliasFile.loadWithSelections().aliases,
                    path: aliasFile.fileURL.path
                ),
                display: boardOptions(options), localization: localization
            )

        case "add":
            try options.rejectUnknownOptions(allowedFlags: Self.displayFlags, allowedValueOptions: Self.aliasAddValueOptions)
            let format = try options.outputFormat(for: "aliases")
            let typeFilter = try placeTypeFilter(in: options)
            let positional = options.positional(valueOptions: Self.aliasAddValueOptions)
            let station = (options.value(for: "--station", short: "-s") ?? positional.dropFirst().joined(separator: " "))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let name = positional.first, !name.isEmpty,
                  !station.isEmpty,
                  let timetableValue = options.value(for: "--timetable", short: "-T"), !timetableValue.isEmpty
            else {
                throw CommandError.usage(.usageAliasesAdd)
            }

            let timetable = try dataSource.resolveTimetableArgument(timetableValue)
            let selection = try await placeSelection(
                for: ResolvedPlace(station: station), argument: .aliasStation, timetable: timetable, typeFilter: typeFilter
            )
            var database = try aliasFile.loadWithSelections()
            let action = database.alias(named: name) == nil ? "added" : "updated"
            let alias = StopAlias(name: name, station: selection?.text ?? station, timetable: timetable)
            try database.upsert(alias, stationSelection: selection)
            try aliasFile.saveWithSelections(database)

            return try format.renderStopAliasMutation(
                StopAliasMutationOutput(
                    action: action,
                    alias: alias,
                    path: aliasFile.fileURL.path
                ),
                display: boardOptions(options), localization: localization
            )

        case "remove":
            try options.rejectUnknownOptions(allowedValueOptions: Self.formatOptions)
            let format = try options.outputFormat(for: "aliases")

            guard let name = options.positional.first, !name.isEmpty else {
                throw CommandError.usage(.usageAliasesRemove)
            }

            var database = try aliasFile.loadWithSelections()
            let alias = try database.remove(name: name)
            try aliasFile.saveWithSelections(database)

            return try format.renderStopAliasMutation(
                StopAliasMutationOutput(
                    action: "removed",
                    alias: alias,
                    path: aliasFile.fileURL.path
                ),
                localization: localization
            )

        case "path":
            try options.rejectUnknownOptions(allowedValueOptions: Self.formatOptions)
            let format = try options.outputFormat(for: "aliases")
            return try format.renderStopAliasPath(
                StopAliasPathOutput(path: aliasFile.fileURL.path),
                localization: localization
            )

        default:
            throw CommandError.usage(.usageAliases)
        }
    }

    private func resolvePlace(_ value: String, in database: CLIStopAliasDatabase) -> ResolvedPlace {
        guard let alias = database.alias(named: value) else {
            return ResolvedPlace(station: value)
        }

        return ResolvedPlace(station: alias.station, alias: alias, stationSelection: database.stationSelection(for: alias))
    }

    private func placeTypeFilter(in options: CommandOptions) throws -> IDOSPlaceTypeFilter? {
        let option = Self.placeTypeOption
        guard options.firstOption(named: [option]) != nil else { return nil }
        let allowed = TransitConnectionFilterOperation.allCases.flatMap { operation in
            IDOSPlaceType.allCases.map { "\(operation.rawValue):\($0.rawValue)" }
        }
        guard let filter = try options.nameFilter(for: option, allowedValues: allowed) else { return nil }
        guard dataSource.descriptor.id == .idos else {
            throw CommandError.unsupportedPlaceTypeFilter(dataSource.descriptor.displayName)
        }
        let types = try filter.names.map { name in
            guard let type = IDOSPlaceType(rawValue: name.lowercased()) ?? IDOSPlaceType(label: name) else {
                throw CommandError.invalidOptionValue(
                    name: option, value: "\(filter.operation.rawValue):\(name)", allowed: allowed
                )
            }
            return type
        }
        return IDOSPlaceTypeFilter(operation: filter.operation, types: Set(types))
    }

    private func placeSelection(
        for place: ResolvedPlace, argument: PlaceArgument, timetable: TransitTimetable,
        typeFilter: IDOSPlaceTypeFilter?
    ) async throws -> TransitPlaceSelection? {
        if let selection = place.stationSelection {
            return try checkedPlaceSelection(selection, argument: argument, timetable: timetable)
        }
        guard place.alias == nil else { return nil }
        if place.station.contains(CLIPlaceSelection.marker) {
            guard let selection = CLIPlaceSelection.parse(place.station) else {
                throw CommandError.invalidPlaceSelection(argument.flag)
            }
            return try checkedPlaceSelection(selection, argument: argument, timetable: timetable)
        }

        // IDOS resolves plain search terms. Check ambiguity locally when saving a reusable alias.
        let allowsFreeText = timetable.dataSourceID == .idos && argument != .aliasStation && typeFilter == nil
        if allowsFreeText, IDOSQualifiedPlace(place.station) == nil { return nil }

        let capability: TransitDataSourceCapability = argument.stationOnly ? .stationSearch : .placeSuggestions
        guard dataSource.descriptor.supports(capability) else {
            if typeFilter != nil { throw CommandError.unsupportedPlaceTypeFilter(dataSource.descriptor.displayName) }
            return nil
        }
        let lookup = try await placeSuggestions(
            for: place.station, timetable: timetable, limit: 8, stationsOnly: argument.stationOnly, typeFilter: typeFilter
        )
        // A literal name can end in a word such as “stanice” without qualifying the place.
        if allowsFreeText, lookup.qualifier == nil { return nil }
        let matches = bestPlaceMatches(lookup.suggestions, for: lookup.qualifier?.name ?? place.station)
        try requireUnambiguousPlace(place.station, argument: argument, timetable: timetable, matches: matches)
        guard lookup.qualifier != nil || typeFilter != nil else { return nil }
        guard let candidate = matches.first else {
            throw noMatchingPlaceType(for: place.station, qualifier: lookup.qualifier, argument: argument, typeFilter: typeFilter)
        }
        guard let selection = CLIPlaceSelection.selection(for: candidate, timetable: timetable) else {
            throw CommandError.placeChoiceUnavailable
        }
        return selection
    }

    private func stationTimetableStopName(
        _ value: String,
        argument: PlaceArgument,
        timetable: TransitTimetable,
        line: String,
        municipality: TransitStationTimetableMunicipality?,
        typeFilter: IDOSPlaceTypeFilter?
    ) async throws -> String {
        guard timetable.dataSourceID == .idos, typeFilter != nil || IDOSQualifiedPlace(value) != nil else { return value }
        let lookup = try await placeSuggestions(
            for: value, timetable: timetable, limit: 8, lineStops: true, typeFilter: typeFilter
        ) { query, count in
            try await dataSource.searchStationTimetableStops(
                prefix: query, line: line, limit: count, timetable: timetable, municipality: municipality
            )
        }
        guard lookup.qualifier != nil || typeFilter != nil else { return value }
        let matches = bestPlaceMatches(lookup.suggestions, for: lookup.qualifier?.name ?? value)
        try requireUnambiguousPlace(value, argument: argument, timetable: timetable, matches: matches, offersExactSelection: false)
        guard let stop = matches.first else {
            throw noMatchingPlaceType(for: value, qualifier: lookup.qualifier, argument: argument, typeFilter: typeFilter)
        }
        return stop.selectedText ?? stop.text
    }

    private func noMatchingPlaceType(
        for value: String, qualifier: IDOSQualifiedPlace?, argument: PlaceArgument, typeFilter: IDOSPlaceTypeFilter?
    ) -> CommandError {
        if typeFilter == nil, let qualifier { return .placeTypeNotFound(qualifier.name, qualifier.kind) }
        return .placeTypeFilterNoMatches(argument.flag, value)
    }

    private func checkedPlaceSelection(
        _ selection: TransitPlaceSelection, argument: PlaceArgument, timetable: TransitTimetable
    ) throws -> TransitPlaceSelection {
        guard let identifier = selection.timetableIdentifier else {
            throw CommandError.invalidPlaceSelection(argument.flag)
        }
        guard selection.dataSourceID == timetable.dataSourceID, identifier == timetable.identifier else {
            throw CommandError.placeSelectionContext(argument.flag, selection.dataSourceID.rawValue, identifier)
        }
        return selection
    }

    /// Searches the provider's station and stop catalog directly when a station is required.
    private func placeSuggestions(
        for value: String, timetable: TransitTimetable, limit: Int, stationsOnly: Bool, typeFilter: IDOSPlaceTypeFilter?
    ) async throws -> (suggestions: [TransitSuggestion], qualifier: IDOSQualifiedPlace?) {
        try await placeSuggestions(for: value, timetable: timetable, limit: limit, typeFilter: typeFilter) { query, count in
            if stationsOnly {
                return try await dataSource.searchStations(prefix: query, limit: count, timetable: timetable)
            }
            return try await dataSource.suggest(prefix: query, limit: count, timetable: timetable)
        }
    }

    /// Gives a literal result priority and applies a type qualifier before the caller's output limit.
    private func placeSuggestions(
        for value: String,
        timetable: TransitTimetable,
        limit: Int,
        lineStops: Bool = false,
        typeFilter: IDOSPlaceTypeFilter?,
        lookup: (String, Int) async throws -> [TransitSuggestion]
    ) async throws -> (suggestions: [TransitSuggestion], qualifier: IDOSQualifiedPlace?) {
        let qualifier = timetable.dataSourceID == .idos ? IDOSQualifiedPlace(value) : nil
        let lookupLimit = qualifier != nil || typeFilter != nil ? max(limit, 18) : limit
        let original = try await lookup(value, lookupLimit)
        guard let qualifier, !original.contains(where: { suggestion($0, matches: value) }) else {
            return (typeFilter?.apply(to: original, lineStops: lineStops) ?? original, nil)
        }
        let candidates = try await lookup(qualifier.name, lookupLimit)
        let filtered = typeFilter?.apply(to: candidates, lineStops: lineStops) ?? candidates
        // The line endpoint returns only stops and labels both rail and urban stops as “Station”.
        if lineStops, qualifier.kind == .station || qualifier.kind == .stop {
            return (filtered, qualifier)
        }
        let matches = filtered.filter { IDOSPlaceType(suggestion: $0) == qualifier.kind }
        return (matches, qualifier)
    }

    private func bestPlaceMatches(_ suggestions: [TransitSuggestion], for value: String) -> [TransitSuggestion] {
        let candidates = uniqueSuggestions(suggestions)
        let exactMatches = candidates.filter { suggestion($0, matches: value) }
        return exactMatches.isEmpty ? candidates : exactMatches
    }

    private func requireUnambiguousPlace(
        _ value: String, argument: PlaceArgument, timetable: TransitTimetable, matches: [TransitSuggestion],
        offersExactSelection: Bool = true
    ) throws {
        guard matches.count <= 1 else {
            throw CommandError.ambiguousPlace(PlaceAmbiguity(
                input: value, timetable: timetable, argument: argument, candidates: matches,
                offersExactSelection: offersExactSelection
            ))
        }
    }

    /// Enforces the provider's advertised product contract before a command starts provider-specific work.
    private func requireCapability(_ capability: TransitDataSourceCapability) throws {
        guard dataSource.descriptor.supports(capability) else {
            throw TransitDataSourceError.unsupported(capability, source: dataSource.descriptor)
        }
    }

    /// Rejects every supplied journey control that the provider or selected timetable cannot honor.
    private func requireConnectionOptions(
        in options: CommandOptions,
        timetable: TransitTimetable
    ) throws {
        for option in TransitConnectionOption.allCases {
            guard let commandLineOption = options.firstOption(named: option.connectionCommandNames) else {
                continue
            }
            guard dataSource.descriptor.supports(option) else {
                throw CommandError.unsupportedConnectionOption(
                    commandLineOption,
                    providerName: dataSource.descriptor.displayName,
                    providerID: dataSource.descriptor.id.rawValue
                )
            }
            guard dataSource.supportsConnectionOption(option, for: timetable) else {
                throw CommandError.unsupportedConnectionOptionForTimetable(
                    commandLineOption,
                    timetableName: timetable.displayName,
                    timetableIdentifier: timetable.identifier
                )
            }
        }
    }

    private func resolveTimetable(explicitValue: String?, aliases: [StopAlias]) throws -> TransitTimetable {
        let explicitTimetable = try explicitValue.map(dataSource.resolveTimetableArgument)
        let resolvedAliases = try aliases.map { alias in
            guard alias.timetable.dataSourceID == dataSource.descriptor.id else {
                throw TransitDataSourceError.valueBelongsToDifferentSource(
                    expected: dataSource.descriptor.id,
                    actual: alias.timetable.dataSourceID
                )
            }
            // Resolve persisted stable identity through the active catalog so a renamed display label does not
            // create a false conflict or leak a stale timetable value into the provider.
            return (alias: alias, timetable: try dataSource.resolveTimetable(alias.timetable.identifier))
        }

        if let explicitTimetable {
            if let conflictingAlias = resolvedAliases.first(where: {
                $0.timetable.dataSourceID != explicitTimetable.dataSourceID ||
                    $0.timetable.identifier != explicitTimetable.identifier
            }) {
                throw CommandError.aliasTimetableMismatch(
                    alias: conflictingAlias.alias.name,
                    aliasTimetable: conflictingAlias.timetable,
                    requestedTimetable: explicitTimetable
                )
            }

            return explicitTimetable
        }

        guard let first = resolvedAliases.first?.timetable else {
            return try dataSource.resolveTimetable(nil)
        }

        if let conflicting = resolvedAliases.first(where: {
            $0.timetable.dataSourceID != first.dataSourceID ||
                $0.timetable.identifier != first.identifier
        }) {
            throw CommandError.conflictingAliasTimetables(first, conflicting.timetable)
        }

        return first
    }

    /// A catalog timetable can precede one station for a station board or two places for connections.
    /// Custom IDOS slugs require -T so that ordinary place names stay intact.
    private func journeyInput(in options: CommandOptions, placeCount: Int) throws -> (timetable: String?, places: [String]) {
        let positional = positionalValues(in: options)
        let explicit = options.value(for: "--timetable", short: "-T")
        guard positional.count == placeCount + 1, explicit == nil,
              options.firstOption(named: ["--from", "-f", "--to", "-t", "--station", "-s"]) == nil,
              !positional.contains(where: { $0.contains("→") || $0.contains("->") })
        else { return (explicit, positional) }

        let timetable: TransitTimetable
        do {
            timetable = try dataSource.resolveTimetableArgument(positional[0])
        } catch let error as CommandError {
            // A shared shortcut or prefix must offer the same choices as -T.
            throw error
        } catch {
            return (explicit, positional)
        }
        guard dataSource.timetables.contains(where: { $0.identifier == timetable.identifier }) else {
            return (explicit, positional)
        }
        return (timetable.identifier, Array(positional.dropFirst()))
    }

    private func connectionEndpoints(from: String?, to: String?, positional: [String]) throws -> ConnectionEndpoints {
        let from = from?.trimmingCharacters(in: .whitespacesAndNewlines)
        let to = to?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let from, !from.isEmpty, let to, !to.isEmpty {
            return ConnectionEndpoints(from: from, to: to)
        }

        if from?.isEmpty == false || to?.isEmpty == false {
            throw CommandError.usage(.usageConnections)
        }

        if positional.count == 2 {
            return ConnectionEndpoints(from: positional[0], to: positional[1])
        }

        let expression = positional.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expression.isEmpty, let endpoints = parseConnectionExpression(expression) else {
            throw CommandError.usage(.usageConnections)
        }

        return endpoints
    }

    private func departureStation(in options: CommandOptions, positional: [String]) -> String? {
        if let station = options.value(for: "--station", short: "-s")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !station.isEmpty
        {
            return station
        }

        if let station = options.value(for: "--from", short: "-f")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !station.isEmpty
        {
            return station
        }

        return positional.count == 1 ? positional[0] : nil
    }

    private func isConnectionShorthand(_ options: CommandOptions) async throws -> Bool {
        let from = options.value(for: "--from", short: "-f")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let to = options.value(for: "--to", short: "-t")?.trimmingCharacters(in: .whitespacesAndNewlines)

        if from?.isEmpty == false || to?.isEmpty == false {
            return true
        }

        let positional = try journeyInput(in: options, placeCount: 2).places
        if positional.count == 2 {
            return true
        }

        let expression = positional.joined(separator: " ")
        guard parseConnectionExpression(expression) != nil else { return false }
        // Only a lone hyphenated argument can mean either a station or a route.
        guard positional.count == 1, !expression.contains("→"), !expression.contains("->"),
              dataSource.descriptor.id == .idos, dataSource.descriptor.supports(.stationSearch),
              dataSource.descriptor.supports(.departures),
              options.firstOption(named: Self.connectionFlags.subtracting(Self.departureFlags)) == nil,
              options.firstOption(named: Self.connectionOptionValueOptions) == nil
        else { return true }
        // Validate the filter before the shorthand check contacts IDOS.
        _ = try placeTypeFilter(in: options)
        if try aliasFile.loadWithSelections().alias(named: expression) != nil { return false }
        let timetable = try options.timetable(dataSource: dataSource)
        let name = IDOSQualifiedPlace(expression)?.name ?? expression
        let stations = try await dataSource.searchStations(prefix: name, limit: 18, timetable: timetable)
        return !stations.contains { suggestion($0, matches: name) }
    }

    private func positionalValues(in options: CommandOptions) -> [String] {
        positionalValues(options.positional(valueOptions: Set([
            "--from", "-f", "--to", "-t", "--via", "-V", "--station", "-s", "--timetable", "-T",
            "--date", "-d", "--time", "-m", "--max-transfers", "-X", "--min-transfer-time", "-M",
            "--format", "-o", "--limit", "-l", Self.placeTypeOption,
        ]).union(Self.connectionOptionValueOptions)))
    }

    private func positionalValues(_ values: [String]) -> [String] {
        values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func parseConnectionExpression(_ expression: String) -> ConnectionEndpoints? {
        for delimiter in ["->", "→"] {
            if let endpoints = splitConnectionExpression(expression, delimiter: delimiter, useLastMatch: false) {
                return endpoints
            }
        }

        return splitConnectionExpression(expression, delimiter: "-", useLastMatch: true)
    }

    private func splitConnectionExpression(_ expression: String, delimiter: String, useLastMatch: Bool) -> ConnectionEndpoints? {
        let range = useLastMatch ? expression.range(of: delimiter, options: .backwards) : expression.range(of: delimiter)
        guard let range else {
            return nil
        }

        let from = String(expression[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let to = String(expression[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !from.isEmpty, !to.isEmpty else {
            return nil
        }

        return ConnectionEndpoints(from: from, to: to)
    }

}

private enum CommandError: Error {
    case invalidLanguage(String)
    case missingLanguage(String)
    case unknownSource(String, String)
    case missingSource(String, String)
    case sourceRequired(String)
    case unsupportedConnectionOption(String, providerName: String, providerID: String)
    case unsupportedConnectionOptionForTimetable(
        String,
        timetableName: String,
        timetableIdentifier: String
    )
    case invalidOutputFormat(String)
    case invalidNonNegativeInteger(name: String, value: String)
    case invalidIntegerMinimum(name: String, value: String, minimum: Int)
    case invalidOptionValue(name: String, value: String, allowed: [String])
    case conflictingOptions(String, String)
    case ambiguousTimetable(String, [TransitTimetable])
    case aliasTimetableMismatch(alias: String, aliasTimetable: TransitTimetable, requestedTimetable: TransitTimetable)
    case conflictingAliasTimetables(TransitTimetable, TransitTimetable)
    case calendarImportUnavailable
    case connectionDetailsUnavailable(String)
    case delayHistoryUnavailable(String)
    case invalidConnectionReference
    case invalidDetailReference
    case serviceReferenceRequired
    case invalidCalendarDate(String)
    case timetableInReference
    case unresolvedConnectionReference
    case unknownCommand(String, usage: String)
    case unknownOption(String)
    case missingOptionValue(String)
    case unsupportedOutputFormat(format: String, command: String)
    case ambiguousPlace(PlaceAmbiguity)
    case placeTypeNotFound(String, IDOSPlaceType)
    case placeTypeFilterNoMatches(String, String)
    case unsupportedPlaceTypeFilter(String)
    case placeChoiceUnavailable
    case invalidPlaceSelection(String)
    case placeSelectionContext(String, String, String)
    case usage(LocalizationKey)

    func message(localization: Localization) -> String {
        switch self {
        case .invalidLanguage(let value):
            return localization.text(.invalidLanguage, value)
        case .missingLanguage(let option):
            return localization.text(.missingLanguage, option)
        case .unknownSource(let value, let available):
            return localization.text(.unknownSource, value, available)
        case .missingSource(let option, let available):
            return localization.text(.missingSource, option, available)
        case .sourceRequired(let available):
            return localization.text(.sourceRequired, available)
        case .unsupportedConnectionOption(let option, let providerName, let providerID):
            return localization.text(.unsupportedConnectionOption, option, providerName, providerID)
        case .unsupportedConnectionOptionForTimetable(
            let option,
            let timetableName,
            let timetableIdentifier
        ):
            return localization.text(
                .unsupportedConnectionOptionForTimetable,
                option,
                timetableName,
                timetableIdentifier
            )
        case .invalidOutputFormat(let value):
            return localization.text(.invalidOutputFormat, value)
        case .invalidNonNegativeInteger(let name, let value):
            return localization.text(.invalidNonNegativeInteger, name, value)
        case .invalidIntegerMinimum(let name, let value, let minimum):
            return localization.text(.invalidIntegerMinimum, name, value, String(minimum))
        case .invalidOptionValue(let name, let value, let allowed):
            return localization.text(.invalidOptionValue, name, value, allowed.joined(separator: ", "))
        case .conflictingOptions(let first, let second):
            return localization.text(.conflictingOptions, first, second)
        case .ambiguousTimetable(let value, let matches):
            let choices = matches.map { timetable in
                let shortcuts = IDOSTimetableShortcuts.byIdentifier[timetable.identifier] ?? []
                let unique = shortcuts.filter { IDOSTimetableShortcuts.identifiers(for: $0).count == 1 }
                let names = (unique + [timetable.identifier]).joined(separator: ", ")
                return "  \(names) — \(localization.timetableName(timetable))"
            }
            return ([localization.text(.ambiguousTimetable, value)] + choices).joined(separator: "\n")
        case .aliasTimetableMismatch(let alias, let aliasTimetable, let requestedTimetable):
            return localization.text(
                .aliasTimetableMismatch,
                alias,
                localization.timetableName(aliasTimetable),
                localization.timetableName(requestedTimetable)
            )
        case .conflictingAliasTimetables(let first, let second):
            return localization.text(
                .conflictingAliasTimetables,
                localization.timetableName(first),
                localization.timetableName(second)
            )
        case .calendarImportUnavailable:
            return localization.text(.calendarImportUnavailable)
        case .connectionDetailsUnavailable(let source):
            return localization.text(.connectionDetailsUnavailable, source)
        case .delayHistoryUnavailable(let source):
            return localization.text(.delayHistoryUnavailable, source)
        case .serviceReferenceRequired:
            return localization.text(.serviceReferenceRequired)
        case .invalidCalendarDate(let value):
            return localization.text(.invalidCalendarDate, value)
        case .invalidDetailReference:
            return localization.text(.invalidDetailReference)
        case .timetableInReference:
            return localization.text(.timetableInReference)
        case .invalidConnectionReference:
            return localization.text(.invalidConnectionReference)
        case .unresolvedConnectionReference:
            return localization.text(.unresolvedConnectionReference)
        case .unknownCommand(let value, _):
            return localization.text(.unknownCommand, value, localization.text(.appHelpHint))
        case .unknownOption(let value):
            return localization.text(.unknownOption, value)
        case .missingOptionValue(let option):
            return localization.text(.missingOptionValue, option)
        case .unsupportedOutputFormat(let format, let command):
            return localization.text(.unsupportedOutputFormat, format, command)
        case .ambiguousPlace(let ambiguity):
            return ambiguity.message(localization: localization)
        case .placeTypeNotFound(let name, let kind):
            return localization.text(.placeTypeNotFound, name, localization.text(kind.label))
        case .placeTypeFilterNoMatches(let flag, let value):
            return localization.text(.placeTypeFilterNoMatches, flag, value)
        case .unsupportedPlaceTypeFilter(let source):
            return localization.text(.unsupportedPlaceTypeFilter, source)
        case .placeChoiceUnavailable:
            return localization.text(.placeChoiceUnavailable)
        case .invalidPlaceSelection(let flag):
            return localization.text(.invalidPlaceSelection, flag)
        case .placeSelectionContext(let flag, let source, let timetable):
            return localization.text(.placeSelectionContext, flag, source, timetable)
        case .usage(let key):
            return localization.text(.usageLine, localization.text(key))
        }
    }
}

private enum OutputFormat: String {
    case text
    case markdown
    case html
    case json
    case ics

    static let defaultFormat = Self.text

    static func resolve(_ value: String?) throws -> OutputFormat {
        guard let value, !value.isEmpty else {
            return defaultFormat
        }

        switch value.lowercased() {
        case "text", "plain":
            return .text
        case "markdown", "md":
            return .markdown
        case "html", "htm":
            return .html
        case "json":
            return .json
        case "ics", "ical", "calendar":
            return .ics
        default:
            throw CommandError.invalidOutputFormat(value)
        }
    }

    static func requested(in arguments: [String]) -> OutputFormat {
        let options = CommandOptions(arguments)
        return (try? resolve(options.value(for: "--format", short: "-o"))) ?? .text
    }

    func renderError(_ message: String, localization: Localization) -> String {
        let label = localization.text(.errorLabel)
        switch self {
        case .text, .ics:
            return "❌ \(label): \(message)"
        case .markdown:
            let lines = message.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let first = lines.first else {
                return "> ❌ \(label)"
            }

            return (["> ❌ \(label): \(Markdown.escape(first))"] + lines.dropFirst().map { "> \(Markdown.escape($0))" })
                .joined(separator: "\n")
        case .html:
            return HTML.document(
                title: label,
                localization: localization,
                body: "<h1>❌ \(HTML.escape(label))</h1>\n<p class=\"error\">\(HTML.text(message))</p>"
            )
        case .json:
            return (try? JSON.write(ErrorOutput(error: message))) ?? #"{"error":"\#(message)"}"#
        }
    }

    func renderSuggestions(
        _ output: SuggestedPlacesOutput, stationsOnly: Bool, display: DisplayOptions, localization: Localization
    ) throws -> String {
        let icon = stationsOnly ? "🚏" : "🔎"
        let title = localization.text(stationsOnly ? .stations : .suggestedPlaces)
        let emptyMessage = localization.text(stationsOnly ? .noStations : .noSuggestedPlaces)
        let placeLabel = localization.text(stationsOnly ? .station : .place)
        func extra(_ suggestion: TransitSuggestion) -> String {
            var notes: [String] = []
            let name = suggestion.selectedText ?? suggestion.text
            if display.verbose {
                if name != suggestion.text { notes.append("📍 " + name) }
                if let x = suggestion.coorX, let y = suggestion.coorY {
                    let coordinates = localization.language == .czech
                        ? "\(x) · \(y)".replacingOccurrences(of: ".", with: ",")
                        : "\(x) · \(y)"
                    notes.append("🌐 \(localization.text(.coordinates)): \(coordinates)")
                }
                if let id = suggestion.identifier, !id.isEmpty {
                    // IDOS joins the parts of an exact selection with a non-printing separator.
                    let parts = id.components(separatedBy: .controlCharacters).filter { !$0.isEmpty }
                    notes.append("🆔 ID: " + parts.joined(separator: " / "))
                }
            }
            let kind = IDOSPlaceType(suggestion: suggestion)
            var commands: [String] = []
            if display.detail, stationsOnly || kind == .station || kind == .stop {
                let station = CLIPlaceSelection.value(for: suggestion, timetable: output.timetable) ?? name
                commands = boardCommands(station: station, timetable: output.timetable)
            }
            return extraLines(notes, commands: commands, localization: localization)
        }
        switch self {
        case .text:
            guard !output.suggestions.isEmpty else {
                return "\(icon) \(emptyMessage)"
            }

            return (["\(icon) \(title) (\(localization.timetableName(output.timetable))):"] + output.suggestions.enumerated().map { index, suggestion in
                let detail = suggestionDetails(suggestion, localization: localization).joined(separator: ", ")
                return "\(index + 1). \(suggestion.text)\(detail.isEmpty ? "" : " - \(detail)")" + extra(suggestion)
            }).joined(separator: "\n\n")
        case .markdown:
            guard !output.suggestions.isEmpty else {
                return "## \(icon) \(title)\n\n\(emptyMessage)"
            }

            let rows = output.suggestions.enumerated().map { index, suggestion in
                let detail = suggestionDetails(suggestion, localization: localization).joined(separator: ", ")
                return "| \(index + 1) | \(Markdown.escape(suggestion.text)) | \(Markdown.escape(detail))\(extra(suggestion)) |"
            }.joined(separator: "\n")

            return """
            ## \(icon) \(title)

            \(localization.text(.timetable)): **\(Markdown.escape(localization.timetableName(output.timetable)))**

            | # | \(placeLabel) | \(localization.text(.details)) |
            | ---: | --- | --- |
            \(rows)
            """
        case .html:
            let content: String
            if output.suggestions.isEmpty {
                content = "<p>\(HTML.escape(emptyMessage))</p>"
            } else {
                let rows = output.suggestions.enumerated().map { index, suggestion in
                    [
                        HTML.escape(String(index + 1)),
                        HTML.escape(suggestion.text),
                        HTML.escape(suggestionDetails(suggestion, localization: localization).joined(separator: ", ")) + extra(suggestion),
                    ]
                }
                content = HTML.table(
                    headers: ["#", placeLabel, localization.text(.details)],
                    rows: rows
                )
            }
            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>\(icon) \(HTML.escape(title))</h1>
                \(HTML.definitionList([(
                    label: localization.text(.timetable),
                    value: localization.timetableName(output.timetable)
                )]))
                \(content)
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "suggest")
        }
    }

    func renderConnections(_ output: ConnectionsOutput, localization: Localization) throws -> String {
        let title = localization.text(.connections)
        switch self {
        case .text:
            guard !output.connections.isEmpty else {
                return "🔎 \(localization.text(.idosNoConnections))"
            }

            let rows = output.items.enumerated().map { index, item in
                item.summaryLine(
                    number: index + 1, includeDetails: output.verbose, localization: localization
                )
            }

            return """
            🧭 \(title) \(routeDescription(output.request, localization: localization)) (\(localization.timetableName(output.request.timetable))):

            \(rows.joined(separator: "\n\n"))
            """
        case .markdown:
            guard !output.connections.isEmpty else {
                return """
                ## 🧭 \(title)

                **\(localization.text(.from)):** \(Markdown.escape(output.request.from))
                **\(localization.text(.to)):** \(Markdown.escape(output.request.to))
                \(markdownViaLine(output.request, localization: localization))
                **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(output.request.timetable)))

                \(localization.text(.noConnections))
                """
            }

            let sections = output.items.enumerated().map { index, item in
                let connection = item.connection
                let legs = item.legs.map { row in
                    let leg = row.service
                    let lineName = Markdown.lineName(leg, usesColor: localization.usesColor)
                        + serviceLink(row, prefix: "<br>", localization: localization)
                    if output.verbose {
                        return "| \(lineName) | \(Markdown.escape(leg.fromStation)) | \(Markdown.escape(leg.fromTariffZone ?? "")) | \(Markdown.escape(leg.fromPlatform ?? "")) | \(localization.markdownEmphasis(leg.departureTime)) | \(Markdown.escape(leg.toStation)) | \(Markdown.escape(leg.toTariffZone ?? "")) | \(Markdown.escape(leg.toPlatform ?? "")) | \(localization.markdownEmphasis(leg.arrivalTime)) | \(Markdown.escape(leg.carrier ?? "")) | \(Markdown.escape(localization.delayStatus(leg.delay) ?? "")) |"
                    }

                    return "| \(lineName) | \(Markdown.escape(leg.fromStation)) | \(localization.markdownEmphasis(leg.departureTime)) | \(Markdown.escape(leg.toStation)) | \(localization.markdownEmphasis(leg.arrivalTime)) |"
                }.joined(separator: "\n")
                let tableHeader = output.verbose ? """
                | \(localization.text(.line)) | \(localization.text(.from)) | 🗺️ \(localization.text(.fromTariffZone)) | \(localization.text(.fromPlatform)) | \(localization.text(.departure)) | \(localization.text(.to)) | 🗺️ \(localization.text(.toTariffZone)) | \(localization.text(.toPlatform)) | \(localization.text(.arrival)) | 🏢 \(localization.text(.carrier)) | ⏱️ \(localization.text(.delay)) |
                | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
                """ : """
                | \(localization.text(.line)) | \(localization.text(.from)) | \(localization.text(.departure)) | \(localization.text(.to)) | \(localization.text(.arrival)) |
                | --- | --- | --- | --- | --- |
                """
                let heading = connection.heading(emphasizeTime: localization.markdownEmphasis, escape: Markdown.escape)
                let detail = item.detailReference.map {
                    referenceCommand($0, localization: localization) + "\n\n"
                } ?? ""

                return """
                ### \(index + 1). \(heading)\(item.labelSuffix(includeDetails: output.verbose, localization: localization))

                \(detail)\(tableHeader)
                \(legs)
                """
            }.joined(separator: "\n\n")

            return """
            ## 🧭 \(title)

            **\(localization.text(.from)):** \(Markdown.escape(output.request.from))
            **\(localization.text(.to)):** \(Markdown.escape(output.request.to))
            \(markdownViaLine(output.request, localization: localization))
            **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(output.request.timetable)))

            \(sections)
            """
        case .html:
            let requestDetails = [
                (label: localization.text(.from), value: output.request.from),
                (label: localization.text(.to), value: output.request.to),
            ] + (output.request.via.isEmpty ? [] : [
                (label: localization.text(.via), value: output.request.via.joined(separator: ", ")),
            ]) + [
                (
                    label: localization.text(.timetable),
                    value: localization.timetableName(output.request.timetable)
                ),
            ]

            let content: String
            if output.connections.isEmpty {
                content = "<p>\(HTML.escape(localization.text(.noConnections)))</p>"
            } else {
                content = output.items.enumerated().map { index, item in
                    let connection = item.connection
                    let badges = item.labels(includeDetails: output.verbose, localization: localization)
                    let badgeSuffix = badges.isEmpty
                        ? ""
                        : " — <span class=\"badges\">\(HTML.escape(badges.joined(separator: " · ")))</span>"
                    let summary = connection.heading(emphasizeTime: localization.htmlEmphasis, escape: HTML.escape)
                    let heading = "<h2>\(index + 1). \(summary)\(badgeSuffix)</h2>"
                    let detail = item.detailReference.map {
                        referenceCommand($0, localization: localization) + "\n"
                    } ?? ""
                    let rows = item.legs.map { row in
                        let leg = row.service
                        let lineName = HTML.lineName(leg, usesColor: localization.usesColor)
                            + serviceLink(row, prefix: "<br>", localization: localization)
                        if output.verbose {
                            return [
                                lineName,
                                HTML.escape(leg.fromStation),
                                HTML.escape(leg.fromTariffZone ?? ""),
                                HTML.escape(leg.fromPlatform ?? ""),
                                localization.htmlEmphasis(leg.departureTime),
                                HTML.escape(leg.toStation),
                                HTML.escape(leg.toTariffZone ?? ""),
                                HTML.escape(leg.toPlatform ?? ""),
                                localization.htmlEmphasis(leg.arrivalTime),
                                HTML.escape(leg.carrier ?? ""),
                                HTML.escape(localization.delayStatus(leg.delay) ?? ""),
                            ]
                        }

                        return [
                            lineName,
                            HTML.escape(leg.fromStation),
                            localization.htmlEmphasis(leg.departureTime),
                            HTML.escape(leg.toStation),
                            localization.htmlEmphasis(leg.arrivalTime),
                        ]
                    }
                    let headers = output.verbose
                        ? [
                            localization.text(.line),
                            localization.text(.from), "🗺️ " + localization.text(.fromTariffZone),
                            localization.text(.fromPlatform), localization.text(.departure),
                            localization.text(.to), "🗺️ " + localization.text(.toTariffZone),
                            localization.text(.toPlatform), localization.text(.arrival),
                            "🏢 " + localization.text(.carrier), "⏱️ " + localization.text(.delay),
                        ]
                        : [
                            localization.text(.line), localization.text(.from),
                            localization.text(.departure), localization.text(.to),
                            localization.text(.arrival),
                        ]
                    return "<section>\n\(heading)\n\(detail)\(HTML.table(headers: headers, rows: rows))\n</section>"
                }.joined(separator: "\n")
            }

            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>🧭 \(HTML.escape(title))</h1>
                \(HTML.definitionList(requestDetails))
                \(content)
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "connections renderer")
        }
    }

    func serviceLink(_ item: ConnectionLegOutput, prefix: String, localization: Localization) -> String {
        guard let reference = item.detailReference else { return "" }
        return prefix + referenceCommand(reference, localization: localization, inline: true)
    }

    /// Compact IDOS references can be passed to the shell as a single argument.
    func referenceCommand(
        _ reference: String, command: String = "detail", date: TransitDate? = nil,
        localization: Localization, inline: Bool = false
    ) -> String {
        let day = date.map { String(format: " -d %d.%d.%04d", $0.day, $0.month, $0.year) } ?? ""
        return followUp("\(command) \(reference)\(day)", localization: localization, inline: inline)
    }

    /// Keep a follow-up command on its own line, with no icon or prompt to remove before pasting.
    private func followUp(_ arguments: String, localization: Localization, inline: Bool = true) -> String {
        var line = "\(localization.executableName) \(arguments)"
        if localization.isPlain { line += " --plain" }
        switch self {
        case .text:
            return localization.usesColor ? Terminal.cyan(line) : line
        case .markdown:
            let code = HTML.code(line).replacingOccurrences(of: "|", with: "&#124;")
            return localization.usesColor ? "<span style=\"color: #007c91\">\(code)</span>" : code
        case .html:
            let attributes = localization.usesColor ? " class=\"detail-reference\"" : ""
            let tag = inline ? "span" : "p"
            return "<\(tag)\(attributes)>\(HTML.code(line))</\(tag)>"
        case .json, .ics:
            return ""
        }
    }

    /// One renderer for extra rows in terminal output and inside Markdown and HTML cells.
    private func extraLines(
        _ notes: [String] = [], commands: [String] = [], localization: Localization
    ) -> String {
        let lines = notes.map { note in
            switch self {
            case .markdown: return Markdown.detailText(note)
            case .html: return HTML.escape(note)
            default: return note
            }
        } + commands.map { followUp($0, localization: localization) }
        return lines.map { (self == .text ? "\n   " : "<br>") + $0 }.joined()
    }

    private func boardCommands(
        station: String, timetable: TransitTimetable, date: TransitDate? = nil
    ) -> [String] {
        guard let value = shellArgument(station), let options = timetable.commandOptions else { return [] }
        let day = date.map { String(format: " -d %d.%d.%04d", $0.day, $0.month, $0.year) } ?? ""
        let separator = station.hasPrefix("-") ? "=" : " "
        return ["departures", "arrivals"].map { "\($0) \(options) -s\(separator)\(value)\(day)" }
    }

    func renderCalendar(
        _ calendar: ServiceCalendar, reference: String?, verbose: Bool, localization: Localization
    ) throws -> String {
        func dayCommand(_ date: TransitDate) -> String? {
            guard let reference else { return nil }
            return referenceCommand(reference, command: "calendar", date: date, localization: localization, inline: true)
        }
        let title = "📅 \(localization.text(.operatingCalendar)) · \(calendar.name)"
        let subtitle = verbose
            ? [localization.timetableName(calendar.timetable), calendar.route].compactMap { $0 }.joined(separator: " · ")
            : nil
        // A preformatted block keeps weekday columns aligned while allowing bold dates in Markdown.
        var preformatted: String {
            let body = calendar.display(
                localization: localization, verbose: verbose, emphasize: localization.htmlEmphasis, dayCommand: dayCommand
            )
            return "<pre>\(body)</pre>"
        }
        switch self {
        case .text:
            let heading = [title, subtitle].compactMap { $0 }.joined(separator: "\n")
            let text = calendar.display(
                localization: localization, verbose: verbose, emphasize: localization.terminalEmphasis, dayCommand: dayCommand
            ) { status, value in
                localization.usesColor ? Terminal.calendarStatus(status, value) : value
            }
            return "\(heading)\n\n\(text)"
        case .markdown:
            let heading = ["## " + Markdown.detailText(title), subtitle.map(Markdown.detailText)]
                .compactMap { $0 }.joined(separator: "\n")
            return "\(heading)\n\n\(preformatted)"
        case .html:
            let heading = ["<h1>\(HTML.escape(title))</h1>", subtitle.map { "<p>\(HTML.escape($0))</p>" }]
                .compactMap { $0 }.joined(separator: "\n")
            return HTML.document(
                title: title, localization: localization,
                body: "\(heading)\n\(preformatted)"
            )
        case .json:
            return try JSON.write(calendar)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: rawValue, command: "calendar")
        }
    }

    func renderDelayHistory(_ output: DelayHistoryOutput, display: DisplayOptions, localization: Localization) throws -> String {
        let timetable = localization.timetableName(output.timetable)
        let title = "⏱️ \(localization.text(.delayHistory)) (\(timetable))"
        let headers = [localization.text(.date), localization.text(.departure), localization.text(.arrival)]
        let link = display.detail ? referenceCommand(output.reference, localization: localization) : nil
        let noHistory = localization.text(.noDelayHistory)
        let sections = output.legs.map { leg -> String in
            var heading = localization.text(.delayHistoryLeg, String(leg.number))
            let message = leg.status == .failed ? localization.text(.delayHistoryFailed) : noHistory
            let rows = leg.history.map { history in
                heading += " · \(history.departureStop) → \(history.arrivalStop)"
                if display.verbose {
                    let departures = history.days.compactMap(\.departureDelay)
                    let arrivals = history.days.compactMap(\.arrivalDelay)
                    func maximum(_ values: [Int]) -> String {
                        values.max().map { "\($0) min" } ?? "—"
                    }
                    heading += " · ⏱️ " + localization.text(
                        .delayMaximum, maximum(departures), maximum(arrivals)
                    )
                }
                return history.days.map { day in
                    [localization.historyDate(day.date), day.departureDelay.map { "\($0) min" } ?? "—", day.arrivalDelay.map { "\($0) min" } ?? "—"]
                }
            }

            switch self {
            case .text:
                let body = rows.map { rows in
                    let table = [headers] + rows
                    let widths = headers.indices.map { index in table.map { $0[index].count }.max() ?? 0 }
                    return table.map { row in
                        row.enumerated().map { index, cell in
                            index == row.count - 1 ? cell : cell + String(repeating: " ", count: widths[index] - cell.count)
                        }.joined(separator: "  ")
                    }.joined(separator: "\n")
                } ?? message
                return "\(heading)\n\n\(body)"
            case .markdown:
                let body = rows.map { rows in
                    ([headers, Array(repeating: "---", count: headers.count)] + rows).map { row in
                        "| \(row.map(Markdown.detailText).joined(separator: " | ")) |"
                    }.joined(separator: "\n")
                } ?? Markdown.detailText(message)
                return "### \(Markdown.detailText(heading))\n\n\(body)"
            case .html:
                let body = rows.map { HTML.table(headers: headers, rows: $0.map { $0.map(HTML.escape) }) }
                    ?? "<p>\(HTML.escape(message))</p>"
                return "<h2>\(HTML.escape(heading))</h2>\n\(body)"
            case .json, .ics:
                return ""
            }
        }

        switch self {
        case .text:
            return ([title, link].compactMap { $0 } + (sections.isEmpty ? [noHistory] : sections)).joined(separator: "\n\n")
        case .markdown:
            let heading = "## \(Markdown.detailText(title))"
            return ([heading, link].compactMap { $0 } + (sections.isEmpty ? [Markdown.detailText(noHistory)] : sections)).joined(separator: "\n\n")
        case .html:
            let body = (["<h1>\(HTML.escape(title))</h1>", link].compactMap { $0 } + (sections.isEmpty
                ? ["<p>\(HTML.escape(noHistory))</p>"] : sections)).joined(separator: "\n")
            return HTML.document(title: title, localization: localization, body: body)
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "ics", command: "delay-history")
        }
    }

    func renderConnectionDetail(
        _ detail: ConnectionDetailOutput, showHistory: Bool, verbose: Bool, localization: Localization
    ) throws -> String {
        let history = showHistory ? referenceCommand(detail.id, command: "delay-history", localization: localization) : ""
        let sections = detail.sections(verbose: verbose, localization: localization)
        let timetable = localization.timetableName(detail.timetable)
        let title = "\(localization.text(.connectionDetail)) (\(timetable))"
        let availability = verbose ? detail.availabilityNote(localization: localization) : nil

        switch self {
        case .text:
            let summary = detail.itineraryBlocks(
                format: self, localization: localization, emphasizeTime: localization.terminalEmphasis, escape: { $0 },
                lineName: { leg in
                    localization.usesColor ? leg.displayName : Terminal.lineName(leg.name, mode: leg.transportMode)
                }, stopIndent: "  ", verbose: verbose
            ).map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
            let content = sections.map { section in
                let indent = section.heading == nil ? "" : "  "
                let groups = section.groups.flatMap { group in
                    let rowIndent = group.heading == nil ? indent : indent + "  "
                    let rows = group.rows.map { row in
                        let links = row.note.links.map { link in
                            let label = row.note.leadingLink == link ? "" : "\(link.label): "
                            return "\(rowIndent)  \(label)\(link.url.absoluteString)"
                        }
                        return (["\(rowIndent)\(row.symbol) \(localization.providerNote(row.note.text))"] + links).joined(separator: "\n")
                    }
                    return group.heading.map { [indent + $0] + rows } ?? rows
                }
                return ([section.heading].compactMap(\.self) + groups).joined(separator: "\n")
            }.joined(separator: "\n\n")
            return ["🔎 \(title)", history, summary, availability ?? "", content]
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        case .markdown:
            let summary = detail.itineraryBlocks(
                format: self, localization: localization, emphasizeTime: localization.markdownEmphasis, escape: Markdown.escape,
                lineName: { Markdown.lineName($0, usesColor: localization.usesColor) }, verbose: verbose
            ).map { $0.joined(separator: "  \n") }.joined(separator: "\n\n")
            let content = sections.map { section in
                let groups = section.groups.map { group in
                    let rows = group.rows.map { row in
                        "\(row.symbol) \(HTML.detailNote(row.note) { Markdown.detailText(localization.providerNote($0)) })"
                    }
                    let heading = group.heading.map { ["**\(Markdown.detailText($0))**"] } ?? []
                    return (heading + rows).joined(separator: "  \n")
                }
                let heading = section.heading.map { "### \($0)\n\n" } ?? ""
                return heading + groups.joined(separator: "\n\n")
            }.joined(separator: "\n\n")
            return ["## 🔎 \(Markdown.escape(title))", history, summary, availability.map(Markdown.escape) ?? "", content]
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        case .html:
            let summary = detail.itineraryBlocks(
                format: self, localization: localization, emphasizeTime: localization.htmlEmphasis, escape: HTML.escape,
                lineName: { HTML.lineName($0, usesColor: localization.usesColor) }, verbose: verbose
            ).map { "<p>\($0.joined(separator: "<br>\n"))</p>" }
            let content = sections.map { section in
                let groups = section.groups.map { group in
                    let rows = group.rows.map { row in
                        let note = HTML.detailNote(row.note) { HTML.escape(localization.providerNote($0)) }
                        return "<p>\(row.symbol) \(note)</p>"
                    }
                    let heading = group.heading.map { ["<h3>\(HTML.escape($0))</h3>"] } ?? []
                    return (heading + rows).joined(separator: "\n")
                }
                let heading = section.heading.map { "<h2>\(HTML.escape($0))</h2>\n" } ?? ""
                return heading + groups.joined(separator: "\n")
            }
            let availabilityParagraphs = availability.map { ["<p>\(HTML.escape($0))</p>"] } ?? []
            return HTML.document(
                title: title,
                localization: localization,
                body: (["<h1>🔎 \(HTML.escape(title))</h1>", history].filter { !$0.isEmpty } + summary + availabilityParagraphs + content)
                    .joined(separator: "\n")
            )
        case .json:
            return try JSON.write(detail)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "detail")
        }
    }

    func renderServiceDetail(
        _ output: ServiceDetailOutput, verbose: Bool, showDetail: Bool,
        calendarCommand: String?, localization: Localization
    ) throws -> String {
        let service = output.service
        let distances = service.stops.map { localization.serviceDistance($0.distance, verbose: verbose) }
        let label = localization.text(.serviceIdentifier)
        let detailCommand = showDetail ? output.detailReference.map { referenceCommand($0, localization: localization) } : nil
        let visibleNotes = service.serviceInformation.filter { verbose || $0.category != .carrier }
        let groups = TransitServiceInformation.groups(in: visibleNotes)
        let lastRule = visibleNotes.lastIndex { $0.category == .operatingCalendar }
        let zoneHeader = "🗺️ \(localization.text(.tariffZone))"
        switch self {
        case .text:
            // The pin occupies two terminal columns, in addition to the space before it.
            let pin = localization.usesEmoji ? " 📍" : ""
            let pinWidth = localization.usesEmoji ? 3 : 0
            let markerWidth = String(service.stops.count).count + 1 + pinWidth
            let distanceWidth = distances.map(\.count).max() ?? 0
            let columnWidth = max(markerWidth, distanceWidth)
            let indent = String(repeating: " ", count: columnWidth + 1)
            let stops = service.stops.enumerated().map { index, stop in
                var details: [String] = []
                if verbose, let tariffZone = stop.tariffZone {
                    details.append("🗺️ " + localization.text(.tariffZoneInline, tariffZone))
                }
                if let platformTrack = stop.platformTrack {
                    details.append(localization.platformTrack(platformTrack))
                } else if let platform = stop.platform, let track = stop.track {
                    details.append(localization.platformAndTrack(platform: platform, track: track))
                } else {
                    if let platform = stop.platform {
                        details.append(localization.text(.platformInline, platform))
                    }
                    if let track = stop.track {
                        details.append(localization.text(.trackInline, track))
                    }
                }
                let distance = distances[index]
                let number = "\(index + 1)."
                let padding = String(repeating: " ", count: columnWidth - number.count - pinWidth)
                var heading = stop.heading(marker: number + pin + padding, emphasizeTime: localization.terminalEmphasis, escape: { $0 })
                if verbose {
                    details += stop.notes.map(ServiceStopNote.render)
                } else {
                    if let zone = stop.tariffZone, !zone.isEmpty { heading += " " + zone }
                    for note in stop.notes {
                        if localization.usesEmoji, let symbol = ServiceStopNote.emoji(for: note) {
                            heading += " " + symbol
                        } else if !note.isEmpty {
                            details.append(note)
                        }
                    }
                }

                guard !details.isEmpty else { return distance.isEmpty ? heading : "\(heading)\n\(distance)" }
                let prefix = distance.padding(toLength: columnWidth + 1, withPad: " ", startingAt: 0)
                return heading + "\n" + prefix + details.joined(separator: "\n" + indent)
            }.joined(separator: "\n\n")
            let date = service.date.map { "\n   📅 \(localization.text(.date)): \(localization.providerDateLabel($0))" } ?? ""
            let identifier = output.detailReference == nil ? "🆔 \(label): \(service.id)" : detailCommand
            let identity = identifier.map { "\n   " + $0 } ?? ""
            let notes = groups.flatMap { group in
                group.indices.map { index in
                    let indent = index == group.startIndex ? "   " : "      "
                    let line = indent + localization.providerNote(group[index].displayText)
                    if index == lastRule, let calendarCommand {
                        return line + "\n      " + calendarCommand
                    }
                    return line
                }
            }
            let information = groups.isEmpty ? "" : """


            ℹ️ \(localization.text(.information)):

            \(notes.joined(separator: "\n"))
            """
            let name = localization.usesColor
                ? service.displayName
                : Terminal.lineName(service.name, mode: service.transportMode)

            return """
            \(name) · \(localization.text(.service)) (\(localization.timetableName(service.timetable)))\(identity)\(date)

            🛤️ \(localization.text(.route)):

            \(stops)\(information)
            """
        case .markdown:
            let rows = service.stops.enumerated().map { index, stop in
                let notes = stop.notes
                    .map { Markdown.escape(ServiceStopNote.render($0)) }
                    .joined(separator: "<br>")
                return "| \(index + 1) | \(Markdown.escape(stop.name)) | \(localization.markdownEmphasis(stop.arrivalTime ?? "")) | \(localization.markdownEmphasis(stop.departureTime ?? "")) | \(Markdown.escape(stop.tariffZone ?? "")) | \(Markdown.escape(stop.platform ?? "")) | \(Markdown.escape(stop.track ?? "")) | \(Markdown.escape(stop.platformTrack ?? "")) | \(Markdown.escape(distances[index])) | \(notes) |"
            }.joined(separator: "\n")
            let date = service.date.map { "📅 **\(localization.text(.date)):** \(Markdown.escape(localization.providerDateLabel($0)))\n" } ?? ""
            let identifier = output.detailReference == nil ? "🆔 **\(label):** `\(Markdown.escape(service.id))`" : detailCommand
            let identity = identifier.map { $0 + "\n" } ?? ""
            let notes = groups.flatMap { group in
                group.indices.map { index in
                    let bullet = index == group.startIndex ? "- " : "  - "
                    let line = bullet + Markdown.escape(localization.providerNote(group[index].displayText))
                    if index == lastRule, let calendarCommand { return line + "<br>" + calendarCommand }
                    return line
                }
            }
            let information = groups.isEmpty ? "" : """


            ### ℹ️ \(localization.text(.information))

            \(notes.joined(separator: "\n"))
            """

            return """
            ## \(Markdown.serviceName(service, usesColor: localization.usesColor)) · \(localization.text(.service))

            \(identity)\(date)🗂️ **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(service.timetable)))

            ### 🛤️ \(localization.text(.route))

            | # | \(localization.text(.station)) | \(localization.text(.arrival)) | \(localization.text(.departure)) | \(zoneHeader) | \(localization.text(.platform)) | \(localization.text(.track)) | \(localization.text(.platformTrack)) | \(localization.text(.distance)) | \(localization.text(.notes)) |
            | ---: | --- | --- | --- | --- | --- | --- | --- | --- | --- |
            \(rows)\(information)
            """
        case .html:
            var details: [(label: String, value: String)] = []
            if output.detailReference == nil { details.append((label: label, value: service.id)) }
            if let date = service.date {
                details.append((label: localization.text(.date), value: localization.providerDateLabel(date)))
            }
            details.append((
                label: localization.text(.timetable),
                value: localization.timetableName(service.timetable)
            ))
            let rows = service.stops.enumerated().map { index, stop in
                [
                    HTML.escape(String(index + 1)),
                    HTML.escape(stop.name),
                    localization.htmlEmphasis(stop.arrivalTime ?? ""),
                    localization.htmlEmphasis(stop.departureTime ?? ""),
                    HTML.escape(stop.tariffZone ?? ""),
                    HTML.escape(stop.platform ?? ""),
                    HTML.escape(stop.track ?? ""),
                    HTML.escape(stop.platformTrack ?? ""),
                    HTML.escape(distances[index]),
                    stop.notes.map { HTML.escape(ServiceStopNote.render($0)) }.joined(separator: "<br>"),
                ]
            }
            let notes = groups.map { group in
                var heading = HTML.escape(localization.providerNote(group[group.startIndex].displayText))
                if group.startIndex == lastRule, let calendarCommand { heading += "<br>" + calendarCommand }
                let children = group.dropFirst().map {
                    "<li>\(HTML.escape(localization.providerNote($0.displayText)))</li>"
                }
                let nested = children.isEmpty ? "" : "<ul>\(children.joined(separator: "\n"))</ul>"
                return "<li>\(heading)\(nested)</li>"
            }
            let information = groups.isEmpty ? "" : """
            <h2>ℹ️ \(HTML.escape(localization.text(.information)))</h2>
            <ul>
            \(notes.joined(separator: "\n"))
            </ul>
            """
            return HTML.document(
                title: "\(service.name) · \(localization.text(.service))",
                localization: localization,
                body: """
                <h1>\(HTML.serviceName(service, usesColor: localization.usesColor)) · \(HTML.escape(localization.text(.service)))</h1>
                \(detailCommand ?? "")\(HTML.definitionList(details))
                <h2>🛤️ \(HTML.escape(localization.text(.route)))</h2>
                \(HTML.table(
                    headers: [
                        "#", localization.text(.station), localization.text(.arrival),
                        localization.text(.departure), zoneHeader,
                        localization.text(.platform), localization.text(.track),
                        localization.text(.platformTrack), localization.text(.distance),
                        localization.text(.notes),
                    ],
                    rows: rows
                ))
                \(information)
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "detail")
        }
    }

    func renderCalendarImport(_ output: CalendarImportOutput, localization: Localization) throws -> String {
        switch self {
        case .text, .ics:
            return "📅 \(localization.text(.calendarOpened, output.path))"
        case .markdown:
            return """
            ## 📅 \(localization.text(.calendarImport))

            **\(localization.text(.file)):** `\(Markdown.escape(output.path))`
            """
        case .html:
            let title = localization.text(.calendarImport)
            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>📅 \(HTML.escape(title))</h1>
                <dl>
                  <dt>\(HTML.escape(localization.text(.file)))</dt>
                  <dd>\(HTML.code(output.path))</dd>
                </dl>
                """
            )
        case .json:
            return try JSON.write(output)
        }
    }

    func renderDepartures(_ output: DeparturesOutput, localization: Localization) throws -> String {
        let title = localization.text(output.request.isArrival ? .arrivals : .departures)
        let stationName = output.departures.first?.departure.stationName ?? output.request.station

        switch self {
        case .text:
            guard !output.departures.isEmpty else {
                return "🔎 \(localization.text(output.request.isArrival ? .idosNoArrivals : .idosNoDepartures))"
            }

            let rows = output.departures.enumerated().map { index, item in
                departureSummaryLine(
                    item,
                    number: index + 1,
                    includeDetails: output.verbose,
                    localization: localization
                )
            }

            return """
            🚏 \(title) \(stationName) (\(localization.timetableName(output.request.timetable))):

            \(rows.joined(separator: "\n\n"))
            """
        case .markdown:
            guard !output.departures.isEmpty else {
                return """
                ## 🚏 \(title)

                **\(localization.text(.station)):** \(Markdown.escape(output.request.station))
                **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(output.request.timetable)))

                \(localization.text(output.request.isArrival ? .noArrivals : .noDepartures))
                """
            }

            return """
            ## 🚏 \(title)

            **\(localization.text(.station)):** \(Markdown.escape(stationName))
            **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(output.request.timetable)))

            \(stationBoardTable(output, localization: localization))
            """
        case .html:
            let content: String
            if output.departures.isEmpty {
                content = "<p>\(HTML.escape(localization.text(output.request.isArrival ? .noArrivals : .noDepartures)))</p>"
            } else {
                content = stationBoardTable(output, localization: localization)
            }
            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>🚏 \(HTML.escape(title))</h1>
                \(HTML.definitionList([
                    (label: localization.text(.station), value: stationName),
                    (
                        label: localization.text(.timetable),
                        value: localization.timetableName(output.request.timetable)
                    ),
                ]))
                \(content)
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "departures")
        }
    }

    /// Renders the complete route and every hourly departure marker returned by IDOS Station Timetables.
    func renderStationTimetable(
        _ output: StationTimetableOutput, display: DisplayOptions,
        localization: Localization
    ) throws -> String {
        let result = output.stationTimetable
        let station = result.stops.first(where: \.isSelected)?.name ?? result.fromStop
        let commands = display.detail
            ? boardCommands(station: station, timetable: result.timetable, date: output.request.serviceDate) : []
        let info = display.verbose ? ["🚏 " + localization.text(.stopCount, String(result.stops.count))] : []
        let extra = extraLines(info, commands: commands, localization: localization)
        func scheduleLabel(_ schedule: TransitStationTimetableSchedule) -> String {
            let label = localization.providerDateLabel(schedule.label)
            guard display.verbose else { return label }
            let count = schedule.hours.reduce(0) { $0 + $1.departures.count }
            return label + " (" + localization.text(.departureCount, String(count)) + ")"
        }
        let lineName = [result.transportMode?.emoji, result.lineName]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let municipality = result.municipality ?? output.request.municipality
        let timetableContext = [
            localization.timetableName(result.timetable),
            municipality?.name,
        ].compactMap(\.self).joined(separator: " · ")

        switch self {
        case .text:
            let routeRows = result.stops.enumerated().map { index, stop in
                var details: [String] = []
                if let minuteOffset = stop.minuteOffset {
                    details.append(localization.text(.minutesInline, String(minuteOffset)))
                }
                if let tariffZone = stop.tariffZone, !tariffZone.isEmpty {
                    details.append("🗺️ " + localization.text(.tariffZoneInline, tariffZone))
                }
                if let platform = stop.platform, !platform.isEmpty {
                    details.append(localization.text(.stationTimetablePlatformInline, platform))
                }
                if stop.isSelected {
                    details.append(localization.text(.selected))
                }
                details.append(contentsOf: stop.notes.map(localization.providerNote))
                let suffix = details.isEmpty ? "" : " · \(details.joined(separator: " · "))"
                return "\(index + 1). \(stop.isSelected ? "📍" : "🚏") \(stop.name)\(suffix)"
            }.joined(separator: "\n\n")
            let schedules = result.schedules.map { schedule in
                let hours = schedule.hours.map { hour in
                    let departures = hour.departures.isEmpty ? "—" : hour.departures.joined(separator: " ")
                    return "   \(localization.terminalEmphasis(hour.hour)): \(departures)"
                }.joined(separator: "\n")
                return "🕒 \(scheduleLabel(schedule)):\n\n\(hours)"
            }.joined(separator: "\n\n")
            let lockout = result.isLockout
                ? "\n🚧 \(localization.text(.lockoutTimetable))"
                : ""
            let explanations = result.explanations.isEmpty ? "" : """


            ❓ \(localization.text(.explanations)):

            \(result.explanations.map { "   • \(localization.providerNote($0))" }.joined(separator: "\n"))
            """
            let notes = result.notes.isEmpty ? "" : """


            ℹ️ \(localization.text(.notes)):

            \(result.notes.map { "   • \(localization.providerNote($0))" }.joined(separator: "\n"))
            """

            return """
            🗓️ \(localization.text(.stationTimetable)) \(lineName) · \(result.fromStop) → \(result.toStop) (\(timetableContext)):\(lockout)\(extra)

            🛤️ \(localization.text(.route)):

            \(routeRows)

            \(schedules)\(explanations)\(notes)
            """
        case .markdown:
            let routeRows = result.stops.enumerated().map { index, stop in
                let notes = stop.notes.map { Markdown.escape(localization.providerNote($0)) }.joined(separator: "<br>")
                return "| \(index + 1) | \(Markdown.escape(stop.name)) | \(stop.minuteOffset.map(String.init) ?? "—") | \(Markdown.escape(stop.tariffZone ?? "")) | \(Markdown.escape(stop.platform ?? "")) | \(localization.text(stop.isSelected ? .yes : .no)) | \(notes) |"
            }.joined(separator: "\n")
            let schedules = result.schedules.map { schedule in
                let rows = schedule.hours.map { hour in
                    "| \(localization.markdownEmphasis(hour.hour)) | \(Markdown.escape(hour.departures.isEmpty ? "—" : hour.departures.joined(separator: " "))) |"
                }.joined(separator: "\n")
                return """
                ### 🕒 \(Markdown.escape(scheduleLabel(schedule)))

                | \(localization.text(.hour)) | \(localization.text(.departures)) |
                | ---: | --- |
                \(rows)
                """
            }.joined(separator: "\n\n")
            let lockout = result.isLockout
                ? "\n\n> 🚧 **\(localization.text(.lockoutTimetable))**"
                : ""
            let explanations = result.explanations.isEmpty ? "" : """


            ### ❓ \(localization.text(.explanations))

            \(result.explanations.map { "- \(Markdown.escape(localization.providerNote($0)))" }.joined(separator: "\n"))
            """
            let notes = result.notes.isEmpty ? "" : """


            ### ℹ️ \(localization.text(.notes))

            \(result.notes.map { "- \(Markdown.escape(localization.providerNote($0)))" }.joined(separator: "\n"))
            """
            let municipalityLine = municipality.map {
                "\n**\(localization.text(.municipality)):** \(Markdown.escape($0.name))"
            } ?? ""

            return """
            ## 🗓️ \(localization.text(.stationTimetable))

            **\(localization.text(.line)):** \(Markdown.escape(lineName))
            **\(localization.text(.from)):** \(Markdown.escape(result.fromStop))
            **\(localization.text(.to)):** \(Markdown.escape(result.toStop))
            **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(result.timetable)))\(municipalityLine)\(lockout)\(extra)

            ### 🛤️ \(localization.text(.route))

            | # | \(localization.text(.station)) | \(localization.text(.minutes)) | 🗺️ \(localization.text(.tariffZone)) | \(localization.text(.stationTimetablePlatform)) | \(localization.text(.selected)) | \(localization.text(.notes)) |
            | ---: | --- | ---: | --- | --- | --- | --- |
            \(routeRows)

            \(schedules)\(explanations)\(notes)
            """
        case .html:
            var details = [
                (label: localization.text(.line), value: lineName),
                (label: localization.text(.from), value: result.fromStop),
                (label: localization.text(.to), value: result.toStop),
                (
                    label: localization.text(.timetable),
                    value: localization.timetableName(result.timetable)
                ),
            ]
            if let municipality {
                details.append((label: localization.text(.municipality), value: municipality.name))
            }
            let routeRows = result.stops.enumerated().map { index, stop in
                [
                    HTML.escape(String(index + 1)),
                    HTML.escape(stop.name),
                    HTML.escape(stop.minuteOffset.map(String.init) ?? "—"),
                    HTML.escape(stop.tariffZone ?? ""),
                    HTML.escape(stop.platform ?? ""),
                    HTML.escape(localization.text(stop.isSelected ? .yes : .no)),
                    stop.notes.map { HTML.escape(localization.providerNote($0)) }.joined(separator: "<br>"),
                ]
            }
            let schedules = result.schedules.map { schedule in
                let rows = schedule.hours.map { hour in
                    [
                        localization.htmlEmphasis(hour.hour),
                        HTML.escape(hour.departures.isEmpty ? "—" : hour.departures.joined(separator: " ")),
                    ]
                }
                return """
                <h2>🕒 \(HTML.escape(scheduleLabel(schedule)))</h2>
                \(HTML.table(
                    headers: [localization.text(.hour), localization.text(.departures)],
                    rows: rows
                ))
                """
            }.joined(separator: "\n")
            let lockout = result.isLockout
                ? "<p class=\"warning\">🚧 <strong>\(HTML.escape(localization.text(.lockoutTimetable)))</strong></p>"
                : ""
            let explanations = result.explanations.isEmpty ? "" : """
            <h2>❓ \(HTML.escape(localization.text(.explanations)))</h2>
            <ul>
            \(result.explanations.map { "<li>\(HTML.escape(localization.providerNote($0)))</li>" }.joined(separator: "\n"))
            </ul>
            """
            let notes = result.notes.isEmpty ? "" : """
            <h2>ℹ️ \(HTML.escape(localization.text(.notes)))</h2>
            <ul>
            \(result.notes.map { "<li>\(HTML.escape(localization.providerNote($0)))</li>" }.joined(separator: "\n"))
            </ul>
            """
            return HTML.document(
                title: localization.text(.stationTimetable),
                localization: localization,
                body: """
                <h1>🗓️ \(HTML.escape(localization.text(.stationTimetable)))</h1>
                \(HTML.definitionList(details))
                \(lockout)\(extra)
                <h2>🛤️ \(HTML.escape(localization.text(.route)))</h2>
                \(HTML.table(
                    headers: [
                        "#", localization.text(.station), localization.text(.minutes),
                        "🗺️ " + localization.text(.tariffZone), localization.text(.stationTimetablePlatform),
                        localization.text(.selected), localization.text(.notes),
                    ],
                    rows: routeRows
                ))
                \(schedules)
                \(explanations)
                \(notes)
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "station-timetables")
        }
    }

    func renderTimetables(_ output: TimetablesOutput, display: DisplayOptions, localization: Localization) throws -> String {
        let title = localization.text(.timetables)
        let count = display.verbose ? " (\(output.timetables.count))" : ""
        let heading = (localization.isPlain ? title : "🗂️ \(title)") + count
        func extra(_ timetable: TransitTimetable) -> String {
            var notes: [String] = []
            if display.verbose {
                let towns = TransitStationTimetableMunicipality.available(for: timetable).map(\.name)
                if !towns.isEmpty {
                    notes.append("📍 " + localization.text(.municipalities) + ": " + towns.joined(separator: ", "))
                }
            }
            let commands = display.detail ? timetable.commandOptions.map { ["connections --help " + $0] } ?? [] : []
            return extraLines(notes, commands: commands, localization: localization)
        }
        switch self {
        case .text:
            let rows = output.timetables.map { timetable in
                "  \(timetable.listedSpellings) – \(localization.timetableName(timetable))" + extra(timetable)
            }

            return """
            \(heading):

            \(rows.joined(separator: "\n"))

            \(localization.text(.customTimetableHint))
            """
        case .markdown:
            let rows = output.timetables.map { timetable in
                "| \(Markdown.escape(timetable.listedSpellings)) | \(Markdown.escape(localization.timetableName(timetable)))\(extra(timetable)) |"
            }.joined(separator: "\n")

            return """
            ## \(heading)

            | \(localization.text(.timetableSpellings)) | \(localization.text(.name)) |
            | --- | --- |
            \(rows)

            \(localization.text(.customTimetableHint).replacingOccurrences(of: "--timetable", with: "`--timetable`"))
            """
        case .html:
            let rows = output.timetables.map { timetable in
                [
                    HTML.code(timetable.listedSpellings),
                    HTML.escape(localization.timetableName(timetable)) + extra(timetable),
                ]
            }
            let hint = HTML.escape(localization.text(.customTimetableHint))
                .replacingOccurrences(of: "--timetable", with: HTML.code("--timetable"))
            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>\(HTML.escape(heading))</h1>
                \(HTML.table(
                    headers: [localization.text(.timetableSpellings), localization.text(.name)],
                    rows: rows
                ))
                <p>\(hint)</p>
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "timetables")
        }
    }

    private func aliasDetails(_ alias: StopAlias, display: DisplayOptions, localization: Localization) -> String {
        let notes = display.verbose ? ["🗂️ \(localization.text(.timetable)): \(alias.timetable.listedSpellings)"] : []
        let commands = display.detail ? boardCommands(station: alias.name, timetable: alias.timetable) : []
        return extraLines(notes, commands: commands, localization: localization)
    }

    func renderStopAliases(_ output: StopAliasesOutput, display: DisplayOptions, localization: Localization) throws -> String {
        let title = localization.text(.stopAliases)
        func extra(_ alias: StopAlias) -> String {
            aliasDetails(alias, display: display, localization: localization)
        }
        switch self {
        case .text:
            guard !output.aliases.isEmpty else {
                return "🌰 \(localization.text(.noStopAliases))\n\(localization.text(.database)): \(output.path)"
            }

            let rows = output.aliases.map { alias in
                "  \(alias.name) → \(alias.station) (\(localization.timetableName(alias.timetable)))" + extra(alias)
            }

            return """
            🌰 \(title):

            \(rows.joined(separator: "\n"))

            \(localization.text(.database)): \(output.path)
            """
        case .markdown:
            guard !output.aliases.isEmpty else {
                return """
                ## 🌰 \(title)

                \(localization.text(.noStopAliases))

                \(localization.text(.database)): `\(Markdown.escape(output.path))`
                """
            }

            let rows = output.aliases.map { alias in
                "| \(Markdown.escape(alias.name)) | \(Markdown.escape(alias.station))\(extra(alias)) | \(Markdown.escape(localization.timetableName(alias.timetable))) | \(Markdown.escape(alias.timetable.slug)) |"
            }.joined(separator: "\n")

            return """
            ## 🌰 \(title)

            | \(localization.text(.alias)) | \(localization.text(.station)) | \(localization.text(.timetable)) | \(localization.text(.slug)) |
            | --- | --- | --- | --- |
            \(rows)

            \(localization.text(.database)): `\(Markdown.escape(output.path))`
            """
        case .html:
            let content: String
            if output.aliases.isEmpty {
                content = "<p>\(HTML.escape(localization.text(.noStopAliases)))</p>"
            } else {
                let rows = output.aliases.map { alias in
                    [
                        HTML.code(alias.name),
                        HTML.escape(alias.station) + extra(alias),
                        HTML.escape(localization.timetableName(alias.timetable)),
                        HTML.code(alias.timetable.slug),
                    ]
                }
                content = HTML.table(
                    headers: [
                        localization.text(.alias), localization.text(.station),
                        localization.text(.timetable), localization.text(.slug),
                    ],
                    rows: rows
                )
            }
            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>🌰 \(HTML.escape(title))</h1>
                \(content)
                <p><strong>\(HTML.escape(localization.text(.database))):</strong> \(HTML.code(output.path))</p>
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "aliases")
        }
    }

    func renderStopAliasMutation(_ output: StopAliasMutationOutput, display: DisplayOptions? = nil, localization: Localization) throws -> String {
        let action = localizedAliasAction(output.action, localization: localization)
        let extra = display.map { aliasDetails(output.alias, display: $0, localization: localization) } ?? ""
        switch self {
        case .text:
            return "🌰 \(localization.text(.aliasMutation, action)): \(output.alias.name) → \(output.alias.station) (\(localization.timetableName(output.alias.timetable)))" + extra
        case .markdown:
            return """
            ## 🌰 \(localization.text(.stopAliasMutation, action.capitalized))

            **\(localization.text(.alias)):** \(Markdown.escape(output.alias.name))
            **\(localization.text(.station)):** \(Markdown.escape(output.alias.station))\(extra)
            **\(localization.text(.timetable)):** \(Markdown.escape(localization.timetableName(output.alias.timetable)))
            **\(localization.text(.database)):** `\(Markdown.escape(output.path))`
            """
        case .html:
            let title = localization.text(.stopAliasMutation, action.capitalized)
            return HTML.document(
                title: title,
                localization: localization,
                body: """
                <h1>🌰 \(HTML.escape(title))</h1>
                \(HTML.definitionList([
                    (label: localization.text(.alias), value: output.alias.name),
                    (label: localization.text(.station), value: output.alias.station),
                    (
                        label: localization.text(.timetable),
                        value: localization.timetableName(output.alias.timetable)
                    ),
                    (label: localization.text(.database), value: output.path),
                ]))\(extra)
                """
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "aliases")
        }
    }

    func renderStopAliasPath(_ output: StopAliasPathOutput, localization: Localization) throws -> String {
        switch self {
        case .text:
            return "🌰 \(localization.text(.aliasDatabaseText)): \(output.path)"
        case .markdown:
            return """
            ## 🌰 \(localization.text(.aliasDatabase))

            `\(Markdown.escape(output.path))`
            """
        case .html:
            let title = localization.text(.aliasDatabase)
            return HTML.document(
                title: title,
                localization: localization,
                body: "<h1>🌰 \(HTML.escape(title))</h1>\n<p>\(HTML.code(output.path))</p>"
            )
        case .json:
            return try JSON.write(output)
        case .ics:
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: "aliases")
        }
    }

    private func routeDescription(_ request: TransitConnectionRequest, localization: Localization) -> String {
        let via = request.via.isEmpty
            ? ""
            : " \(localization.text(.viaInline, request.via.joined(separator: ", ")))"
        return "\(request.from) → \(request.to)\(via)"
    }

    private func markdownViaLine(_ request: TransitConnectionRequest, localization: Localization) -> String {
        guard !request.via.isEmpty else {
            return ""
        }

        return "**\(localization.text(.via)):** \(Markdown.escape(request.via.joined(separator: ", ")))"
    }

    private func localizedAliasAction(_ action: String, localization: Localization) -> String {
        switch action {
        case "added":
            return localization.text(.added)
        case "updated":
            return localization.text(.updated)
        case "removed":
            return localization.text(.removed)
        default:
            return action
        }
    }

    /// Markdown and HTML boards share their columns. A missing link leaves the row in place.
    private func stationBoardTable(_ output: DeparturesOutput, localization: Localization) -> String {
        let html = self == .html
        let escape = html ? HTML.escape : Markdown.escape
        let emphasis = html ? localization.htmlEmphasis : localization.markdownEmphasis
        let showLinks = output.departures.contains { $0.detailReference != nil }
        var headers = ["#", localization.text(.time), localization.text(.line), localization.text(.destination)]
        if output.verbose { headers += ["🗺️ " + localization.text(.tariffZone), localization.text(.platform)] }
        headers.append(localization.text(.via))
        if output.verbose { headers += ["🏢 " + localization.text(.carrier), "⏱️ " + localization.text(.delay)] }
        if showLinks { headers.append(localization.text(.serviceDetailReference)) }

        let rows = output.departures.enumerated().map { index, item in
            let departure = item.departure
            let line = html
                ? HTML.departureLineName(departure, usesColor: localization.usesColor)
                : Markdown.departureLineName(departure, usesColor: localization.usesColor)
            var cells = [String(index + 1), emphasis(departure.time), line, escape(departure.destination)]
            if output.verbose {
                cells += [escape(departure.tariffZone ?? ""), escape(departure.platform ?? "")]
            }
            cells.append(escape(departure.via ?? ""))
            if output.verbose {
                cells += [escape(departure.carrier ?? ""), escape(localization.delayStatus(departure.delay) ?? "")]
            }
            if showLinks {
                let link = item.detailReference.map { referenceCommand($0, localization: localization, inline: true) }
                cells.append(link ?? "")
            }
            return cells
        }
        if html { return HTML.table(headers: headers, rows: rows) }

        let separator = ["---:"] + Array(repeating: "---", count: headers.count - 1)
        return ([headers, separator] + rows).map { "| " + $0.joined(separator: " | ") + " |" }.joined(separator: "\n")
    }

    /// Builds one localized departure row while retaining names and status details supplied by IDOS.
    private func departureSummaryLine(
        _ item: DeparturesOutput.Item,
        number: Int,
        includeDetails: Bool,
        localization: Localization
    ) -> String {
        let departure = item.departure
        let name = localization.usesColor
            ? departure.displayLineName
            : Terminal.lineName(departure.lineName, mode: departure.transportMode)
        var result = "\(number). \(localization.terminalEmphasis(departure.time)) \(name) → \(departure.destination)"

        var details: [String] = []
        if let reference = item.detailReference {
            details.append(referenceCommand(reference, localization: localization, inline: true))
        }
        if includeDetails {
            if let tariffZone = departure.tariffZone, !tariffZone.isEmpty {
                details.append("🗺️ " + localization.text(.tariffZoneInline, tariffZone))
            }
            if let platform = departure.platform, !platform.isEmpty {
                details.append(localization.text(.platformInline, platform))
            }
        }
        if let via = departure.via, !via.isEmpty {
            details.append(localization.text(.viaInline, via))
        }
        if includeDetails {
            if let carrier = departure.carrier, !carrier.isEmpty { details.append("🏢 \(carrier)") }
            if let delay = localization.delayStatus(departure.delay), !delay.isEmpty { details.append("⏱️ \(delay)") }
        }

        if !details.isEmpty {
            result += "\n   \(details.joined(separator: "\n   "))"
        }

        return result
    }
}

/// Recognized stop notes have short symbols for the compact route and full labels in detailed output.
private enum ServiceStopNote {
    static func render(_ note: String) -> String {
        "\(emoji(for: note) ?? "ℹ️") \(note)"
    }

    static func emoji(for note: String) -> String? {
        let normalized = note
            .folding(
                options: [.diacriticInsensitive, .caseInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()

        if normalized.contains("wheelchair accessible") || normalized.contains("bezbarier") {
            return "♿"
        }
        if normalized.contains("rail station") ||
            normalized.contains("railway station") ||
            normalized.contains("transfer to train") ||
            normalized.contains("transfer to the train") ||
            normalized.contains("prestup na vlak") ||
            normalized.contains("zeleznicni stanice") ||
            normalized.contains("zeleznicni dopravu")
        {
            return "🚉"
        }
        if normalized.contains("undeground") || normalized.contains("underground") || normalized.contains("metro") {
            return "🚇"
        }
        if normalized.contains("traffic restriction") ||
            normalized.contains("vyluk") ||
            normalized.contains("omezeni provozu")
        {
            return "🚧"
        }
        if normalized.contains("stops on signal") || normalized.contains("request stop") || normalized.contains("na znameni") {
            return "🔔"
        }

        return nil
    }
}

private struct SuggestedPlacesOutput: Codable {
    var query: String
    var timetable: TransitTimetable
    var suggestions: [TransitSuggestion]
}

private struct StationsOutput: Codable {
    var query: String
    var timetable: TransitTimetable
    var stations: [TransitSuggestion]
}

private struct ConnectionsOutput: Encodable {
    var request: TransitConnectionRequest
    var connections: [TransitConnection]
    var verbose: Bool
    var detailBaseURL: URL?
    var showServiceLinks: Bool

    var items: [ConnectionOutput] {
        let shortestDuration = connections.compactMap(\.durationInMinutes).min()
        return connections.map { connection in
            let detailReference = connection.shareURL.flatMap { shareURL in
                detailBaseURL.flatMap { IDOSConnectionReference(permalink: shareURL, baseURL: $0)?.compact }
            }
            return ConnectionOutput(
                connection: connection,
                legs: connection.legs.map { ConnectionLegOutput($0, showDetail: showServiceLinks) },
                isDirect: connection.legs.count == 1,
                isShortest: shortestDuration.map { connection.durationInMinutes == $0 } ?? false,
                detailReference: detailReference
            )
        }
    }

    enum CodingKeys: String, CodingKey {
        case request
        case connections
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(request, forKey: .request)
        try container.encode(items, forKey: .connections)
    }
}

/// Retain the provider's leg fields and link each dated ride independently of the journey permalink.
private struct ConnectionLegOutput: Encodable {
    let service: TransitConnectionLeg
    let detailReference: String?

    init(_ service: TransitConnectionLeg, showDetail: Bool) {
        self.service = service
        detailReference = showDetail && service.transportMode != .walk
            ? service.id.flatMap { IDOSConnectionReference(serviceID: $0)?.compact } : nil
    }

    private enum CodingKeys: String, CodingKey { case detailReference }

    func encode(to encoder: Encoder) throws {
        try service.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(detailReference, forKey: .detailReference)
    }
}

private struct ConnectionOutput: Encodable {
    var connection: TransitConnection
    var legs: [ConnectionLegOutput]
    var isDirect: Bool
    var isShortest: Bool
    var detailReference: String?

    func labels(includeDetails: Bool, localization: Localization) -> [String] {
        guard includeDetails else { return [] }
        return [
            isDirect ? "➡️  \(localization.text(.direct))" : nil,
            isShortest ? "⚡ \(localization.text(.shortest))" : nil,
        ].compactMap(\.self)
    }

    func labelSuffix(includeDetails: Bool, localization: Localization) -> String {
        let labels = labels(includeDetails: includeDetails, localization: localization)
        return labels.isEmpty ? "" : " — \(labels.joined(separator: " · "))"
    }

    func summaryLine(number: Int, includeDetails: Bool, localization: Localization) -> String {
        let heading = connection.heading(emphasizeTime: localization.terminalEmphasis, escape: { $0 })
        let suffix = labelSuffix(includeDetails: includeDetails, localization: localization)
        var lines = ["\(number). \(heading)\(suffix)"]
        if let detailReference {
            lines.append("   " + OutputFormat.text.referenceCommand(detailReference, localization: localization))
        }

        for item in legs {
            let leg = item.service
            let link = OutputFormat.text.serviceLink(item, prefix: "\n      ", localization: localization)
            let name = localization.usesColor
                ? leg.displayName
                : Terminal.lineName(leg.name, mode: leg.transportMode)
            let service = leg.transportMode == nil ? "🛣️ \(name)" : name
            if !includeDetails {
                let route = [
                    service, leg.fromStation, localization.terminalEmphasis(leg.departureTime),
                    "→", localization.terminalEmphasis(leg.arrivalTime), leg.toStation,
                ].filter { !$0.isEmpty }.joined(separator: " ")
                lines.append("   \(route)\(link)")
                continue
            }

            lines.append("   \(service)\(link)")
            lines += stopLines(
                name: leg.fromStation, time: leg.departureTime, tariffZone: leg.fromTariffZone,
                platform: leg.fromPlatform, transportMode: leg.transportMode, localization: localization
            )
            lines += stopLines(
                name: leg.toStation, time: leg.arrivalTime, tariffZone: leg.toTariffZone,
                platform: leg.toPlatform, transportMode: leg.transportMode, localization: localization
            )
            if let carrier = leg.carrier, !carrier.isEmpty {
                lines.append("      🏢 \(carrier)")
            }
            if let delay = localization.delayStatus(leg.delay) {
                lines.append("      ⏱️ \(delay)")
            }
        }

        return lines.joined(separator: "\n")
    }

    private func stopLines(
        name: String,
        time: String,
        tariffZone: String?,
        platform: String?,
        transportMode: TransitTransportMode?,
        localization: Localization
    ) -> [String] {
        let heading = [localization.terminalEmphasis(time), name].filter { !$0.isEmpty }.joined(separator: " ")
        var lines = heading.isEmpty ? [] : ["      \(heading)"]
        if let tariffZone, !tariffZone.isEmpty {
            lines.append("         🗺️ \(localization.text(.tariffZoneInline, tariffZone))")
        }
        if let platform, !platform.isEmpty {
            lines.append("         \(localization.connectionPlatform(platform, transportMode: transportMode))")
        }
        return lines
    }

    enum CodingKeys: String, CodingKey {
        case id
        case departureTime
        case departureStation
        case arrivalTime
        case arrivalStation
        case duration
        case legs
        case shareURL
        case detailReference
        case isDirect
        case isShortest
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(connection.id, forKey: .id)
        try container.encode(connection.departureTime, forKey: .departureTime)
        try container.encode(connection.departureStation, forKey: .departureStation)
        try container.encode(connection.arrivalTime, forKey: .arrivalTime)
        try container.encode(connection.arrivalStation, forKey: .arrivalStation)
        try container.encode(connection.duration, forKey: .duration)
        try container.encode(legs, forKey: .legs)
        try container.encodeIfPresent(connection.shareURL, forKey: .shareURL)
        try container.encodeIfPresent(detailReference, forKey: .detailReference)
        try container.encode(isDirect, forKey: .isDirect)
        try container.encode(isShortest, forKey: .isShortest)
    }
}

private enum BusLineName {
    /// IDOS publishes the six-digit line number before the run number in the detailed bus name.
    static func number(in name: String) -> String? {
        let pattern = #"(?<=\()[0-9]{6}(?=(?:\s+[0-9]+)?\)$)|(?<=\bBus )[0-9]{6}$"#
        return name.range(of: pattern, options: .regularExpression).map { String(name[$0]) }
    }

    static func withFullNumber(_ number: String, in shortName: String) -> String {
        guard !shortName.contains(number) else { return shortName }
        return shortName.isEmpty ? "Bus \(number)" : "\(shortName) (\(number))"
    }
}

private struct DelayHistoryOutput: Encodable {
    let reference: String
    let timetable: TransitTimetable
    let legs: [IDOSDelayHistoryLeg]
}

private struct ConnectionDetailOutput: Encodable {
    struct Fare: Encodable {
        let section: String
        let tariffs: [String]
    }

    struct Row {
        let note: TransitConnectionInformation
        let symbol: String
    }

    struct Group {
        let heading: String?
        let rows: [Row]
    }

    struct Leg {
        let item: ConnectionLegOutput
        var service: TransitConnectionLeg { item.service }
        private let route: [TransitServiceStop]
        private let boardedRange: ClosedRange<Int>?
        private let fullBusLine: String?

        init(item: ConnectionLegOutput, route: [TransitServiceStop], detailedName: String? = nil) {
            self.item = item
            let service = item.service
            self.route = route
            fullBusLine = service.transportMode == .bus ? detailedName.flatMap(BusLineName.number(in:)) : nil
            let boarding = Self.matches(service.fromStation, time: service.departureTime, in: route) {
                $0.departureTime ?? $0.arrivalTime
            }
            let alighting = Self.matches(service.toStation, time: service.arrivalTime, in: route) {
                $0.arrivalTime ?? $0.departureTime
            }
            let bounds = boarding.flatMap { start in alighting.filter { $0 > start }.map { start...$0 } }
            boardedRange = bounds.count == 1 ? bounds.first : nil
        }

        func displayedService(verbose: Bool) -> TransitConnectionLeg {
            guard verbose, let fullBusLine else { return service }
            var displayed = service
            displayed.name = BusLineName.withFullNumber(fullBusLine, in: service.name)
            return displayed
        }

        func stops(verbose: Bool) -> [(stop: TransitServiceStop, marker: String, role: LocalizationKey?)] {
            if verbose, !route.isEmpty {
                guard let boardedRange else { return route.map { ($0, "📍", nil) } }
                // Nonbreaking spaces keep the route markers aligned in rendered Markdown and HTML.
                return route.enumerated().map { index, stop in
                    switch index {
                    case boardedRange.lowerBound: return (stop, "╭─", .boarding)
                    case boardedRange.upperBound: return (stop, "╰─", .alighting)
                    case boardedRange: return (stop, "│\u{00A0}", nil)
                    default: return (stop, "\u{00A0}\u{00A0}", nil)
                    }
                }
            }
            let intermediate = boardedRange.map { Array(route[($0.lowerBound + 1)..<$0.upperBound]) } ?? []
            let segment = [TransitServiceStop(name: service.fromStation, departureTime: service.departureTime)]
                + intermediate
                + [.init(name: service.toStation, arrivalTime: service.arrivalTime)]
            return segment.map { ($0, "📍", nil) }
        }

        var routeNote: LocalizationKey? {
            guard service.transportMode != .walk else { return nil }
            if route.isEmpty { return .connectionRouteUnavailable }
            return boardedRange == nil ? .connectionRouteUnmatched : nil
        }

        /// Match the exact times when published, using the ordered station names when the time is absent.
        private static func matches(
            _ name: String, time: String, in route: [TransitServiceStop], stopTime: (TransitServiceStop) -> String?
        ) -> [Int] {
            let name = normalizedSuggestionText(name).filter { $0.isLetter || $0.isNumber }
            guard !name.isEmpty else { return [] }
            let namedStops = route.indices.filter { index in
                normalizedSuggestionText(route[index].name).filter { $0.isLetter || $0.isNumber } == name
            }
            guard let time = CLITransitRequestFormatting.serviceTime(from: time) else { return namedStops }
            let timedStops = namedStops.map { index in
                (index: index, time: CLITransitRequestFormatting.serviceTime(from: stopTime(route[index])))
            }
            let exact = timedStops.filter { $0.time == time }.map(\.index)
            return exact.isEmpty ? timedStops.filter { $0.time == nil }.map(\.index) : exact
        }
    }

    let id: String
    let timetable: TransitTimetable
    let connection: TransitConnection?
    let legs: [ConnectionLegOutput]?
    let routes: [Leg]
    let information: [TransitConnectionInformation]
    let trafficRestrictions: [TransitConnectionInformation]
    let fares: [Fare]

    init(
        id: String, timetable: TransitTimetable, detail: TransitConnectionDetail,
        legs: [ConnectionLegOutput], routes: [Leg]
    ) {
        self.id = id
        self.timetable = timetable
        connection = detail.connection
        self.legs = legs.contains { $0.detailReference != nil } ? legs : nil
        self.routes = routes
        information = detail.information
        trafficRestrictions = detail.trafficRestrictions
        fares = detail.fares.map { Fare(section: $0.section, tariffs: $0.tariffs) }
    }

    enum CodingKeys: String, CodingKey {
        case id, timetable, legs, information, trafficRestrictions, fares
    }

    func itineraryBlocks(
        format: OutputFormat,
        localization: Localization,
        emphasizeTime: (String) -> String,
        escape: (String) -> String,
        lineName: (TransitConnectionLeg) -> String,
        stopIndent: String = "",
        verbose: Bool
    ) -> [[String]] {
        guard let connection else { return [] }
        let route = connection.heading(emphasizeTime: emphasizeTime, escape: escape, showEndpoints: true)
        let date = connection.departureDate.flatMap(localization.date).map { "📅 \(escape($0))" }
        let legs = routes.map { leg in
            let stops = leg.stops(verbose: verbose).map { row in
                let heading = row.stop.heading(marker: row.marker, emphasizeTime: emphasizeTime, escape: escape)
                let label = row.role.map { " · " + escape(localization.text($0)) } ?? ""
                return stopIndent + heading + label
            }
            let note = verbose ? leg.routeNote.map { [stopIndent + "ℹ️ " + escape(localization.text($0))] } ?? [] : []
            let service = lineName(leg.displayedService(verbose: verbose))
            let link = format.serviceLink(leg.item, prefix: stopIndent, localization: localization)
            return [service, link].filter { !$0.isEmpty } + stops + note
        }
        return [[route, date].compactMap(\.self)] + legs
    }

    func availabilityNote(localization: Localization) -> String? {
        switch (fares.isEmpty, trafficRestrictions.isEmpty) {
        case (true, true):
            return "ℹ️ \(localization.text(.noConnectionFaresOrRestrictions))"
        case (true, false):
            return "ℹ️ \(localization.text(.noConnectionFares))"
        case (false, true):
            return "ℹ️ \(localization.text(.noConnectionRestrictions))"
        case (false, false):
            return nil
        }
    }

    func sections(verbose: Bool, localization: Localization) -> [(heading: String?, groups: [Group])] {
        let fareGroups = (verbose ? fares : []).map { fare in
            let rows = fare.tariffs.map { tariff in
                // Use en dashes only for spaced separators and retain the original tariff in JSON.
                let text = tariff.replacingOccurrences(of: #"(?<=\h)-(?=\h)"#, with: "–", options: .regularExpression)
                return Row(note: TransitConnectionInformation(text: text), symbol: TransitServiceInformation.Category.fareConditions.symbol)
            }
            let heading = fare.section.isEmpty ? nil : fare.section.replacingOccurrences(of: " > ", with: " → ")
            return Group(heading: heading, rows: rows)
        }
        let restrictionRows = trafficRestrictions.map { note in
            Row(note: note, symbol: TransitServiceInformation(text: note.text, fallbackCategory: .trafficRestriction).symbol)
        }
        let informationRows = information.compactMap { note -> Row? in
            let item = TransitServiceInformation(text: note.text)
            guard verbose || item.category != .carrier else { return nil }
            return Row(note: note, symbol: item.symbol)
        }
        let sections: [(heading: String?, groups: [Group])] = [
            ("⚠️ \(localization.text(.trafficRestrictions))", [Group(heading: nil, rows: restrictionRows)]),
            ("🎫 \(localization.text(.basicFares))", fareGroups),
            (nil, [Group(heading: nil, rows: informationRows)]),
        ]
        return sections.compactMap { section in
            let groups = section.groups.filter { !$0.rows.isEmpty }
            return groups.isEmpty ? nil : (section.heading, groups)
        }
    }
}

private extension TransitServiceStop {
    /// Show arrival before departure and print a shared time only once.
    func heading(marker: String, emphasizeTime: (String) -> String, escape: (String) -> String) -> String {
        let times = [arrivalTime == departureTime ? nil : arrivalTime, departureTime]
            .compactMap(\.self).filter { !$0.isEmpty }.map(emphasizeTime).joined(separator: " → ")
        return [marker, times, escape(name)].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

private extension TransitConnectionInformation {
    var leadingLink: Link? {
        guard links.count == 1, let link = links.first, !link.label.isEmpty, text.hasPrefix(link.label) else {
            return nil
        }
        return link
    }
}

private extension TransitConnection {
    func heading(
        emphasizeTime: (String) -> String, escape: (String) -> String, showEndpoints: Bool = false
    ) -> String {
        var departure = emphasizeTime(departureTime)
        var arrival = emphasizeTime(arrivalTime)
        if showEndpoints || legs.first?.fromStation != departureStation || legs.last?.toStation != arrivalStation {
            departure += " \(escape(departureStation))"
            arrival += " \(escape(arrivalStation))"
        }
        let travelTime = duration.isEmpty ? "" : " (\(escape(duration)))"
        return "🕒 \(departure) → \(arrival)\(travelTime)"
    }

    /// Converts the IDOS overall-time label into a value that can be compared within one result list.
    var durationInMinutes: Int? {
        guard let expression = try? NSRegularExpression(pattern: #"(\d+)\s*([[:alpha:]]+)"#) else {
            return nil
        }

        let matches = expression.matches(
            in: duration,
            range: NSRange(duration.startIndex..<duration.endIndex, in: duration)
        )
        var total = 0
        var foundSupportedUnit = false

        for match in matches {
            guard let valueRange = Range(match.range(at: 1), in: duration),
                  let unitRange = Range(match.range(at: 2), in: duration),
                  let value = Int(duration[valueRange])
            else {
                continue
            }

            let unit = duration[unitRange].lowercased()
            if unit == "d" || unit.hasPrefix("day") {
                total += value * 24 * 60
                foundSupportedUnit = true
            } else if unit == "h" || unit.hasPrefix("hour") || unit.hasPrefix("hod") {
                total += value * 60
                foundSupportedUnit = true
            } else if unit == "m" || unit.hasPrefix("min") {
                total += value
                foundSupportedUnit = true
            }
        }

        return foundSupportedUnit ? total : nil
    }
}

private struct DeparturesOutput: Encodable {
    /// Keep the provider's JSON fields, including its opaque ID, and add only available detail links.
    struct Item: Encodable {
        let departure: TransitDeparture
        let detailReference: String?

        private enum CodingKeys: String, CodingKey { case detailReference }

        func encode(to encoder: Encoder) throws {
            try departure.encode(to: encoder)
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(detailReference, forKey: .detailReference)
        }
    }

    var request: TransitDeparturesRequest
    var departures: [Item]
    var verbose = false

    enum CodingKeys: String, CodingKey {
        case request
        case departures
    }
}

/// Keeps the user's query beside the complete Station Timetable in encoded CLI output.
private struct StationTimetableOutput: Codable {
    var request: TransitStationTimetableRequest
    var stationTimetable: TransitStationTimetable
}

private struct ServiceDetailOutput: Codable {
    var service: TransitServiceDetail
    var detailReference: String?
}

private struct CalendarImportOutput: Codable {
    var reference: String
    var timetable: TransitTimetable
    var path: String
}

private struct TimetablesOutput: Codable {
    var timetables: [TransitTimetable]
}

private struct StopAliasesOutput: Codable {
    var aliases: [StopAlias]
    var path: String
}

private struct StopAliasMutationOutput: Codable {
    var action: String
    var alias: StopAlias
    var path: String
}

private struct StopAliasPathOutput: Codable {
    var path: String
}

private struct ResolvedPlace {
    var station: String
    var alias: StopAlias?
    var stationSelection: TransitPlaceSelection?
}

private enum PlaceArgument {
    case from, to, via, station, aliasStation

    var flag: String {
        switch self {
        case .from: "--from"
        case .to: "--to"
        case .via: "--via"
        case .station, .aliasStation: "--station"
        }
    }

    var stationOnly: Bool { self == .station || self == .aliasStation }
}

/// Keeps the provider's exact place identity alongside the label in a reusable CLI value.
private enum CLIPlaceSelection {
    static let marker = " @place:"
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func selection(for suggestion: TransitSuggestion, timetable: TransitTimetable) -> TransitPlaceSelection? {
        guard var selection = TransitPlaceSelection(suggestion: suggestion),
              selection.dataSourceID == timetable.dataSourceID,
              selection.timetableIdentifier == nil || selection.timetableIdentifier == timetable.identifier,
              !selection.identifier.isEmpty, !selection.text.isEmpty
        else { return nil }
        selection.timetableIdentifier = timetable.identifier
        return selection
    }

    static func value(for suggestion: TransitSuggestion, timetable: TransitTimetable) -> String? {
        guard let selection = selection(for: suggestion, timetable: timetable) else { return nil }
        let fields = [selection.dataSourceID.rawValue, timetable.identifier, selection.identifier]
        let encoded = fields.compactMap { $0.addingPercentEncoding(withAllowedCharacters: unreserved) }
        guard encoded.count == fields.count, encoded.allSatisfy({ !$0.isEmpty }) else { return nil }
        return selection.text + marker + encoded.joined(separator: "/")
    }

    static func parse(_ value: String) -> TransitPlaceSelection? {
        guard let separator = value.range(of: marker, options: .backwards) else { return nil }
        let text = String(value[..<separator.lowerBound])
        let fields = value[separator.upperBound...].split(separator: "/", omittingEmptySubsequences: false)
        let decoded = fields.compactMap { $0.removingPercentEncoding }
        guard fields.count == 3, decoded.count == fields.count, decoded.allSatisfy({ !$0.isEmpty }), !text.isEmpty else {
            return nil
        }
        return TransitPlaceSelection(
            dataSourceID: TransitDataSourceID(decoded[0]), timetableIdentifier: decoded[1],
            identifier: decoded[2], text: text
        )
    }
}

private struct PlaceAmbiguity {
    var input: String
    var timetable: TransitTimetable
    var argument: PlaceArgument
    var candidates: [TransitSuggestion]
    var offersExactSelection: Bool

    func message(localization: Localization) -> String {
        let header = localization.text(
            argument.stationOnly ? .ambiguousStation : .ambiguousPlace,
            input,
            localization.timetableName(timetable)
        )
        let values = candidates.map { copyableValue(for: $0, localization: localization) }
        let rows = zip(candidates, values).enumerated().map { index, entry in
            let (suggestion, value) = entry
            let detail = suggestionDetails(suggestion, localization: localization).joined(separator: ", ")
            let title = "\(index + 1). \(suggestion.text)\(detail.isEmpty ? "" : " - \(detail)")"
            guard let value else { return "\(title)\n   \(localization.text(.placeChoiceUnavailable))" }
            let escaped = value.replacingOccurrences(of: "'", with: "'\\''")
            let separator = value.hasPrefix("-") ? "=" : " "
            return "\(title)\n   \(argument.flag)\(separator)'\(escaped)'"
        }

        let hint = localization.text(values.contains { $0 != nil } ? .chooseOne : .placeMatches)
        return ([header, hint] + rows).joined(separator: "\n")
    }

    private func copyableValue(for candidate: TransitSuggestion, localization: Localization) -> String? {
        let text = candidate.selectedText ?? candidate.text
        if offersExactSelection, let exact = CLIPlaceSelection.value(for: candidate, timetable: timetable) {
            if normalizedSuggestionText(text) == normalizedSuggestionText(input),
               let kind = IDOSPlaceType(suggestion: candidate),
               candidates.filter({ IDOSPlaceType(suggestion: $0) == kind }).count == 1 {
                return "\(text) (\(localization.text(kind.label)))"
            }
            return exact
        }
        guard !text.isEmpty, !text.contains(CLIPlaceSelection.marker),
              candidates.filter({ suggestion($0, matches: text) }).count == 1
        else { return nil }
        return text
    }
}

private struct ConnectionEndpoints {
    var from: String
    var to: String
}

private struct ErrorOutput: Codable {
    var error: String
}

/// Adds semantic request values when CLI input uses a complete documented date or time spelling.
enum CLITransitRequestFormatting {
    static func serviceDate(from value: String?) -> TransitDate? {
        guard let value else { return nil }
        let separator: Character = value.contains(".") ? "." : "-"
        let components = value.split(separator: separator, omittingEmptySubsequences: false)
        guard components.count == 3 else { return nil }

        let values = components.compactMap { Int($0) }
        guard values.count == 3 else { return nil }
        let date: TransitDate
        if separator == "." {
            date = TransitDate(year: values[2], month: values[1], day: values[0])
        } else {
            date = TransitDate(year: values[0], month: values[1], day: values[2])
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let parsed = calendar.date(from: DateComponents(
            year: date.year,
            month: date.month,
            day: date.day
        )) else {
            return nil
        }
        let verified = calendar.dateComponents([.year, .month, .day], from: parsed)
        guard verified.year == date.year,
              verified.month == date.month,
              verified.day == date.day
        else {
            return nil
        }
        return date
    }

    static func serviceTime(from value: String?) -> TransitTime? {
        guard let value else { return nil }
        let components = value.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count == 2,
              let hour = Int(components[0]),
              let minute = Int(components[1]),
              (0...23).contains(hour),
              (0...59).contains(minute)
        else {
            return nil
        }
        return TransitTime(hour: hour, minute: minute)
    }
}

private func uniqueSuggestions(_ suggestions: [TransitSuggestion]) -> [TransitSuggestion] {
    struct Identity: Hashable {
        let dataSourceID: TransitDataSourceID
        let timetableIdentifier: String
        let identifier: String?
        let text: String
        let selectedText: String
        let description: String
        let region: String
    }

    var seen: Set<Identity> = []
    return suggestions.filter { suggestion in
        let key = Identity(
            dataSourceID: suggestion.dataSourceID,
            timetableIdentifier: suggestion.timetableIdentifier,
            identifier: suggestion.identifier,
            text: normalizedSuggestionText(suggestion.text),
            selectedText: normalizedSuggestionText(suggestion.selectedText ?? ""),
            description: suggestion.description ?? "",
            region: suggestion.region ?? ""
        )

        return seen.insert(key).inserted
    }
}

private func suggestion(_ suggestion: TransitSuggestion, matches value: String) -> Bool {
    let expected = normalizedSuggestionText(value)
    return [suggestion.selectedText, suggestion.text]
        .compactMap(\.self)
        .contains { normalizedSuggestionText($0) == expected }
}

private func suggestionDetails(_ suggestion: TransitSuggestion, localization: Localization) -> [String] {
    var details: [String] = []
    for value in [suggestion.description, suggestion.region].compactMap(\.self) where !value.isEmpty {
        let detail = localization.placeDescription(value, dataSourceID: suggestion.dataSourceID)
        if !details.contains(where: { $0.localizedCaseInsensitiveContains(detail) }) {
            details.append(detail)
        }
    }
    return details
}

private func normalizedSuggestionText(_ value: String) -> String {
    value
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs_CZ"))
        .lowercased()
}

protocol IDOSPermanentCalendarProviding {
    func connectionCalendar(at permalink: URL, timetable: TransitTimetable, language: TransitLanguage) async throws -> String
}

extension IDOSDataSource: IDOSPermanentCalendarProviding {
    func connectionCalendar(at permalink: URL, timetable: TransitTimetable, language: TransitLanguage) async throws -> String {
        // The native export loads the itinerary linked by shareURL. Empty stops disable its service-search fallback.
        let link = TransitServiceDetail(
            id: permalink.absoluteString, timetable: timetable, name: "", stops: [], shareURL: permalink.absoluteString
        )
        return try await serviceCalendar(for: link, language: language)
    }
}

protocol CalendarImporting {
    func add(calendar: String, fileName: String) throws -> URL
}

struct SystemCalendarImporter: CalendarImporting {
    func add(calendar: String, fileName: String) throws -> URL {
        #if os(macOS)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(fileName)

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try calendar.write(to: url, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = [url.path]
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw CommandError.calendarImportUnavailable
        }

        return url
        #else
        throw CommandError.calendarImportUnavailable
        #endif
    }
}

private enum JSON {
    static func write<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }
}

/// Keep dates and times readable in plain output while preserving each format's escaping.
private extension Localization {
    func terminalEmphasis(_ text: String) -> String {
        isPlain ? text : Terminal.bold(text)
    }

    func markdownEmphasis(_ text: String) -> String {
        isPlain ? Markdown.escape(text) : Markdown.bold(text)
    }

    func htmlEmphasis(_ text: String) -> String {
        isPlain ? HTML.escape(text) : HTML.strong(text)
    }
}

/// Applies terminal emphasis required by Kaštan's text output without changing its textual content.
private enum Terminal {
    private static let boldCode = "\u{001B}[1m"
    private static let grayCode = "\u{001B}[90m"
    private static let resetCode = "\u{001B}[0m"

    static func bold(_ text: String) -> String {
        guard !text.isEmpty else {
            return ""
        }

        return "\(boldCode)\(text)\(resetCode)"
    }

    static func gray(_ text: String) -> String {
        "\(grayCode)\(text)\(resetCode)"
    }

    static func cyan(_ text: String) -> String {
        "\u{001B}[36m\(text)\(resetCode)"
    }

    /// Keep the same status colors on the legend, calendar cells and single-day results.
    static func calendarStatus(_ status: ServiceCalendar.Status, _ text: String) -> String {
        switch status {
        case .runs: "\u{001B}[32m\(text)\(resetCode)"
        case .doesNotRun: "\u{001B}[31m\(text)\(resetCode)"
        case .informationUnavailable: gray(text)
        }
    }

    static func lineName(_ name: String, mode: TransitTransportMode?) -> String {
        [mode?.emoji, name].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Removes whole emoji graphemes and their padding while preserving route arrows and list markers.
private func removingEmoji(from output: String) -> String {
    var result = ""
    var skipSpaces = false
    for character in output {
        let scalars = character.unicodeScalars
        let usesEmojiStyle = scalars.contains { $0.value == 0xFE0F || $0.value == 0x20E3 }
        let isEmoji = scalars.contains {
            $0.properties.isEmojiPresentation || (usesEmojiStyle && $0.properties.isEmoji)
        }
        if isEmoji {
            skipSpaces = result.last.map { $0.isWhitespace || $0 == ">" } ?? true
        } else if character != " " || !skipSpaces {
            result.append(character)
            skipSpaces = false
        }
    }
    return result
}

private enum Markdown {
    static func detailText(_ value: String) -> String {
        HTML.escape(value).replacingOccurrences(of: "\n", with: " ").map { character in
            #"\[]*_`~!|"#.contains(character) ? "\\\(character)" : String(character)
        }.joined()
    }

    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }

    static func bold(_ value: String) -> String {
        guard !value.isEmpty else {
            return ""
        }

        return "**\(escape(value))**"
    }

    static func lineName(_ leg: TransitConnectionLeg, usesColor: Bool) -> String {
        let name = htmlEscape(leg.name)
        let prefix = leg.transportMode.map { "\($0.emoji) " } ?? "🛣️ "
        guard usesColor, let color = leg.color, !color.isEmpty else {
            return "\(prefix)\(escape(leg.name))"
        }
        return "\(prefix)<span style=\"color: \(htmlEscape(color))\">\(name)</span>"
    }

    static func departureLineName(_ departure: TransitDeparture, usesColor: Bool) -> String {
        let prefix = departure.transportMode.map { "\($0.emoji) " } ?? ""
        let name = htmlEscape(departure.lineName)
        guard usesColor, let color = departure.lineColor, !color.isEmpty else {
            return "\(prefix)\(escape(departure.lineName))"
        }
        return "\(prefix)<span style=\"color: \(htmlEscape(color))\">\(name)</span>"
    }

    static func serviceName(_ service: TransitServiceDetail, usesColor: Bool) -> String {
        let prefix = service.transportMode.map { "\($0.emoji) " } ?? ""
        let name = htmlEscape(service.name)
        guard usesColor, let color = service.color, !color.isEmpty else {
            return "\(prefix)\(escape(service.name))"
        }
        return "\(prefix)<span style=\"color: \(htmlEscape(color))\">\(name)</span>"
    }

    private static func htmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Builds standalone, portable HTML documents for files, browsers, and rich email bodies.
private enum HTML {
    static func detailNote(
        _ note: TransitConnectionInformation,
        escapingText: (String) -> String = HTML.escape
    ) -> String {
        let links = note.links.compactMap { link -> String? in
            guard let scheme = link.url.scheme?.lowercased(),
                  ["https", "http", "mailto", "tel"].contains(scheme)
            else { return nil }
            return "<a href=\"\(escape(link.url.absoluteString))\">\(escapingText(link.label))</a>"
        }
        if let link = note.leadingLink, let anchor = links.first {
            return anchor + escapingText(String(note.text.dropFirst(link.label.count)))
        }
        return ([escapingText(note.text)] + links).joined(separator: " · ")
    }

    static func document(title: String, localization: Localization, body: String) -> String {
        let palette = localization.usesColor ? colorStyles : ""
        return """
        <!doctype html>
        <html lang="\(localization.language.rawValue)">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>\(escape(title))</title>
          <style>
            body { font: 15px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; margin: 32px auto; max-width: 1040px; padding: 0 20px; }
            h1, h2 { line-height: 1.25; margin: 24px 0 12px; }
            h1 { font-size: 1.6em; }
            h2 { font-size: 1.25em; }
            p { margin: 8px 0 16px; }
            dl { display: grid; grid-template-columns: max-content 1fr; gap: 4px 14px; margin: 8px 0 20px; }
            dt { font-weight: 600; }
            dd { margin: 0; }
            table { border-collapse: collapse; margin: 12px 0 24px; width: 100%; }
            th, td { border: 1px solid; padding: 6px 10px; text-align: left; vertical-align: top; }
            th { font-weight: 600; }
            code { border-radius: 4px; padding: 0.15em 0.35em; overflow-wrap: anywhere; }
            .error, .warning { border-left: 4px solid; padding-left: 12px; }
            .badges { font-weight: 600; }
        \(palette)
          </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    private static let colorStyles = """
        :root { color-scheme: light dark; }
        body { color: #24292f; background: #ffffff; }
        th, td { border-color: #d0d7de; }
        th, code { background: #f6f8fa; }
        .error, .warning { border-left-color: #cf222e; }
        .detail-reference { color: #007c91; }
        @media (prefers-color-scheme: dark) {
          body { color: #f0f6fc; background: #0d1117; }
          th, td { border-color: #30363d; }
          th, code { background: #161b22; }
          .detail-reference { color: #60d9ef; }
        }
    """

    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func text(_ value: String) -> String {
        escape(value).replacingOccurrences(of: "\n", with: "<br>\n")
    }

    static func strong(_ value: String) -> String {
        guard !value.isEmpty else { return "" }
        return "<strong>\(escape(value))</strong>"
    }

    static func code(_ value: String) -> String {
        "<code>\(escape(value))</code>"
    }

    /// Renders escaped headers and trusted, already-escaped cell markup.
    static func table(headers: [String], rows: [[String]]) -> String {
        let header = headers.map { "<th scope=\"col\">\(escape($0))</th>" }.joined()
        let body = rows.map { row in
            "<tr>\(row.map { "<td>\($0)</td>" }.joined())</tr>"
        }.joined(separator: "\n")
        return """
        <table>
          <thead><tr>\(header)</tr></thead>
          <tbody>
        \(body)
          </tbody>
        </table>
        """
    }

    static func definitionList(_ items: [(label: String, value: String)]) -> String {
        let rows = items.map { item in
            "<dt>\(escape(item.label))</dt><dd>\(text(item.value))</dd>"
        }.joined(separator: "\n")
        return "<dl>\n\(rows)\n</dl>"
    }

    static func lineName(_ leg: TransitConnectionLeg, usesColor: Bool) -> String {
        styledName(
            leg.name,
            prefix: leg.transportMode.map { "\($0.emoji) " } ?? "🛣️ ",
            color: usesColor ? leg.color : nil
        )
    }

    static func departureLineName(_ departure: TransitDeparture, usesColor: Bool) -> String {
        styledName(
            departure.lineName,
            prefix: departure.transportMode.map { "\($0.emoji) " } ?? "",
            color: usesColor ? departure.lineColor : nil
        )
    }

    static func serviceName(_ service: TransitServiceDetail, usesColor: Bool) -> String {
        styledName(
            service.name,
            prefix: service.transportMode.map { "\($0.emoji) " } ?? "",
            color: usesColor ? service.color : nil
        )
    }

    private static func styledName(_ name: String, prefix: String, color: String?) -> String {
        let escapedName = escape(name)
        guard let color, isSafeColor(color) else {
            return "\(prefix)\(escapedName)"
        }
        return "\(prefix)<span style=\"color: \(color)\">\(escapedName)</span>"
    }

    /// IDOS currently supplies hexadecimal line colors; rejecting anything else keeps style attributes inert.
    private static func isSafeColor(_ value: String) -> Bool {
        value.range(
            of: #"^#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{4}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$"#,
            options: .regularExpression
        ) != nil
    }
}

/// Extra context and follow-up commands are independent of each other and of the JSON schema.
private struct DisplayOptions {
    let verbose: Bool
    let detail: Bool

    init(_ options: CommandOptions, supportsDetail: Bool = true) {
        verbose = options.contains("--verbose", short: "-v")
        detail = supportsDetail && options.contains("--detail")
    }
}

private struct CommandOptions {
    private static let shortFlags: Set<Character> = ["h", "a", "p", "x", "c", "v", "w"]
    private static let shortValueOptions: Set<Character> = ["f", "t", "s", "T", "V", "L", "d", "m", "X", "M", "o", "l", "u"]

    let arguments: [String]

    init(_ arguments: [String]) {
        self.arguments = Self.normalized(arguments)
    }

    static func normalized(_ arguments: [String]) -> [String] {
        arguments.flatMap(expandedShortOptions)
    }

    var positional: [String] {
        positional(valueOptions: Set(arguments.filter { $0.hasPrefix("-") }))
    }

    private static func expandedShortOptions(_ argument: String) -> [String] {
        guard argument.hasPrefix("-"),
              !argument.hasPrefix("--"),
              !argument.contains("="),
              argument.count > 2,
              !argument.dropFirst().allSatisfy(\.isNumber)
        else {
            return [argument]
        }

        let options = Array(argument.dropFirst())
        guard options.indices.allSatisfy({ index in
            let option = options[index]
            if shortFlags.contains(option) {
                return true
            }

            return shortValueOptions.contains(option) && index == options.count - 1
        }) else {
            return [argument]
        }

        return options.map { "-\($0)" }
    }

    func positional(valueOptions: Set<String>) -> [String] {
        var values: [String] = []
        var skipNext = false

        for argument in arguments {
            if skipNext {
                skipNext = false
                continue
            }

            if argument.hasPrefix("--") || argument.hasPrefix("-") {
                skipNext = valueOptions.contains(argument) && !argument.contains("=")
                continue
            }

            values.append(argument)
        }

        return values
    }

    func value(for longName: String, short shortName: String? = nil) -> String? {
        for index in arguments.indices {
            let argument = arguments[index]
            let names = [longName, shortName].compactMap(\.self)

            for name in names {
                if argument == name, arguments.indices.contains(index + 1) {
                    return arguments[index + 1]
                }

                if argument.hasPrefix("\(name)=") {
                    return String(argument.dropFirst(name.count + 1))
                }
            }
        }

        return nil
    }

    func values(for name: String, short shortName: String? = nil) -> [String] {
        var values: [String] = []
        let names = [name, shortName].compactMap(\.self)

        for index in arguments.indices {
            let argument = arguments[index]

            for name in names {
                if argument == name, arguments.indices.contains(index + 1) {
                    values.append(arguments[index + 1])
                }

                if argument.hasPrefix("\(name)=") {
                    values.append(String(argument.dropFirst(name.count + 1)))
                }
            }
        }

        return values.filter { !$0.isEmpty }
    }

    func nonNegativeIntegerValue(for name: String, short shortName: String? = nil) throws -> Int? {
        guard let match = optionValue(for: name, short: shortName) else {
            return nil
        }

        let (option, value) = match
        guard let integer = Int(value), integer >= 0 else {
            throw CommandError.invalidNonNegativeInteger(name: option, value: value)
        }

        return integer
    }

    func integerValue(
        for name: String,
        short shortName: String? = nil,
        minimum: Int
    ) throws -> Int? {
        guard let match = optionValue(for: name, short: shortName) else {
            return nil
        }

        let (option, value) = match
        guard let integer = Int(value), integer >= minimum else {
            throw CommandError.invalidIntegerMinimum(name: option, value: value, minimum: minimum)
        }

        return integer
    }

    func booleanValue(for name: String, short shortName: String? = nil) throws -> Bool? {
        guard let match = optionValue(for: name, short: shortName) else {
            return nil
        }

        let (option, value) = match
        switch value.lowercased() {
        case "true":
            return true
        case "false":
            return false
        default:
            throw CommandError.invalidOptionValue(
                name: option,
                value: value,
                allowed: ["true", "false"]
            )
        }
    }

    /// Resolves CLI-style values into the provider-neutral accommodation preference.
    func bedOrCouchettePreferenceValue(for name: String) throws -> TransitBedOrCouchettePreference? {
        guard let match = optionValue(for: name) else {
            return nil
        }

        let (option, value) = match
        switch value.lowercased() {
        case "no-limitation":
            return .noLimitation
        case "use":
            return .use
        case "do-not-use":
            return .doNotUse
        default:
            throw CommandError.invalidOptionValue(
                name: option,
                value: value,
                allowed: ["no-limitation", "use", "do-not-use"]
            )
        }
    }

    /// Combines repeated mode values under one operation and rejects mutually exclusive operations.
    func transportModeFilter(for name: String) throws -> TransitConnectionTransportModeFilter? {
        let values = values(for: name)
        guard !values.isEmpty else { return nil }

        let allowed = TransitConnectionTransportModeFilterOperation.allCases.flatMap { operation in
            TransitConnectionTransportMode.allCases.map {
                "\(operation.rawValue):\($0.connectionCommandValue)"
            }
        }
        let rules = try values.map { value -> (
            operation: TransitConnectionTransportModeFilterOperation,
            mode: TransitConnectionTransportMode
        ) in
            let components = value.split(separator: ":", maxSplits: 1).map(String.init)
            guard components.count == 2,
                  let operation = TransitConnectionTransportModeFilterOperation(
                    rawValue: components[0].lowercased()
                  ),
                  let mode = TransitConnectionTransportMode.connectionCommandMode(for: components[1])
            else {
                throw CommandError.invalidOptionValue(
                    name: name,
                    value: value,
                    allowed: allowed
                )
            }
            return (operation, mode)
        }
        let operation = rules[0].operation
        guard rules.allSatisfy({ $0.operation == operation }) else {
            throw CommandError.conflictingOptions(
                "--transport-mode only",
                "--transport-mode exclude"
            )
        }
        return TransitConnectionTransportModeFilter(
            operation: operation,
            modes: rules.map(\.mode)
        )
    }

    /// Combines repeated names under one operation for the selected list.
    func nameFilter(
        for option: String, allowedValues: [String] = ["only:<name>", "exclude:<name>"]
    ) throws -> TransitConnectionNameFilter? {
        let values = values(for: option)
        guard !values.isEmpty else { return nil }

        let rules = try values.map { value -> (operation: TransitConnectionFilterOperation, name: String) in
            let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let operation = TransitConnectionFilterOperation(rawValue: parts[0].lowercased()),
                  !parts[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw CommandError.invalidOptionValue(
                    name: option,
                    value: value,
                    allowed: allowedValues
                )
            }
            return (operation, String(parts[1]))
        }
        let operation = rules[0].operation
        guard rules.allSatisfy({ $0.operation == operation }) else {
            throw CommandError.conflictingOptions("\(option) only", "\(option) exclude")
        }
        return TransitConnectionNameFilter(operation: operation, names: rules.map(\.name))
    }

    func contains(_ name: String, short shortName: String? = nil) -> Bool {
        let names = [name, shortName].compactMap(\.self)
        return arguments.contains { argument in
            names.contains(argument)
        }
    }

    /// Returns the spelling used for the first matching option, without leaking its attached value.
    func firstOption(named names: Set<String>) -> String? {
        for argument in arguments {
            for name in names where argument == name || argument.hasPrefix("\(name)=") {
                return name
            }
        }
        return nil
    }

    func rejectUnknownOptions(allowedFlags: Set<String> = [], allowedValueOptions: Set<String>) throws {
        var valueExpectedBy: String?

        for argument in arguments {
            if let option = valueExpectedBy {
                let looksLikeOption = argument.hasPrefix("-") && argument.count > 1
                    && !argument.dropFirst().allSatisfy(\.isNumber)
                if argument.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || looksLikeOption {
                    throw CommandError.missingOptionValue(option)
                }

                valueExpectedBy = nil
                continue
            }

            guard argument.hasPrefix("-") else {
                continue
            }

            if let equalsIndex = argument.firstIndex(of: "=") {
                let option = String(argument[..<equalsIndex])
                if !allowedValueOptions.contains(option) {
                    throw CommandError.unknownOption(option)
                }
                let value = argument[argument.index(after: equalsIndex)...]
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw CommandError.missingOptionValue(option)
                }
                continue
            }

            if allowedValueOptions.contains(argument) {
                valueExpectedBy = argument
                continue
            }

            if !allowedFlags.contains(argument) {
                throw CommandError.unknownOption(argument)
            }
        }

        if let option = valueExpectedBy {
            throw CommandError.missingOptionValue(option)
        }
    }

    /// Only explicit flags conflict. Either flag can override the command's default.
    func isArrivalTimeMode(defaultArrival: Bool = false) throws -> Bool {
        let arrival = contains("--arrival", short: "-a")
        let departure = contains("--departure", short: "-p")

        guard !(arrival && departure) else {
            throw CommandError.conflictingOptions("--arrival", "--departure")
        }

        return arrival || (defaultArrival && !departure)
    }

    func outputFormat(for command: String) throws -> OutputFormat {
        let format = try OutputFormat.resolve(value(for: "--format", short: "-o"))
        if format == .ics && command != "detail" {
            throw CommandError.unsupportedOutputFormat(format: "iCal", command: command)
        }
        return format
    }

    func timetable(dataSource: any TransitDataSource) throws -> TransitTimetable {
        try dataSource.resolveTimetableArgument(value(for: "--timetable", short: "-T"))
    }

    private func optionValue(for longName: String, short shortName: String? = nil) -> (name: String, value: String)? {
        for index in arguments.indices {
            let argument = arguments[index]
            let names = [longName, shortName].compactMap(\.self)

            for name in names {
                if argument == name, arguments.indices.contains(index + 1) {
                    return (name, arguments[index + 1])
                }

                if argument.hasPrefix("\(name)=") {
                    return (name, String(argument.dropFirst(name.count + 1)))
                }
            }
        }

        return nil
    }
}
