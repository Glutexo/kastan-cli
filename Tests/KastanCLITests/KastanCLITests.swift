import Foundation
import Kastan
import Testing
@testable import KastanCommandLine

@Test(arguments: ["cs", "en"], [40, 60, 80])
func bareInvocationShowsTheCommandOverview(language: String, width: Int) async throws {
    let runner = CommandRunner(
        client: MockIDOSClient(), preferredLanguageIdentifiers: [language], environment: ["COLUMNS": String(width)]
    )
    guard case .success(let output) = await runner.run([], executableName: "kastan-cli") else {
        Issue.record("Expected the command overview on a bare invocation")
        return
    }

    let help = await runner.run(["--help"], executableName: "kastan-cli")
    guard case .success(let helpOutput) = help else {
        Issue.record("Expected root help")
        return
    }
    let heading = language == "cs" ? "📚 Příkazy" : "📚 Commands"
    let start = try #require(helpOutput.range(of: heading + "\n")?.lowerBound)
    let commandList = helpOutput[start...].components(separatedBy: "\n\n").prefix(3).joined(separator: "\n\n")
    let hints = try #require(output.components(separatedBy: "\n\n").last)
    let expectedHints = language == "cs"
        ? [
            "❓ Nápověda",
            "kastan-cli --help Přehled příkazů a obecné volby",
            "kastan-cli <příkaz> --help Použití a volby daného příkazu",
        ]
        : [
            "❓ Help",
            "kastan-cli --help Commands and general options",
            "kastan-cli <command> --help Command syntax and options",
        ]

    #expect(output.hasPrefix("🌰 Kaštan\n\n"))
    #expect(output.contains(commandList))
    #expect(hints.split(whereSeparator: \.isWhitespace).joined(separator: " ") == expectedHints.joined(separator: " "))
    #expect(output.ranges(of: "--help").count == 2)
    #expect(!output.contains("--version"))
    #expect(output.split(separator: "\n").allSatisfy { $0.count <= width })
}

@Test(arguments: [
    ["timetables", "--format"],
    ["timetables", "--format="],
    ["timetables", "--format", " "],
    ["timetables", "--format", "--unknown"],
])
func commandRejectsMissingOptionValues(arguments: [String]) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    guard case .failure(let message) = await runner.run(arguments) else {
        Issue.record("Expected an error for \(arguments)")
        return
    }

    #expect(message.contains("Missing value for --format."))
}

@Test(arguments: [
    ["suggest", "Praha"],
    ["suggest", "--stations-only", "Praha"],
    ["connections", "Praha", "Brno"],
    ["departures", "Praha"],
    ["arrivals", "Praha"],
], ["0", "-1", "many"])
func queryCommandsRequirePositiveLimits(command: [String], value: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    guard case .failure(let message) = await runner.run(command + ["-l", value]) else {
        Issue.record("Expected an error for \(command) with limit \(value)")
        return
    }

    #expect(message.contains("Invalid -l: \(value). Use an integer of at least 1."))
}

@Test func invalidRouteShorthandUsesTheRequestedErrorFormat() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient())
    guard case .failure(let output) = await runner.run(["one", "two", "three", "--format=json"]) else {
        Issue.record("Expected an error for an invalid route shorthand")
        return
    }

    let json = try jsonDictionary(output)
    #expect(json["error"] as? String == "Unknown command: one. Run kastan --help for usage.")
}

@Test(arguments: ["cs", "en"], [40, 60, 80])
func rootHelpListsCommandsAndSharedOptions(language: String, width: Int) async {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": String(width)])
    let help = await runner.output(for: ["--help", "--language", language])
    let commandList = language == "cs" ? "📚 Příkazy" : "📚 Commands"
    let commandHint = language == "cs" ? "kastan <příkaz> --help" : "kastan <command> --help"

    #expect(help.contains(commandList))
    #expect(!help.contains("\n  stations ") && !help.contains("\n  stations\n"))
    let unwrapped = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(unwrapped.contains(commandHint))
    #expect(unwrapped.contains(language == "cs" ? "kastan žr <odkud> <kam>" : "kastan žr <from> <to>"))
    #expect(unwrapped.contains("kastan timetables"))
    let commandRows = help.components(separatedBy: "\n")
        .drop(while: { $0 != commandList }).dropFirst()
        .prefix(while: { $0.isEmpty || $0.hasPrefix("  ") })
        .filter { !$0.hasPrefix("    ") }
        .map { $0.split(separator: " ").first.map(String.init) ?? "" }
    #expect(commandRows == [
        "connections", "departures", "arrivals", "station-timetables", "",
        "timetables", "suggest", "detail", "calendar", "delay-history", "",
        "aliases", "",
    ])
    let lines = help.split(separator: "\n")
    let options = lines.filter { $0.hasPrefix("  -") }.compactMap { line in
        line.split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("--") }
    }
    #expect(options == ["--help", "--version", "--language,", "--source", "--format", "--plain"])
    #expect(!help.contains("ics —"))
    #expect(!help.contains("--timetable"))
    #expect(!help.contains("--detail"))
    #expect(lines.allSatisfy { $0.count <= width })
}


private let calendarReference = "v:0-74552-18.06.2026@12:04:00"

private func serviceCalendarRunner(stops: [TransitServiceStop] = []) -> CommandRunner {
    englishCommandRunner(client: MockIDOSClient(
        loadDateLimits: { service, language in
            #expect(service.timetable.slug == "vlaky")
            #expect(service.name == (language == .czech ? "Vlak" : "Train"))
            var calendar = Calendar(identifier: .gregorian)
            let zone = try #require(TimeZone(identifier: "Pacific/Auckland"))
            calendar.timeZone = zone
            let start = try #require(TransitDate(year: 2026, month: 6, day: 29).date(in: calendar))
            let states: [TransitServiceDateLimits.DayStatus] = [.runs, .doesNotRun, .informationUnavailable]
            let days = try states.enumerated().map { index, status in
                let date = try #require(calendar.date(byAdding: .day, value: index, to: start))
                return TransitServiceDateLimits.Day(date: date, status: status)
            }
            return TransitServiceDateLimits(referenceDate: start, days: days, timeZone: zone)
        },
        loadServiceDetail: { id, timetable, language in
            #expect(id == "vlaky:0-74552-18.06.2026 12:04:00" || id == "0-74552-18.06.2026 12:04:00")
            #expect(timetable.slug == "vlaky")
            return TransitServiceDetail(
                id: id, timetable: timetable, name: language == .czech ? "Vlak" : "Train",
                stops: stops, information: ["jede v X"]
            )
        }
    ))
}

@Test(arguments: [
    [calendarReference], ["0-74552-18.06.2026 12:04:00", "-T", "v"],
])
func serviceDetailPrintsUsableCalendarCommandOnlyWithDetailFlag(input: [String]) async throws {
    let runner = serviceCalendarRunner()
    let args = ["detail"] + input
    let compact = await runner.output(for: args)
    let verbose = await runner.output(for: args + ["--verbose"])
    #expect(!compact.contains("kastan calendar"))
    #expect(!verbose.contains("kastan calendar"))
    let linked = await runner.output(for: args + ["--detail"])
    #expect(linked.contains("   📅 jede v X\n      \u{001B}[36mkastan calendar vlaky:0-74552-18.06.2026@12:04:00\u{001B}[0m"))
    let plain = await runner.output(for: args + ["--detail", "--plain"])
    let line = try #require(plain.split(separator: "\n").first { $0.contains("kastan calendar") })
    #expect(line == "      kastan calendar vlaky:0-74552-18.06.2026@12:04:00 --plain")
    let calendar = await runner.output(for: line.split(separator: " ").dropFirst().map(String.init))
    #expect(calendar.contains("Operating calendar · Train"))
    #expect(calendar.contains("Today, "))
    #expect(!calendar.contains("\u{001B}"))
    #expect(!plain.contains("\u{001B}"))
}

@Test(arguments: ["text", "markdown", "html", "json"])
func serviceCommandsUseTheSameStyleAndRespectPlainOutput(format: String) async {
    let runner = serviceCalendarRunner()
    let args = ["detail", calendarReference, "-o", format]
    let compact = await runner.output(for: args + ["-v"])
    let linked = await runner.output(for: args + ["--detail"])
    let plain = await runner.output(for: args + ["--detail", "--plain"])
    if format == "json" {
        #expect(compact == linked)
        #expect(plain == linked)
        #expect(!linked.contains("kastan "))
        return
    }
    #expect(!linked.contains("🔗"))
    for action in ["detail", "calendar"] {
        let line = "kastan \(action) vlaky:0-74552-18.06.2026@12:04:00"
        #expect(!compact.contains(line))
        #expect(linked.contains(line))
        #expect(plain.contains(line + " --plain"))
        if format == "text" {
            #expect(linked.contains("\u{001B}[36m\(line)\u{001B}[0m"))
        } else {
            #expect(linked.contains("<code>\(line)</code>"))
        }
    }
}

@Test(arguments: ["odis:2-6919-17.12.2026@14:53:00", "odis:2-6919-17.12.2026 14:53:00"])
func verboseServiceDetailPrintsCalendarOnlyOnceBelowLastRule(input: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        TransitServiceDetail(id: id, timetable: timetable, name: "Bus 37", stops: [],
                             information: ["jede v X", "nejede v sobotu", "Další informace"])
    }))
    let args = ["detail", input, "-v", "--detail", "--plain", "--language", "cs"]
    guard case .success(let output) = await runner.run(args, executableName: "kaštan") else {
        Issue.record("Expected a service detail")
        return
    }
    #expect(output.contains("""
       jede v X
       nejede v sobotu
          kaštan calendar odis:2-6919-17.12.2026@14:53:00 --plain
       Další informace
    """))
    #expect(output.components(separatedBy: "kaštan calendar").count == 2)
}

@Test func calendarShowsTheSelectedMonthAndSummarizesTodayAcrossNewYear() throws {
    let zone = try #require(TimeZone(identifier: "Europe/Prague"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let now = try #require(TransitDate(year: 2027, month: 1, day: 1).date(in: calendar))
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: now))
    let limits = TransitServiceDateLimits(referenceDate: yesterday, days: [
        .init(date: yesterday, status: .doesNotRun), .init(date: now, status: .runs),
    ], timeZone: zone)
    let localization = Localization(language: .czech)
    func display(_ date: String, detail: Bool = false) -> String {
        let service = TransitServiceDetail(
            id: "vlaky:0-74552-\(date) 12:04:00", timetable: IDOSTimetable.defaultTimetable, name: "Vlak", stops: []
        )
        return ServiceCalendar(service: service, limits: limits, date: nil, allMonths: false, now: now)
            .display(localization: localization, emphasize: { "**\($0)**" }, dayCommand: { day in
                detail ? "command -d \(day.day).\(day.month).\(day.year)" : nil
            })
    }
    let otherDay = display("31.12.2026")
    #expect(otherDay.hasSuffix("📍 Dnes, **1. ledna 2027** · jede\n📅 Vybraný den, **31. prosince 2026** · nejede"))
    #expect(otherDay.contains("prosinec 2026"))
    #expect(otherDay.contains("**[31]−**"))
    #expect(!otherDay.contains("leden 2027"))
    let sameDay = display("01.01.2027")
    #expect(sameDay.contains("leden 2027"))
    #expect(!sameDay.contains("prosinec 2026"))
    #expect(sameDay.contains("**[1]+**"))
    #expect(!sameDay.contains("(1)"))
    #expect(sameDay.hasSuffix("📍 Dnes, **1. ledna 2027** · jede"))
    #expect(!sameDay.contains("Vybraný den"))
    #expect(display("01.01.2027", detail: true) == sameDay + "\n   command -d 1.1.2027")
    let linked = display("31.12.2026", detail: true)
    #expect(linked.hasSuffix("""
    📍 Dnes, **1. ledna 2027** · jede
       command -d 1.1.2027
    📅 Vybraný den, **31. prosince 2026** · nejede
       command -d 31.12.2026
    """))
    #expect(display("30.12.2026").hasSuffix("📅 Vybraný den, **30. prosince 2026** · údaj není k dispozici"))
    let missingMonth = display("01.02.2027")
    #expect(missingMonth.contains("Pro vybraný měsíc nejsou k dispozici údaje."))
    #expect(missingMonth.contains("📍 Dnes, **1. ledna 2027** · jede"))
    #expect(!missingMonth.contains("leden 2027"))
}

@Test func calendarBracketsPreserveWeekdayColumnsWithAndWithoutEmphasis() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Prague"))
    let days = try (1...14).map { day in
        let date = try #require(TransitDate(year: 2026, month: 6, day: day).date(in: calendar))
        return TransitServiceDateLimits.Day(date: date, status: day == 13 ? .doesNotRun : .runs)
    }
    let limits = TransitServiceDateLimits(referenceDate: days[0].date, days: days, timeZone: calendar.timeZone)
    let service = TransitServiceDetail(
        id: "vlaky:0-74552-07.06.2026 12:04:00", timetable: IDOSTimetable.defaultTimetable, name: "Vlak", stops: []
    )
    let grid = ServiceCalendar(service: service, limits: limits, date: nil, allMonths: false, now: days[12].date)
    let plain = grid.display(localization: Localization(language: .czech, isPlain: true), emphasize: { $0 })
    let styled = grid.display(localization: Localization(language: .czech), emphasize: { "**\($0)**" })
    #expect(plain.contains("""
     Po    Út    St    Čt    Pá    So    Ne
      1+    2+    3+    4+    5+    6+   [7]+
      8+    9+   10+   11+   12+  (13)−  14+
    """))
    #expect(styled.contains("**[7]+**"))
    #expect(styled.replacingOccurrences(of: "**", with: "") == plain)
}

@Test(arguments: ["text", "markdown", "html"])
func operatingCalendarDefaultsToSelectedMonthAndYear(format: String) async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
    let start = try #require(TransitDate(year: 2026, month: 6, day: 1).date(in: calendar))
    let next = try #require(calendar.date(byAdding: .month, value: 1, to: start))
    let previousYear = try #require(calendar.date(byAdding: .year, value: -1, to: start))
    let limits = TransitServiceDateLimits(referenceDate: previousYear, days: [
        .init(date: previousYear, status: .doesNotRun),
        .init(date: start, status: .runs),
        .init(date: next, status: .informationUnavailable),
    ], timeZone: calendar.timeZone)
    let runner = englishCommandRunner(client: MockIDOSClient(
        loadDateLimits: { _, _ in limits },
        loadServiceDetail: { id, timetable, _ in
            TransitServiceDetail(id: id, timetable: timetable, name: "Train", stops: [])
        }
    ))
    let args = ["calendar", calendarReference, "-o", format, "--plain"]
    let output = await runner.output(for: args)
    #expect(output.contains("June 2026"))
    #expect(!output.contains("June 2025"))
    #expect(!output.contains("July 2026"))
    #expect(output.contains("Mo    Tu    We    Th    Fr    Sa    Su"))
    #expect(output.contains(" 1+"))
    #expect(!output.contains(" 1−"))
    #expect(!output.contains(" 1?"))
    let full = await runner.output(for: args + ["--verbose"])
    #expect(full.contains(" 1−"))
    #expect(full.contains(" 1+"))
    #expect(full.contains(" 1?"))
}

@Test(arguments: ["text", "markdown", "html"])
func calendarOnlyShowsTheRouteAndLegendInVerboseOutput(format: String) async {
    let runner = serviceCalendarRunner(stops: [
        .init(name: "Praha & okolí"), .init(name: "Pardubice"), .init(name: "Brno <hl.n.>"),
    ])
    let args = ["calendar", calendarReference, "--language", "cs", "--plain", "-o", format]
    let compact = await runner.output(for: args)
    #expect(compact.contains("Kalendář provozu · Vlak"))
    #expect(!compact.contains("Vlaky"))
    #expect(!compact.contains("Praha"))
    #expect(!compact.contains("+ jede"))
    #expect(!compact.contains("[ ] vybraný den"))

    let verbose = await runner.output(for: args + ["--verbose"])
    let route = format == "text"
        ? "Vlaky · Praha & okolí → Brno <hl.n.>"
        : "Vlaky · Praha &amp; okolí → Brno &lt;hl.n.&gt;"
    let heading = format == "html"
        ? "Kalendář provozu · Vlak</h1>\n<p>\(route)</p>"
        : "Kalendář provozu · Vlak\n\(route)"
    #expect(verbose.contains(heading))
    #expect(!verbose.contains("Pardubice"))
    let legend = "+ jede   − nejede   ? údaj není k dispozici\n[ ] vybraný den   ( ) dnes"
    #expect(verbose.components(separatedBy: legend).count == 2)

    let single = await runner.output(for: args + ["-v", "-d", "30.6.2026"])
    #expect(single.contains(heading))
    #expect(single.contains("30. června 2026 · nejede"))
    #expect(!single.contains("+ jede"))
    #expect(!single.contains("[ ] vybraný den"))
}

@Test(arguments: ["text", "markdown", "html"])
func verboseOperatingCalendarShowsProviderMonthsAndWeekdays(format: String) async {
    let args = ["calendar", "-v", calendarReference, "-o", format]
    let output = await serviceCalendarRunner().output(for: args + ["--plain"])
    #expect(output.contains("Today, "))
    #expect(!output.contains("<strong>"))
    #expect(!output.contains("\u{001B}"))
    #expect(output.contains("Operating calendar · Train"))
    #expect(!output.contains("📅"))
    #expect(output.contains("June 2026"))
    #expect(output.contains("July 2026"))
    #expect(output.contains("29+   30−"))
    #expect(output.contains("Mo    Tu    We    Th    Fr    Sa    Su\n              1?"))
    #expect(output.contains("? information unavailable"))
    #expect(output.contains("[ ] selected day   ( ) today"))
    #expect(output.contains("Trains"))
    #expect(!output.contains("Trains ·"))
}

@Test func operatingCalendarEmphasizesOnlyTheDatedRunAcrossMonths() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(
        loadDateLimits: { _, _ in
            var calendar = Calendar(identifier: .gregorian)
            let zone = try #require(TimeZone(identifier: "Europe/Prague"))
            calendar.timeZone = zone
            let dates = try [6, 7].map { month in
                try #require(TransitDate(year: 2026, month: month, day: 17).date(in: calendar))
            }
            return TransitServiceDateLimits(
                referenceDate: dates[0], days: dates.map { .init(date: $0, status: .runs) }, timeZone: zone
            )
        },
        loadServiceDetail: { id, timetable, _ in
            TransitServiceDetail(id: id, timetable: timetable, name: "Bus 37", stops: [])
        }
    ))
    let args = ["calendar", "odis:2-6919-17.07.2026@14:53:00", "--verbose"]
    let colored = await runner.output(for: args)
    let plain = await runner.output(for: args + ["--plain"])
    let bold = "\u{001B}[1m[17]+\u{001B}[0m"
    #expect(colored.contains("\u{001B}[32m" + bold))
    #expect(colored.components(separatedBy: bold).count == 2)
    #expect(plain.range(of: "June 2026") != nil)
    #expect(colored.components(separatedBy: "July 2026").last?.contains(bold) == true)
    #expect(plain.components(separatedBy: "[17]+").count == 2)
    #expect(plain.components(separatedBy: "July 2026").last?.contains("[17]+") == true)
    #expect(!plain.contains("\u{001B}"))
    for format in ["markdown", "html"] {
        let output = await runner.output(for: args + ["-o", format])
        #expect(output.components(separatedBy: "<strong>[17]+</strong>").count == 2)
        #expect(!output.contains("\u{001B}"))
    }
    let json = try jsonDictionary(await runner.output(for: args + ["-o", "json"]))
    #expect(Set(json.keys) == ["serviceID", "name", "timetable", "days"])
}

@Test func operatingCalendarColorsMatchMarkersWithoutChangingLayout() async {
    let runner = serviceCalendarRunner()
    let args = ["calendar", calendarReference, "-v"]
    let colored = await runner.output(for: args)
    let plain = await runner.output(for: ["--plain"] + args)
    #expect(colored.contains("\u{001B}[32m+ runs\u{001B}[0m"))
    #expect(colored.contains("\u{001B}[31m− does not run\u{001B}[0m"))
    #expect(colored.contains("\u{001B}[90m? information unavailable\u{001B}[0m"))
    #expect(colored.contains("\u{001B}[32m29+\u{001B}[0m   \u{001B}[31m30−\u{001B}[0m"))
    #expect(colored.contains("\u{001B}[90m1?\u{001B}[0m"))
    #expect(colored.contains("📍 Today, \u{001B}[1m"))
    #expect(!plain.contains("\u{001B}"))
    #expect(!plain.contains("📍"))
    let grid = colored.components(separatedBy: "\n\n").dropFirst().dropLast().joined(separator: "\n\n")
    let plainGrid = plain.components(separatedBy: "\n\n").dropFirst().dropLast().joined(separator: "\n\n")
    #expect(grid.replacingOccurrences(of: "\u{001B}\\[[0-9]+m", with: "", options: .regularExpression) == plainGrid)
}

@Test(arguments: [
    "connections", "arrivals", "departures", "timetables", "suggest", "station-timetables",
    "detail", "calendar", "delay-history", "aliases",
])
func allCommandsOfferPlainOutput(command: String) async {
    let help = await englishCommandRunner(client: MockIDOSClient()).output(for: [command, "--plain", "--help"])
    #expect(help.contains("--plain"))
    #expect(help.hasPrefix("Usage:"))
    #expect(!help.contains("--no-color"))
    #expect(!help.contains("--no-emoji"))
    #expect(!help.contains("Unknown option"))
}

@Test(arguments: [
    ("29.6.2026", "runs"), ("2026-06-30", "doesNotRun"),
    ("1.7.2026", "informationUnavailable"), ("2027-01-01", "informationUnavailable"),
])
func operatingCalendarChecksOneCivilDay(date: String, status: String) async throws {
    let output = await serviceCalendarRunner().output(for: ["calendar", calendarReference, "-d", date, "-o", "json"])
    let json = try jsonDictionary(output)
    #expect(json["serviceID"] as? String == "vlaky:0-74552-18.06.2026 12:04:00")
    let days = try #require(json["days"] as? [[String: Any]])
    #expect(days.count == 1)
    #expect(days.first?["status"] as? String == status)
}

@Test(arguments: ["text", "markdown", "html", "json"])
func calendarDetailCommandsCheckDatesWithoutChangingTheRun(format: String) async throws {
    let runner = serviceCalendarRunner()
    let args = ["calendar", calendarReference, "-o", format]
    let ordinary = await runner.output(for: args)
    let linked = await runner.output(for: args + ["--detail"])
    let verbose = await runner.output(for: args + ["-v"])
    let plain = await runner.output(for: args + ["--detail", "--plain", "-v"])
    if format == "json" {
        #expect(ordinary == linked)
        #expect(ordinary == plain)
        return
    }
    let command = "kastan calendar vlaky:0-74552-18.06.2026@12:04:00 -d "
    #expect(!ordinary.contains(command))
    #expect(!verbose.contains(command))
    #expect(plain.contains(command + "18.6.2026 --plain"))
    if format == "text" {
        #expect(linked.contains("\u{001B}[36m\(command)18.6.2026\u{001B}[0m"))
        let line = try #require(plain.split(separator: "\n").first { $0.contains(command + "18.6.2026") })
        let result = await runner.output(for: line.split(separator: " ").dropFirst().map(String.init))
        #expect(result.contains("Thursday, June 18, 2026"))
        #expect(!result.contains(command))
    } else {
        #expect(linked.contains("<code>\(command)18.6.2026</code>"))
    }
}

@Test func operatingCalendarSupportsRawIDsAndCzechSingleDayResults() async throws {
    let runner = serviceCalendarRunner()
    let args = ["calendar", "0-74552-18.06.2026 12:04:00", "-T", "v", "--language", "cs"]
    let output = await runner.output(for: args + ["--date=30.6.2026"])
    let verbose = await runner.output(for: args + ["--date=30.6.2026", "--verbose"])
    #expect(verbose.contains("Kalendář provozu · Vlak\nVlaky\n\n"))
    #expect(!verbose.contains("→"))
    #expect(!verbose.contains("[ ] vybraný den"))
    #expect(output.contains("Kalendář provozu · Vlak"))
    #expect(output.contains("30. června 2026\u{001B}[0m · \u{001B}[31mnejede\u{001B}[0m"))
    #expect(output.contains("\u{001B}[1múterý 30. června 2026\u{001B}[0m"))
    let unstyled = await runner.output(for: args + ["--date=30.6.2026", "--plain"])
    #expect(unstyled == "Kalendář provozu · Vlak\n\núterý 30. června 2026 · nejede")
    let linked = await runner.output(for: args + ["--date=30.6.2026", "--plain", "--detail"])
    #expect(linked.hasPrefix(unstyled + "\n   kastan calendar vlaky:0-74552-18.06.2026@12:04:00 -d 30.6.2026 --plain"))
    let jsonOutput = await runner.output(for: args + ["-o", "json"])
    let verboseJSON = await runner.output(for: args + ["-o", "json", "-v"])
    #expect(verboseJSON == jsonOutput)
    let json = try jsonDictionary(jsonOutput)
    let days = try #require(json["days"] as? [[String: Any]])
    #expect(days.compactMap { $0["status"] as? String } == ["runs", "doesNotRun", "informationUnavailable"])
    #expect((days.first?["date"] as? [String: Int]) == ["year": 2026, "month": 6, "day": 29])
}

@Test(arguments: [
    [], ["v:abc.123"], [calendarReference, "-T", "v"], [calendarReference, "-d"],
    [calendarReference, "-d", "29.2.2026"], [calendarReference, "-d", "2026-13-01"],
    [calendarReference, "-o", "ics"], [calendarReference, "--whole-week"],
])
func operatingCalendarRejectsInvalidRequests(arguments: [String]) async {
    let runner = serviceCalendarRunner()
    guard case .failure = await runner.run(["calendar"] + arguments, executableName: "kastan") else {
        Issue.record("Expected an invalid calendar request to fail")
        return
    }
}

@Test func operatingCalendarReportsMissingProviderCalendar() async {
    let runner = englishCommandRunner(client: MockIDOSClient(expectedServiceTimetable: "vlaky"))
    let output = await runner.output(for: ["calendar", calendarReference, "-d", "30.6.2026"])
    #expect(output.contains("IDOS did not provide operating-day data"))
}

@Test(arguments: ["text", "markdown", "html", "json"])
func delayHistoryCommandRendersEachLegAndShowsMissingValues(format: String) async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(loadDelayHistory: { reference, language in
        #expect(reference.compact == "vlaky:abc.123")
        #expect(language == .czech)
        return [
            .init(number: 1, status: .available, history: .init(
                departureStop: "Frýdek-Místek", arrivalStop: "Veřovice & okolí",
                days: [.init(date: "7.12. po", departureDelay: nil, arrivalDelay: 0)]
            )),
            .init(number: 2, status: .unavailable, history: nil),
            .init(number: 3, status: .failed, history: nil),
        ]
    }))
    let output = await runner.output(for: [
        "delay-history", "https://idos.cz/en/vlaky/spojeni/prehled/?p=abc.123", "--language", "cs", "--format", format,
    ])
    let shortcut = await runner.output(for: ["delay-history", "v:abc.123", "--language", "cs", "--format", format])
    #expect(shortcut == output)
    if format == "json" {
        let report = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        #expect(report["reference"] as? String == "vlaky:abc.123")
        let legs = try #require(report["legs"] as? [[String: Any]])
        #expect(legs.compactMap { $0["status"] as? String } == ["available", "unavailable", "failed"])
        let history = try #require(legs.first?["history"] as? [String: Any])
        #expect(history["arrivalStop"] as? String == "Veřovice & okolí")
        let days = try #require(history["days"] as? [[String: Any]])
        #expect(days.first?["date"] as? String == "7.12. po")
        #expect(days.first?["departureDelay"] == nil)
        #expect(days.first?["arrivalDelay"] as? Int == 0)
    } else {
        for fragment in ["Přehled zpoždění (Vlaky)", "Frýdek-Místek → Veřovice", "Datum", "Odjezd", "Příjezd",
                         "pondělí 7. prosince", "0 min", "—", "Úsek 2", "Úsek 3", "nepodařilo načíst"] {
            #expect(output.contains(fragment))
        }
        if format == "html" || format == "markdown" {
            #expect(output.contains("Veřovice &amp; okolí"))
        }
        if format == "markdown" {
            #expect(output.contains("| pondělí 7. prosince | — | 0 min |"))
        }
    }
}

@Test(arguments: ["cs", "en"], [false, true])
func delayHistoryLocalizesTimeouts(language: String, wrapped: Bool) async {
    let runner = englishCommandRunner(client: MockIDOSClient(loadDelayHistory: { _, _ in
        if wrapped {
            throw IDOSError.networkUnavailable("The request timed out.")
        }
        throw URLError(.timedOut, userInfo: [NSLocalizedDescriptionKey: "The request timed out."])
    }))
    let output = await runner.output(for: ["delay-history", "vlaky:abc.123", "--language", language])
    let expected = language == "cs"
        ? "❌ Chyba: Vypršel časový limit požadavku."
        : "❌ Error: The request timed out."
    #expect(output == expected)
}

@Test func systemAndProviderErrorsUseTheRequestedLanguage() async throws {
    let foreignMessage = "Raw system or provider message."
    let examples: [(any Error & Sendable, String)] = [
        (URLError(.notConnectedToInternet), "Zařízení není připojeno k internetu."),
        (URLError(.cannotFindHost), "Server se nepodařilo najít."),
        (URLError(.cannotConnectToHost), "Nepodařilo se připojit k serveru."),
        (URLError(.networkConnectionLost), "Spojení se serverem bylo přerušeno."),
        (URLError(.serverCertificateUntrusted), "Nepodařilo se navázat zabezpečené spojení se serverem."),
        (URLError(.badServerResponse), "Server vrátil neplatnou odpověď."),
        (URLError(.cancelled), "Operace byla zrušena."),
        (CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: "/test/aliases.json"]),
         "K souboru chybí oprávnění ke čtení. (/test/aliases.json)"),
        (IDOSError.networkUnavailable(foreignMessage), "Síťový požadavek selhal. Zkontrolujte připojení k internetu."),
        (IDOSError.serviceDetailUnavailable(foreignMessage), "IDOS nemohl načíst detail tohoto spoje."),
        (IDOSError.emailSendingFailed(foreignMessage), "IDOS nedokázal odeslat spojení e-mailem."),
        (TransitDataSourceError.unsupported(.connections, source: .idos), "Zdroj IDOS tuto operaci nepodporuje."),
        (NSError(domain: "ExampleError", code: 42, userInfo: [NSLocalizedDescriptionKey: foreignMessage]),
         "Operace selhala (ExampleError, kód 42)."),
    ]

    for (error, expected) in examples {
        let runner = englishCommandRunner(client: MockIDOSClient(loadDelayHistory: { _, _ in throw error }))
        let output = await runner.output(for: ["delay-history", "vlaky:abc.123", "--language", "cs", "--format", "json"])
        let json = try jsonDictionary(output)
        #expect(json["error"] as? String == expected)
    }
}

@Test func corruptAliasFilesReportTheirPathInTheRequestedLanguage() async throws {
    let file = temporaryAliasFile()
    let directory = file.fileURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("{".utf8).write(to: file.fileURL)

    let runner = englishCommandRunner(client: MockIDOSClient(), aliasFile: file)
    let output = await runner.output(for: ["aliases", "list", "--language", "cs"])
    #expect(output == "❌ Chyba: Soubor s aliasy zastávek má neplatný formát (\(file.fileURL.path)).")
}

@Test func delayHistoryHelpDocumentsTheConnectionReferenceAndRejectsCalendarExport() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let help = await runner.output(for: ["delay-history", "--help"])
    #expect(help.contains("delay-history <reference>"))
    let unwrapped = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(unwrapped.contains("connections --detail"))
    #expect(unwrapped.contains("reference after kastan detail"))
    let error = await runner.output(for: ["delay-history", "vlaky:abc.123", "--format", "ics"])
    #expect(error.hasPrefix("❌ Error:"))
    #expect(error.contains("delay-history"))
    let foreign = await runner.output(for: ["delay-history", "https://example.com/vlaky/spojeni/prehled/?p=abc.123"])
    #expect(foreign.hasPrefix("❌ Error:"))
}

@Test(arguments: ["cs", "en"], ["connections", "departures", "arrivals", "timetables"])
func idosHelpExplainsTimetableShortcuts(language: String, command: String) async {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": "40"])
    let help = await runner.output(for: [command, "--help", "--language", language])
    let text = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(text.contains("-T žr"))
    #expect(text.contains("-T 'Žďár nad Sázavou'"))
    #expect(text.contains("-T 'vla aut'"))
    #expect(text.contains("-T 'ž n s'"))
    #expect(text.contains(language == "cs" ? "-T 'Vlaky + autobusy'" : "-T 'Trains + Buses'"))
    #expect(text.contains(language == "cs" ? "žr, zr, žns, zns, žs i zs" : "žr, zr, žns, zns, žs or zs"))
    #expect(text.contains(language == "cs" ? "vm a kno" : "vm and kno"))
    if command != "timetables" {
        #expect(text.contains("idsjmk, jmk, brno, bm – IDS JMK / Brno"))
        let transport = language == "cs" ? "MHD" : "Urban Public Transport"
        #expect(text.contains("zdarnadsazavou, žr, žns, žs – \(transport) Žďár nad Sázavou"))
    }
}

@Test func connectionHelpShowsAllConnectionOptions() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["connections", "--help"])

    #expect(output.contains("🌰 Usage:"))
    #expect(output.contains("connections"))
    #expect(output.contains("--timetable"))
    #expect(output.contains("--arrival"))
    #expect(output.contains("--departure"))
    #expect(output.contains("--line"))
    #expect(output.contains("--via"))
    #expect(output.contains("--direct"))
    #expect(output.contains("--transport-mode"))
    #expect(!output.contains("--add-to-calendar"))
    #expect(output.contains("--verbose"))
    #expect(output.contains("--detail"))
    #expect(!output.contains("--details"))
    #expect(output.contains("kastan detail vlaky:abc.123"))
    #expect(output.contains("--max-transfers"))
    #expect(output.contains("--min-transfer-time"))
    #expect(output.contains("--max-transfer-time"))
    #expect(output.contains("--max-walking-time"))
    #expect(output.contains("--max-city-walking-time"))
    #expect(output.contains("--walk-to-nearby-stops"))
    #expect(output.contains("--same-name-walking-transfers-only"))
    #expect(output.contains("--wheelchair-accessible-connections-only"))
    #expect(output.contains("--low-floor-connections-only"))
    #expect(output.contains("--prefer-trains-over-buses"))
    #expect(output.contains("--train-connections-for-wheelchair-passengers"))
    #expect(output.contains("--train-connections-for-passengers-with-children"))
    #expect(output.contains("--connections-for-passengers-with-bicycles"))
    #expect(output.contains("--prefer-busy-routes"))
    #expect(output.contains("--bed-or-couchette-preference"))
    #expect(output.contains("--format"))
    #expect(output.contains("-T, --timetable"))
    #expect(output.contains("-o, --format"))
    #expect(output.contains("-v, --verbose"))
    #expect(output.contains("Show tariff zones"))
    #expect(!output.contains("service ID"))
    #expect(output.contains("json — structured data for scripts"))
    #expect(!output.contains("ics —"))
    #expect(output.contains("Direct connections only"))
    #expect(!output.contains("--jr"))
    #expect(output.contains("--version"))
    #expect(output.contains("--source"))
    #expect(output.contains("\n      kastan connections --help --timetable <id>\n  --version"))
    #expect(output.contains("Available sources are idos. (default: idos)"))
    #expect(output.contains("Timetable identifier supplied by the selected data source"))
    #expect(output.contains("(default: vlakyautobusymhdvse)"))
    #expect(!output.contains("IDOS URL slug"))
}

@Test(arguments: [60, 80], ["cs", "en"])
func connectionHelpGroupsOptionsAndWrapsLongEntries(width: Int, language: String) async {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": String(width)])
    let help = await runner.output(for: ["connections", "--help", "--language", language])
    let lines = help.split(separator: "\n")
    let groups = language == "cs" ? [
        "⚙️ Obecné volby", "📍 Místo, datum a čas", "🎛️ Filtry spojení", "🚶 Přestupy a chůze",
        "♿ Přístupnost", "🎒 Předvolby cestování", "📋 Výstup",
    ] : [
        "⚙️ General options", "📍 Places, date, and time", "🎛️ Connection filters", "🚶 Transfers and walking",
        "♿ Accessibility", "🎒 Travel preferences", "📋 Output",
    ]
    let defaults = language == "cs" ? [
        "Formát výsledků (výchozí: text)",
        "(výchozí: 5)",
    ] : [
        "Format of the results (default: text)",
        "(default: 5)",
    ]

    #expect(help.contains("\n      idsjmk, jmk, brno, bm – IDS JMK / Brno\n"))
    let valueDescriptions = language == "cs"
        ? ["cs — čeština", "only — Povolí jen zadané hodnoty", "use — Vyžaduje lůžko nebo lehátko",
           "Známé jízdní řády vlakyautobusymhdvse, vše, all – Všechny jízdní řády", "pid, praha, pha – Praha + PID"]
        : ["cs — Czech", "only — Allow only the listed values", "use — Require a bed or couchette",
           "Known timetables vlakyautobusymhdvse, vše, all – All timetables", "pid, praha, pha – Prague + PID"]
    for group in groups {
        #expect(help.contains("\n\n\(group)\n  "))
    }
    let unwrappedHelp = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    for description in defaults + valueDescriptions {
        #expect(unwrappedHelp.contains(description))
    }
    let reservationOption = "  --trains-without-compulsory-reservation-only <true|false>"
    #expect(help.contains("\n\(reservationOption)\n    "))
    #expect(!help.contains("[-m\n"))
    #expect(!unwrappedHelp.contains("Výchozí hodnotu určuje zdroj dat a jízdní řád."))
    #expect(!unwrappedHelp.contains("The data source supplies the default for the timetable."))
    #expect(lines.allSatisfy { $0.count <= width })
}

@Test(arguments: [40, 60, 80], ["cs", "en"])
func connectionHelpShowsTheCopyableCommand(width: Int, language: String) async {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": String(width)])
    let heading = language == "cs" ? "Od vyhledání k detailu" : "From search to connection detail"
    let exampleOutput = language == "cs" ? "Ukázkový řádek výstupu" : "Example output line"
    let instructions = language == "cs" ? "Zkopírujte a spusťte celý příkaz." : "Copy and run the entire command."
    let example = [
        heading,
        "kastan connections Praha Brno -T vlaky -l 1 --detail",
        exampleOutput,
        "kastan detail vlaky:abc.123",
        instructions,
    ].joined(separator: " ")

    for command in [[], ["connections"], ["detail"]] {
        let help = await runner.output(for: command + ["--help", "--language", language])
        let unwrapped = help.replacingOccurrences(of: "\\\n", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(unwrapped.contains("kastan 'vlaky:abc.123'"))
        #expect(unwrapped.contains("kastan 'v:abc.123'"))
        if !command.isEmpty {
            #expect(unwrapped.contains(example))
            #expect(unwrapped.contains(language == "cs" ? "znak @" : "contains @"))
        }
    }
}

@Test(arguments: [40, 60, 80], ["cs", "en"])
func calendarHelpShowsCopyableExamplesUnderTheirOptions(width: Int, language: String) async throws {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": String(width)])
    let searchHelp = await runner.output(for: ["connections", "--help", "--language", language])
    let detailHelp = await runner.output(for: ["detail", "--help", "--language", language])
    let export = language == "cs" ? "Export do souboru .ics" : "Export to an .ics file"
    let calendarImport = language == "cs" ? "Import do kalendáře na macOS" : "Import into Calendar on macOS"
    let exportCommand = "kastan detail '<reference>' --format ics > connection.ics"
    let importCommand = "kastan detail '<reference>' -c"
    let options = [
        (searchHelp, "  --detail", true, true),
        (detailHelp, "  -o, --format", true, false),
        (detailHelp, "  -c, --add-to-calendar", false, true),
    ]

    for (help, option, showsExport, showsImport) in options {
        let lines = help.split(separator: "\n")
        let start = try #require(lines.firstIndex { $0 == option || $0.hasPrefix("\(option) ") })
        let exampleLines = lines.dropFirst(start + 1).prefix { $0.hasPrefix("    ") }
        let formatted = exampleLines.joined(separator: "\n")
        let unwrapped = formatted.replacingOccurrences(of: "\\\n", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")

        #expect(unwrapped.contains("\(export) \(exportCommand)") == showsExport)
        #expect(unwrapped.contains("\(calendarImport) \(importCommand)") == showsImport)
        #expect(exampleLines.allSatisfy { $0.count <= width })
        #expect(formatted.contains(" \\\n") == (showsExport && exportCommand.count + 6 > width))
    }
}

@Test(arguments: [
    ["suggest", "--stations-only", "--limit", "--timetable", "'Frýdek-Místek (station)'"],
    ["departures", "--station", "--arrival", "--verbose"],
    ["arrivals", "--station", "-a, --arrival", "-p, --departure", "--verbose"],
    ["station-timetables", "-L, --line", "--municipality", "--whole-week",
     "--from 'Strašnická (stop)'", "--to 'Sídliště Libuš (stop)'"],
    ["calendar", "<reference|service-id>", "--date", "month of the selected day", "--verbose", "departures --detail"],
    ["detail", "<reference>", "<service-id>", "--timetable"],
    ["aliases", "aliases add", "aliases remove", "KASTAN_ALIAS_DATABASE"],
    ["timetables", "--format", "json —"],
])
func eachSubcommandHasItsOwnHelp(invocation: [String]) async throws {
    let command = try #require(invocation.first)
    let runner = englishCommandRunner(client: MockIDOSClient())
    let help = await runner.output(for: [command, "--help"])

    #expect(help.contains("\n  kastan \(command) "))
    for entry in invocation.dropFirst() {
        #expect(help.contains(entry))
    }
    #expect(!help.contains("📚 Commands"))
    #expect(!help.contains("--transport-mode"))
    #expect(help.contains("ics —") == (command == "detail"))
}

@Test(arguments: [
    ["connections", "--help"],
    ["-h", "connections"],
], ["cs", "en"])
func connectionHelpShowsOnlyUsageAndOptionsForConnections(arguments: [String], language: String) async {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": "60"])
    let help = await runner.output(for: arguments + ["--language", language])
    let usage = help.components(separatedBy: "\n\n")[0]
    let connectionGroup = language == "cs" ? "🎛️ Filtry spojení" : "🎛️ Connection filters"
    let stationGroup = language == "cs" ? "🚏 Zastávkové jízdní řády" : "🚏 Station Timetables"
    let defaultLimit = language == "cs" ? "(výchozí: 5)" : "(default: 5)"
    let station = language == "cs" ? "stanice" : "station"
    let municipality = language == "cs" ? "obec" : "municipality"
    let exampleHeading = language == "cs" ? "Příklad upřesnění typu místa v IDOSu" : "Example of a place type in IDOS"

    #expect(usage.contains("\n  kastan connections "))
    #expect(!usage.contains("  kastan departures "))
    #expect(!usage.contains("  kastan arrivals "))
    #expect(!usage.contains("  kastan station-timetables "))
    #expect(help.contains(connectionGroup))
    #expect(!help.contains(stationGroup))
    #expect(!help.contains("--station"))
    #expect(!help.contains("--municipality"))
    #expect(!help.contains("--whole-week"))
    #expect(help.contains("--line <only|exclude>:<name>"))
    #expect(help.contains("--place-type <only|exclude>:<type>"))
    #expect(help.contains(language == "cs" ? "station — Železniční stanice" : "station — Railway station"))
    #expect(help.contains("\n    \(exampleHeading)\n      --place-type only:station"))
    #expect(help.contains("\n      --from 'Frýdek-Místek (\(station))'"))
    #expect(help.contains("\n      --to 'Veřovice (\(municipality))'"))
    #expect(help.contains("\n      --via 'Frýdlant n.Ostr. (\(station))'"))
    #expect(help.contains("kastan connections --help --timetable <id>"))
    #expect(help.contains(defaultLimit))
    #expect(help.split(separator: "\n").allSatisfy { $0.count <= 60 })
}

@Test func connectionFilterHelpShowsTheViaExampleWhenViaIsAvailable() async {
    let client = MockIDOSClient(loadConnectionSearchOptions: { _, _ in
        TransitConnectionSearchOptions(options: [.via])
    })
    let runner = englishCommandRunner(client: client)
    let help = await runner.output(for: ["connections", "--help", "-T", "vlaky", "--language", "cs"])

    #expect(help.contains("\n      --via 'Frýdlant n.Ostr. (stanice)'"))
    #expect(!help.contains("--from 'Frýdek-Místek (stanice)'"))
    #expect(!help.contains("--to 'Veřovice (obec)'"))
}

@Test(arguments: ["cs", "en"], [40, 80])
func boardHelpShowsTheDefaultModeAndStationTypeExamples(language: String, width: Int) async throws {
    let runner = CommandRunner(client: MockIDOSClient(), environment: ["COLUMNS": String(width)])
    let station = language == "cs" ? "stanice" : "station"
    let example = "--station 'Frýdek-Místek (\(station))'"
    let arrival = language == "cs" ? "(výchozí: příjezd)" : "(default: arrival)"
    let departure = language == "cs" ? "(výchozí: odjezd)" : "(default: departure)"

    for command in ["departures", "arrivals"] {
        let help = await runner.output(for: [command, "--help", "--language", language])
        let text = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(text.contains("\(command) [id] station"))
        #expect(text.contains(arrival) == (command == "arrivals"))
        #expect(text.contains(departure) == (command == "departures"))
        #expect(text.contains(language == "cs" ? "(výchozí: 10)" : "(default: 10)"))
        #expect(text.contains("[--detail]"))
        #expect(help.contains("\n  --detail"))
        #expect(!text.contains(language == "cs" ? "ID spoje" : "service ID"))
        let line = try #require(help.split(separator: "\n").first {
            $0.trimmingCharacters(in: .whitespaces) == example
        })
        #expect(line.count <= width)
        #expect(help.contains("--from 'Frýdek-Místek (\(station))'"))
    }
}

@Test(arguments: ["cs", "en"])
func aliasAddHelpShowsTheStationTypeExample(language: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let help = await runner.output(for: ["aliases", "add", "--help", "--language", language])
    let station = language == "cs" ? "stanice" : "station"

    #expect(help.contains("\n      --station 'Frýdek-Místek (\(station))'"))
}

@Test(arguments: [
    ["connections", "--help", "--timetable", "pid"],
    ["-h", "connections", "-T=pid"],
], [60, 80])
func connectionHelpShowsOnlyFiltersAndModesFromTheSelectedTimetable(arguments: [String], width: Int) async {
    let client = MockIDOSClient(loadConnectionSearchOptions: { timetable, language in
        #expect(timetable.identifier == "pid")
        #expect(language == .czech)
        return TransitConnectionSearchOptions(
            options: [.onlyDirect, .transportModeFilters, .lineFilter, .minimumTransferTime],
            transportModes: [.cityTram, .cityMetro]
        )
    })
    let runner = CommandRunner(client: client, environment: ["COLUMNS": String(width)])

    let output = await runner.output(for: arguments + ["--language", "cs"])
    let unwrapped = output.split(whereSeparator: \.isWhitespace).joined(separator: " ")

    #expect(output.contains("🔎 Filtry spojení pro jízdní řád Praha + PID (pid)"))
    #expect(output.contains("\n\n🎛️ Filtry spojení\n"))
    #expect(output.contains("\n\n🚶 Přestupy a chůze\n  -M, --min-transfer-time <minutes>\n    Nejkratší doba"))
    #expect(unwrapped.contains("Hodnota -1 výslovně zvolí standard jízdního řádu."))
    #expect(output.contains("--direct"))
    #expect(output.contains("--transport-mode <only|exclude>:<mode>"))
    #expect(output.contains("--line <only|exclude>:<name>"))
    #expect(output.contains("\n    Dostupné dopravní prostředky (mode)\n"))
    #expect(output.contains("      city-tram — tramvaj"))
    #expect(output.contains("      city-metro — metro"))
    #expect(output.contains("      only — Povolí jen zadané hodnoty"))
    #expect(!output.contains("regional-train"))
    #expect(!output.contains("--carrier"))
    #expect(!output.contains("--via"))
    #expect(!output.contains("♿ Přístupnost"))
    #expect(output.split(separator: "\n").allSatisfy { $0.count <= width })
}

@Test func idosHelpReadsConcreteDefaultsFromSelectControls() {
    let html = """
        <select name="AdvancedForm.MaxChange">
          <option value="4">4</option>
          <option value="7" selected="selected">7</option>
        </select>
        <select name='AdvancedForm.MinTime'>
          <option value='-1' selected>standardní</option>
          <option value='5'>5 minut</option>
        </select>
        <select name="AdvancedForm.MaxTime">
          <option value="120" selected>2 hodiny</option>
        </select>
        <select name="AdvancedForm.MaxArcLength">
          <option value="0" disabled>nedostupná hodnota</option>
          <option value="30">30 minut</option>
          <option value="60">1 hodina</option>
        </select>
        <select name="AdvancedForm.MaxArcLengthCity">
          <option value="-1" selected>neplatné</option>
        </select>
        <select name="AdvancedForm.UseBeds">
          <option selected value="2">bez lůžka</option>
        </select>
        <select name="Unrelated">
          <option value="500" selected>jiná hodnota</option>
        </select>
        """

    #expect(IDOSHelpDefaults.values(in: html) == [
        "--max-transfers": "7",
        "--min-transfer-time": "-1",
        "--max-transfer-time": "120",
        "--max-walking-time": "30",
        "--bed-or-couchette-preference": "do-not-use",
    ])
}

@Test(arguments: AppLanguage.allCases)
func allTransportModesHaveLocalizedDescriptions(language: AppLanguage) {
    let localization = Localization(language: language)
    for mode in TransitConnectionTransportMode.allCases {
        let label = localization.connectionModeDescription(mode)
        #expect(!label.isEmpty)
        #expect(label != "help.transportMode.\(mode.connectionCommandValue)")
    }
}

@Test func connectionHelpUsesTheSelectedProvidersKnownOptions() async throws {
    let registry = try TransitDataSourceRegistry(dataSources: [
        CLIRoutingDataSource(id: .idos, timetableName: "IDOS timetable", capabilities: [.connections]),
        CLIRoutingDataSource(
            id: "regional",
            timetableName: "Regional network",
            capabilities: [.connections],
            connectionOptions: [.minimumTransferTime]
        ),
    ], defaultDataSourceID: .idos)
    let runner = CommandRunner(dataSourceRegistry: registry, preferredLanguageIdentifiers: ["en"], environment: [:])
    let arguments = ["connections", "--help", "-T", "shared"]

    let selected = await runner.output(for: arguments + ["--source", "regional"])
    let missingSource = await runner.output(for: arguments)

    #expect(selected.contains("Connection filters for Regional network (shared)"))
    #expect(selected.contains("\n\n🚶 Transfers and walking\n  -M, --min-transfer-time <minutes>\n    Minimum transfer time"))
    #expect(!selected.contains("--transport-mode"))
    #expect(missingSource.contains("More than one data source is available."))
}

@Test func connectionHelpReportsMissingTimetableAndTimetablesWithoutFilters() async {
    let runner = CommandRunner(dataSourceRegistry: .builtIn, preferredLanguageIdentifiers: ["en"], environment: [:])
    let missing = await runner.output(for: ["connections", "--help", "-T"])
    let empty = await runner.output(for: ["connections", "--help", "-T", "mock", "--source", "mock"])

    #expect(missing == "❌ Error: Missing value for -T.")
    #expect(empty.contains("Connection filters for Mock Network (mock)"))
    #expect(empty.contains("No connection filters available."))
}

@Test func connectionHelpReportsFormLoadingFailures() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(loadConnectionSearchOptions: { _, _ in
        throw IDOSError.networkUnavailable("")
    }))
    guard case .failure(let output) = await runner.run([
        "connections", "--help", "-T", "vlaky", "--format", "json",
    ]) else {
        Issue.record("Expected an error when the form could not be loaded")
        return
    }

    #expect(try jsonDictionary(output)["error"] as? String == "Network request failed. Check your internet connection.")
}

@Test func cliMapsEveryLibraryConnectionOptionToDistinctEnglishNames() {
    let names = TransitConnectionOption.allCases.flatMap(\.connectionCommandNames)

    #expect(TransitConnectionOption.allCases.allSatisfy { !$0.connectionCommandNames.isEmpty })
    #expect(Set(names).count == names.count)
    #expect(
        TransitConnectionOption.allCases.filter(\.connectionCommandTakesValue)
            == Array(TransitConnectionOption.allCases.dropFirst())
    )
    #expect(
        Set(TransitConnectionTransportMode.allCases.map(\.connectionCommandValue)).count
            == TransitConnectionTransportMode.allCases.count
    )
    #expect(TransitConnectionTransportMode.bus.connectionCommandValue == "bus")
    #expect(TransitConnectionTransportMode.ship.connectionCommandValue == "ship")
    #expect(TransitConnectionTransportMode.other.connectionCommandValue == "other")
}

@Test func sourceOptionRoutesCollidingTimetablesAcrossGlobalArgumentPositions() async throws {
    let alternateID: TransitDataSourceID = "alternate"
    let registry = try TransitDataSourceRegistry(
        dataSources: [
            CLIRoutingDataSource(id: .idos, timetableName: "IDOS shared timetable"),
            CLIRoutingDataSource(id: alternateID, timetableName: "Alternate shared timetable"),
        ],
        defaultDataSourceID: .idos
    )
    let runner = CommandRunner(
        dataSourceRegistry: registry,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let requiredSource = await runner.output(for: ["timetables"])
    let requiredSourceJSON = await runner.output(
        for: ["timetables", "--format", "json", "--language", "cs"]
    )
    let idosOutput = await runner.output(
        for: ["--source", "idos", "timetables", "--format", "json"]
    )
    let sourceBeforeCommand = await runner.output(
        for: ["--source", "alternate", "timetables", "--format", "json"]
    )
    let sourceAfterCommand = await runner.output(
        for: ["timetables", "--source", "alternate", "--format", "json"]
    )
    let sourceWithEquals = await runner.output(
        for: ["timetables", "--format", "json", "--source=alternate"]
    )
    let alternateHelp = await runner.output(for: ["--source", "alternate", "suggest", "--help"])
    let alternateCzechHelp = await runner.output(
        for: ["--source=alternate", "suggest", "--help", "--language", "cs"]
    )
    let alternateUnknownCommand = await runner.output(
        for: ["--source=alternate", "unknown", "extra", "arguments"]
    )
    let genericHelp = await runner.output(for: ["--help"])
    let genericCzechHelp = await runner.output(for: ["--help", "--language", "cs"])
    let connectionHelp = await runner.output(for: ["connections", "--help"])
    let versionWithoutSource = await runner.output(for: ["--version"])

    #expect(
        requiredSource
            == "❌ Error: More than one data source is available. Select one with --source. Available sources: alternate, idos."
    )
    #expect(
        try jsonDictionary(requiredSourceJSON)["error"] as? String
            == "Je dostupný více než jeden zdroj dat. Vyberte jeden volbou --source. Dostupné zdroje: alternate, idos."
    )
    #expect(try timetableName(in: idosOutput) == "IDOS shared timetable")
    #expect(try timetableName(in: sourceBeforeCommand) == "Alternate shared timetable")
    #expect(try timetableName(in: sourceAfterCommand) == "Alternate shared timetable")
    #expect(try timetableName(in: sourceWithEquals) == "Alternate shared timetable")
    #expect(alternateHelp.contains("(default: shared)"))
    #expect(alternateHelp.contains("Required data source ID (available: alternate, idos)"))
    #expect(alternateHelp.contains("\n      shared – Alternate shared timetable\n"))
    #expect(!alternateHelp.contains("IDOS shared timetable"))
    #expect(!alternateHelp.contains("žr"))
    #expect(alternateCzechHelp.contains("(výchozí: shared)"))
    #expect(alternateUnknownCommand.contains("📚 Commands"))
    #expect(!alternateUnknownCommand.contains("(default: shared)"))
    #expect(genericHelp.contains("Required data source ID (available: alternate, idos)"))
    #expect(!genericHelp.contains("Known timetables"))
    #expect(!genericHelp.contains("default: idos"))
    #expect(!genericHelp.contains("(default: shared)"))
    #expect(genericCzechHelp.contains("Povinné ID zdroje dat (dostupné: alternate, idos)"))
    #expect(!genericCzechHelp.contains("výchozí: idos"))
    #expect(!genericCzechHelp.contains("(výchozí: shared)"))
    #expect(connectionHelp.contains("Use --help --source <source-id> to see the list."))
    #expect(!connectionHelp.contains("🚏 Station Timetables"))
    #expect(versionWithoutSource == "0.20.0")
}

@Test func sourceOptionReportsLocalizedUnknownAndMissingValues() async throws {
    let registry = try TransitDataSourceRegistry(
        dataSources: [
            CLIRoutingDataSource(id: .idos, timetableName: "IDOS shared timetable"),
            CLIRoutingDataSource(id: "alternate", timetableName: "Alternate shared timetable"),
        ],
        defaultDataSourceID: .idos
    )
    let runner = CommandRunner(
        dataSourceRegistry: registry,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let unknown = await runner.output(for: ["--source=missing", "timetables"])
    let missing = await runner.output(for: ["timetables", "--source", "--language", "cs"])

    #expect(unknown == "❌ Error: Unknown data source: missing. Available sources: alternate, idos.")
    #expect(missing == "❌ Chyba: Chybí hodnota pro --source. Dostupné zdroje: alternate, idos.")
}

@Test func explicitTestSourceDoesNotChangeTheSoleRegularSourceDefault() async throws {
    let registry = try TransitDataSourceRegistry(
        dataSources: [
            CLIRoutingDataSource(id: .idos, timetableName: "IDOS shared timetable"),
        ],
        defaultDataSourceID: .idos,
        explicitDataSources: [
            CLIRoutingDataSource(id: "mock", timetableName: "Mock shared timetable"),
        ]
    )
    let runner = CommandRunner(
        dataSourceRegistry: registry,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let implicitOutput = await runner.output(for: ["timetables", "--format", "json"])
    let mockOutput = await runner.output(
        for: ["timetables", "--format", "json", "--source", "mock"]
    )
    let help = await runner.output(for: ["--help"])
    let unknown = await runner.output(for: ["--source", "missing", "timetables"])

    #expect(try timetableName(in: implicitOutput) == "IDOS shared timetable")
    #expect(try timetableName(in: mockOutput) == "Mock shared timetable")
    #expect(help.contains("Available sources are idos. (default: idos)"))
    #expect(!help.contains("mock"))
    #expect(unknown == "❌ Error: Unknown data source: missing. Available sources: idos.")
}

@Test func builtInMockSourceProvidesDeterministicCLIResultsOnlyWhenExplicitlySelected() async throws {
    let runner = CommandRunner(
        dataSourceRegistry: .builtIn,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )

    let output = await runner.output(
        for: ["connections", "Mockov", "Testov", "--source=mock", "--format", "json"]
    )
    let ordinaryHelp = await runner.output(for: ["--help"])
    let help = await runner.output(for: ["--source", "mock", "connections", "--help"])
    let json = try jsonDictionary(output)
    let connection = try #require((json["connections"] as? [[String: Any]])?.first)

    #expect(connection["id"] as? String == "mock:connection:1")
    #expect(connection["departureTime"] as? String == "08:00")
    #expect(connection["arrivalTime"] as? String == "08:42")
    #expect(ordinaryHelp.contains("Available sources are idos. (default: idos)"))
    #expect(!ordinaryHelp.contains("mock"))
    #expect(help.contains("(default: mock)"))
}

@Test func connectionOptionsAreRejectedBeforeAnUnsupportedProviderRequest() async throws {
    let limitedID: TransitDataSourceID = "limited"
    let registry = try TransitDataSourceRegistry(
        dataSources: [
            CLIRoutingDataSource(id: .idos, timetableName: "IDOS shared timetable"),
            CLIRoutingDataSource(
                id: limitedID,
                timetableName: "Limited shared timetable",
                capabilities: [.timetables, .connections]
            ),
        ],
        defaultDataSourceID: .idos
    )
    let runner = CommandRunner(
        dataSourceRegistry: registry,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )
    let base = ["--source", "limited", "connections", "Praha", "Brno"]

    let withoutProviderSpecificOptions = await runner.output(for: base)
    let direct = await runner.output(for: base + ["-x"])
    let via = await runner.output(for: base + ["-V", "Pardubice"])
    let transportMode = await runner.output(
        for: base + ["--transport-mode", "only:regional-train"]
    )
    let maximumTransfers = await runner.output(for: base + ["-X", "1"])
    let minimumTransferTime = await runner.output(
        for: base + ["--min-transfer-time=5", "--language", "cs"]
    )

    #expect(!withoutProviderSpecificOptions.hasPrefix("❌"))
    #expect(direct == "❌ Error: Option -x is not supported by data source Limited shared timetable (limited).")
    #expect(via == "❌ Error: Option -V is not supported by data source Limited shared timetable (limited).")
    #expect(
        transportMode
            == "❌ Error: Option --transport-mode is not supported by data source Limited shared timetable (limited)."
    )
    #expect(maximumTransfers == "❌ Error: Option -X is not supported by data source Limited shared timetable (limited).")
    #expect(minimumTransferTime == "❌ Chyba: Zdroj dat Limited shared timetable (limited) nepodporuje volbu --min-transfer-time.")
}

@Test func systemLanguageSelectsFirstSupportedLocalization() async {
    let output = await CommandRunner(
        client: MockIDOSClient(),
        preferredLanguageIdentifiers: ["it-CZ", "cs-CZ"],
        environment: [:]
    ).output(for: ["--help"])
    let fallback = await CommandRunner(
        client: MockIDOSClient(),
        preferredLanguageIdentifiers: ["de-DE"],
        environment: ["LANG": "C.UTF-8"]
    ).output(for: ["--help"])

    #expect(output.contains("🌰 Použití:"))
    #expect(output.contains("Obecné volby"))
    #expect(output.contains("--language, --lang"))
    #expect(fallback.contains("🌰 Usage:"))
}

@Test func posixLocaleSelectsCzechLocalization() async {
    let output = await CommandRunner(
        client: MockIDOSClient(),
        preferredLanguageIdentifiers: ["de-DE"],
        environment: ["LC_ALL": "cs_CZ.UTF-8"]
    ).output(for: [])

    #expect(output.contains("Vyhledávání spojení"))
    #expect(output.contains("❓ Nápověda"))
}

@Test func explicitLanguageOverridesSystemLanguage() async {
    let runner = CommandRunner(
        client: MockIDOSClient(),
        preferredLanguageIdentifiers: ["cs-CZ"],
        environment: [:]
    )
    let english = await runner.output(for: ["--lang=en", "--help"])
    let czech = await runner.output(for: ["--language", "cs", "--help"])

    #expect(english.contains("🌰 Usage:"))
    #expect(english.contains("en — English"))
    #expect(czech.contains("🌰 Použití:"))
    #expect(czech.contains("cs — čeština"))
}

@Test func czechLanguageLocalizesConnectionText() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky",
            "--verbose", "--detail", "--limit", "1", "--language", "cs",
        ]
    )

    #expect(output.contains("🧭 Spojení Praha → Brno (Vlaky)"))
    #expect(output.contains("➡️  Přímý · ⚡ Nejrychlejší"))
    #expect(output.contains("\u{001B}[36mkastan detail vlaky:abc\u{001B}[0m"))
    #expect(output.contains("\u{001B}[36mkastan detail vlaky:0-74552-18.06.2026@12:04:00\u{001B}[0m"))
    #expect(!output.contains("396829589"))
    #expect(!output.contains("vlaky:0-74552-18.06.2026 12:04:00"))
    #expect(output.contains("         🗺️ tarifní zóna P\n         nástupiště 4"))
    #expect(output.contains("Aktuálně bez zpoždění"))
    #expect(!output.contains("Currently no delay"))
}

@Test func verboseConnectionTextGroupsMetadataUnderTheCorrespondingStops() async {
    let connection = IDOSConnection(
        id: "connection-platform-track",
        departureTime: "18:01",
        departureStation: "Frýdek-Místek",
        arrivalTime: "18:29",
        arrivalStation: "Ostrava-Stodolní",
        duration: "28 min",
        legs: [
            IDOSConnectionLeg(
                name: "S6",
                transportMode: .train,
                departureTime: "18:01",
                fromStation: "Frýdek-Místek",
                fromTariffZone: "49,50,55",
                fromPlatform: "2/3",
                arrivalTime: "18:29",
                toStation: "Ostrava-Stodolní",
                toTariffZone: "45",
                toPlatform: "1/2",
                carrier: "České dráhy, a.s.",
                delay: "Departure tends to be on time"
            ),
        ]
    )
    let runner = englishCommandRunner(client: MockIDOSClient(connectionResults: [connection]))
    let arguments = [
        "connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky",
        "--limit", "1", "--language", "cs",
    ]
    let output = await runner.output(for: arguments + ["--verbose"])
    let plain = await runner.output(for: arguments)

    #expect(output.contains("""
       🚆 S6
          \u{001B}[1m18:01\u{001B}[0m Frýdek-Místek
             🗺️ tarifní zóna 49,50,55
             nástupiště 2 kolej 3
          \u{001B}[1m18:29\u{001B}[0m Ostrava-Stodolní
             🗺️ tarifní zóna 45
             nástupiště 1 kolej 2
          🏢 České dráhy, a.s.
          ⏱️ Odjezd bývá včas
    """))
    #expect(plain.contains("   🚆 S6 Frýdek-Místek \u{001B}[1m18:01\u{001B}[0m → \u{001B}[1m18:29\u{001B}[0m Ostrava-Stodolní"))
    #expect(!plain.contains("tarifní zóna"))
}

@Test func knownIDOSDelayStatesFollowTheSelectedOutputLanguage() {
    let czech = Localization(language: .czech)
    let english = Localization(language: .english)

    #expect(czech.delayStatus(" Currently no delay ") == "Aktuálně bez zpoždění")
    #expect(czech.delayStatus("Current delay of 2 minutes") == "Aktuální zpoždění 2 min")
    #expect(czech.delayStatus("Current delay of 1 minute") == "Aktuální zpoždění 1 min")
    #expect(czech.delayStatus("Departure tends to be on time") == "Odjezd bývá včas")
    #expect(czech.delayStatus("Arrival tends to be on time") == "Příjezd bývá včas")
    #expect(czech.delayStatus("Departure tends to be delayed") == "Odjezd bývá zpožděn")
    #expect(czech.delayStatus("Arrival tends to be delayed") == "Příjezd bývá zpožděn")
    #expect(english.delayStatus("Aktuálně bez zpoždění") == "Currently no delay")
    #expect(english.delayStatus("Odjezd bývá včas") == "Departure tends to be on time")
    #expect(english.delayStatus("Příjezd bývá včas") == "Arrival tends to be on time")
    #expect(english.delayStatus("Odjezd bývá zpožděn") == "Departure tends to be delayed")
    #expect(english.delayStatus("Příjezd bývá zpožděn") == "Arrival tends to be delayed")
    #expect(english.delayStatus("Departure tends to be on time") == "Departure tends to be on time")
    #expect(english.delayStatus("Arrival tends to be on time") == "Arrival tends to be on time")
    #expect(english.delayStatus("Departure tends to be delayed") == "Departure tends to be delayed")
    #expect(english.delayStatus("Arrival tends to be delayed") == "Arrival tends to be delayed")
    #expect(czech.delayStatus("Delay 12 min") == "Delay 12 min")
    #expect(czech.delayStatus("  ") == nil)
    #expect(czech.platformTrack("2/3") == "nástupiště 2 kolej 3")
    #expect(english.platformTrack("2/3") == "platform 2 track 3")
    #expect(czech.platformAndTrack(platform: "2", track: "3") == "nástupiště 2 kolej 3")
    #expect(czech.connectionPlatform("2/3", transportMode: .bus) == "nástupiště 2/3")
    #expect(czech.platformTrack("2/3/4") == "nástupiště/kolej 2/3/4")
}

@Test func czechLanguageLocalizesMarkdownAndErrors() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let markdown = await runner.output(
        for: [
            "departures", "--station", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis",
            "--format", "markdown", "--verbose", "--limit", "1", "--lang", "cs",
        ]
    )
    let error = await runner.output(for: ["stations", "Praha", "--unknown", "--language", "cs"])

    #expect(markdown.contains("## 🚏 Odjezdy"))
    #expect(markdown.contains("| # | Čas | Linka | Cíl | 🗺️ Tarifní zóna | Nástupiště | Přes | 🏢 Dopravce | ⏱️ Zpoždění |\n"))
    #expect(!markdown.contains("odis:1-4286-18.06.2026 16:03:00"))
    #expect(error.contains("❌ Chyba: Neznámá volba: --unknown."))
}

@Test func localizedOutputKeepsJSONSchemaAndValuesStable() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["timetables", "--format", "json", "--language", "cs"]
    )
    let json = try jsonDictionary(output)
    let timetables = try #require(json["timetables"] as? [[String: Any]])

    #expect(timetables.contains {
        $0["slug"] as? String == "vlaky" && $0["displayName"] as? String == "Trains"
    })
}

@Test func unsupportedAndMissingLanguagesReturnLocalizedErrors() async {
    let runner = CommandRunner(
        client: MockIDOSClient(),
        preferredLanguageIdentifiers: ["cs-CZ"],
        environment: [:]
    )
    let unsupported = await runner.output(for: ["--language", "de", "--format", "json"])
    let missing = await runner.output(for: ["--lang"])
    let unsupportedJSON = try? jsonDictionary(unsupported)

    #expect(unsupportedJSON?["error"] as? String == "Nepodporovaný jazyk: de. Použijte en nebo cs.")
    #expect(missing == "❌ Chyba: Chybí hodnota pro --lang. Použijte en nebo cs.")
}

@Test func everyLocalizationKeyExistsInBothLanguages() {
    for language in AppLanguage.allCases {
        let localization = Localization(language: language)
        for key in LocalizationKey.allCases {
            #expect(localization.text(key) != key.rawValue, "Missing \(key.rawValue) for \(language.rawValue)")
        }
    }
}

@Test func versionOutputShowsCurrentVersion() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["--version"])

    #expect(output == "0.20.0")
}

@Test(arguments: ["text", "markdown", "html"], [[], ["--plain"]])
func plainOutputDisablesColorEmphasisAndEmoji(format: String, flags: [String]) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(
        for: flags + ["connections", "Praha", "Brno", "-T", "vlaky", "-l", "1", "-v", "--detail", "-o", format, "--lang", "en"]
    )
    let styled = !flags.contains("--plain")
    #expect(output.contains("12:04"))

    switch format {
    case "text":
        #expect(output.contains("\u{001B}[38;2;0;128;0m") == styled)
        #expect(output.contains("\u{001B}[36mkastan detail vlaky:abc\u{001B}[0m") == styled)
        #expect(output.contains("\u{001B}[1m12:04\u{001B}[0m") == styled)
        if !styled { #expect(!output.contains("\u{001B}")) }
    case "markdown":
        #expect(output.contains("style=\"color: #008000\"") == styled)
        #expect(output.contains("style=\"color: #007c91\"") == styled)
        #expect(output.contains("**12:04**") == styled)
    default:
        #expect(output.contains("style=\"color: #008000\"") == styled)
        #expect(output.contains("class=\"detail-reference\"") == styled)
        #expect(output.contains(".detail-reference { color: #007c91; }") == styled)
        #expect(output.contains("color: #24292f") == styled)
        #expect(output.contains("<strong>12:04</strong>") == styled)
    }

    for emoji in ["🧭", "➡️", "⚡", "🕒", "🚆"] {
        #expect(output.contains(emoji) == styled)
    }
    if !styled {
        #expect(!output.unicodeScalars.contains { $0.value == 0xFE0F })
        #expect(output.contains("Direct · Shortest"))
    }
    #expect(output.contains("→"))
    #expect(output.contains("kastan detail vlaky:abc"))
    #expect(!output.contains("🔗"))
    #expect(output.contains("R9 (R 981 Vysočina)"))
}

@Test(arguments: ["text", "markdown", "html"])
func outputAppearanceAppliesToDeparturesAndServiceNotes(format: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let flags = ["-o", format, "--plain"]
    let departure = await runner.output(
        for: ["departures", "--station", "Ostrava,Hrabůvka,Benzina", "-T", "odis", "-l", "1"] + flags
    )
    let service = await runner.output(for: ["detail", "vlaky:0-74552-18.06.2026 12:04:00"] + flags)

    #expect(departure.contains("Bus 980"))
    #expect(service.contains("RJ 1051 RegioJet"))
    #expect(service.contains("wheelchair accessible station"))
    #expect(service.contains("Planned traffic restriction"))
    for output in [departure, service] {
        #expect(!output.contains("\u{001B}[38;2;"))
        #expect(!output.contains("style=\"color:"))
        #expect(!output.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F })
    }
}

@Test func plainAlsoAppliesToHelpAndErrors() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let help = await runner.output(for: ["--plain", "--help"])
    let commandHelp = await runner.output(for: ["departures", "--help", "--plain", "--language", "cs"])
    let error = await runner.output(for: ["--language", "missing", "--plain"])
    let htmlError = await runner.output(for: ["connections", "--unknown", "-o", "html", "--plain"])

    #expect(help.hasPrefix("Usage:\n"))
    #expect(help.contains("\nCommands\n"))
    #expect(help.contains("--plain"))
    #expect(commandHelp.hasPrefix("Použití:\n"))
    #expect(commandHelp.contains("--station"))
    #expect(error.hasPrefix("Error: Unsupported language:"))
    #expect(htmlError.contains("<h1>Error</h1>"))
    #expect(!htmlError.contains("#cf222e"))
    for output in [help, commandHelp, error, htmlError] {
        #expect(!output.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F })
    }
}

@Test func outputAppearanceLeavesJSONIntact() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let arguments = ["connections", "Praha", "Brno", "-T", "vlaky", "-d", "18.6.2026", "-m", "12:04", "-o", "json"]
    let output = await runner.output(for: arguments)
    let plain = await runner.output(for: arguments + ["--plain"])
    #expect(plain == output)

    #expect(output.hasPrefix("{"))
}

@Test(arguments: ["--no-color", "--no-emoji", "--plain=false"])
func unsupportedAppearanceOptionsAreRejected(option: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    guard case .failure(let message) = await runner.run(["timetables", option]) else {
        Issue.record("Expected \(option) to be rejected")
        return
    }
    #expect(message.contains("Unknown option: \(option.prefix { $0 != "=" })."))
}

@Test(arguments: ["text", "markdown", "html", "json"])
func listingCommandsSeparateExtraInformationFromFollowUpCommands(format: String) async throws {
    let file = temporaryAliasFile()
    let runner = englishCommandRunner(client: MockIDOSClient(loadDelayHistory: { _, _ in
        [.init(number: 1, status: .available, history: .init(
            departureStop: "Praha", arrivalStop: "Brno", days: [
                .init(date: "7.12. po", departureDelay: nil, arrivalDelay: 7),
                .init(date: "8.12. út", departureDelay: 4, arrivalDelay: 0),
            ]
        ))]
    }), aliasFile: file)
    let added = await runner.output(for: ["aliases", "add", "-v", "--detail", "home", "Frýdek,Na Veselé", "-T", "odis"])
    #expect(added.contains("kastan departures -T odis -s home"))
    #expect(added.contains("🗂️ Timetable: odis"))
    let examples: [([String], String, String)] = [
        (["suggest", "Praha", "-T", "pid"], "Coordinates", "departures -T pid -s "),
        (["stations", "Praha", "-T", "pid"], "Coordinates", "arrivals -T pid -s "),
        (["timetables"], "Municipalities", "connections --help -T odis"),
        (["station-timetable", "-L", "Bus 154", "-f", "Strašnická", "-t", "Sídliště Libuš",
          "-T", "pid", "-d", "17.7.2026", "-w"], "Departures: 3", "departures -T pid -s "),
        (["delay-history", "v:abc"], "Maximum delay at departure 4 min, at arrival 7 min", "detail vlaky:abc"),
        (["aliases", "list"], "Timetable: odis", "arrivals -T odis -s home"),
    ]
    for (input, information, action) in examples {
        let args = input + ["-o", format]
        let normal = await runner.output(for: args)
        let verbose = await runner.output(for: args + ["--verbose"])
        let detail = await runner.output(for: args + ["--detail"])
        let both = await runner.output(for: args + ["-v", "--detail", "--plain"])
        if format == "json" {
            _ = try jsonDictionary(normal)
            #expect(normal == verbose && normal == detail && normal == both)
            continue
        }
        let command = "kastan " + action
        #expect(!normal.contains(information) && !normal.contains(command))
        #expect(verbose.contains(information) && !verbose.contains(command))
        #expect(!detail.contains(information) && detail.contains(command))
        #expect(both.contains(information) && both.contains(command) && both.contains(" --plain"))
        #expect(!both.contains("\u{001B}") && !both.contains("🗂") && !both.contains("⏱️"))
        #expect(!detail.contains("🔗"))
        #expect(!verbose.contains("\u{1F}"))
        if format == "text" {
            #expect(detail.contains("\u{001B}[36m" + command))
            if input.first == "station-timetable" {
                #expect(both.contains("kastan arrivals -T pid -s 'Strašnická' -d 17.7.2026 --plain"))
            }
        } else {
            #expect(detail.contains("<code>" + command))
            let style = format == "html" ? "class=\"detail-reference\"" : "style=\"color: #007c91\""
            #expect(detail.contains(style) && !both.contains(style))
        }
    }
}

@Test func suggestedBoardCommandsQuoteNamesAndSkipNonStops() async {
    let runner = englishCommandRunner(client: MockIDOSClient(suggestionResultsByPrefix: [
        "test": [
            .init(text: "O'Brien & syn", description: "stop"),
            .init(text: "Staré Město", description: "municipality"),
        ]
    ]))
    let output = await runner.output(for: ["suggest", "test", "-T", "pid", "--detail", "--plain"])
    #expect(output.contains("kastan departures -T pid -s 'O'\\''Brien & syn' --plain"))
    #expect(output.components(separatedBy: "kastan arrivals").count == 2)
    #expect(!output.contains("-s 'Staré Město'"))
}

@Test func suggestCommandPrintsSuggestions() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["suggest", "Praha", "--timetable", "pid"])

    #expect(output.contains("🔎 Suggested places (Prague + PID):\n\n1. Praha hl.n."))
    #expect(output.contains("station"))
}

@Test func suggestCommandPrintsJSON() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["suggest", "Praha", "--timetable", "pid", "--format", "json"]
    )
    let json = try jsonDictionary(output)

    #expect((json["query"] as? String) == "Praha")
    #expect((json["timetable"] as? [String: Any])?["displayName"] as? String == "Prague + PID")
    #expect((json["suggestions"] as? [[String: Any]])?.first?["text"] as? String == "Praha hl.n.")
}

@Test func humanReadableCommandsProduceStandaloneHTML() async {
    let runner = englishCommandRunner(
        client: MockIDOSClient(),
        aliasFile: temporaryAliasFile()
    )
    let invocations = [
        ["suggest", "Praha", "--format", "html"],
        ["suggest", "Praha", "--stations-only", "--format", "html"],
        ["connections", "Praha", "Brno", "--timetable", "vlaky", "--format", "html", "--limit", "1"],
        ["departures", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis", "--format", "html", "--limit", "1"],
        [
            "station-timetables", "--line", "Bus 154", "--from", "Strašnická",
            "--to", "Sídliště Libuš", "--timetable", "pid", "--date", "17.7.2026",
            "--whole-week", "--format", "html",
        ],
        ["detail", "vlaky:0-74552-18.06.2026 12:04:00", "--format", "html"],
        ["timetables", "--format", "html"],
        ["aliases", "list", "--format", "html"],
    ]

    for invocation in invocations {
        let output = await runner.output(for: invocation)
        #expect(output.hasPrefix("<!doctype html>"), "Expected HTML for \(invocation)")
        #expect(output.contains("<html lang=\"en\">"), "Expected English HTML for \(invocation)")
        #expect(output.contains("<meta charset=\"utf-8\">"), "Expected UTF-8 HTML for \(invocation)")
        #expect(!output.contains("\u{001B}"), "HTML must not contain terminal control codes for \(invocation)")
    }
}

@Test func htmlOutputEscapesContentReceivedFromIDOS() async {
    let suggestion = IDOSSuggestion(
        selectedText: "<script>alert(1)</script>",
        text: "<script>alert(1)</script>",
        description: "A & B",
        iconId: 1
    )
    let runner = englishCommandRunner(client: MockIDOSClient(
        suggestionResultsByPrefix: ["unsafe": [suggestion]]
    ))

    let output = await runner.output(for: ["suggest", "unsafe", "--format", "html"])

    #expect(output.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
    #expect(output.contains("A &amp; B"))
    #expect(!output.contains("<script>alert(1)</script>"))
}

@Test func htmlConnectionOutputRejectsUnsafeIDOSMarkupAndColors() async {
    let connection = IDOSConnection(
        id: "unsafe-connection",
        departureTime: "12:00",
        departureStation: "Praha <script>alert(1)</script>",
        arrivalTime: "14:30",
        arrivalStation: "Brno & okolí",
        duration: "2 h 30 min",
        legs: [
            IDOSConnectionLeg(
                name: "R <script>alert(2)</script>",
                color: "red; background: url(unsafe)",
                transportMode: .train,
                departureTime: "12:00",
                fromStation: "Praha <hl.n.>",
                arrivalTime: "14:30",
                toStation: "Brno & okolí"
            ),
        ]
    )
    let runner = englishCommandRunner(client: MockIDOSClient(connectionResults: [connection]))

    let output = await runner.output(
        for: ["connections", "Praha", "Brno", "--timetable", "vlaky", "--format", "html"]
    )

    #expect(output.contains("Praha &lt;script&gt;alert(1)&lt;/script&gt;"))
    #expect(output.contains("Brno &amp; okolí"))
    #expect(output.contains("R &lt;script&gt;alert(2)&lt;/script&gt;"))
    #expect(!output.contains("<script>"))
    #expect(!output.contains("background: url(unsafe)"))
}

@Test func suggestCommandAcceptsShortOptions() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["suggest", "Praha", "-T", "pid", "-o", "json", "-l", "1"]
    )
    let json = try jsonDictionary(output)

    #expect((json["query"] as? String) == "Praha")
    #expect((json["timetable"] as? [String: Any])?["displayName"] as? String == "Prague + PID")
}

@Test func suggestCommandRejectsUnknownOptions() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["suggest", "Praha", "--unknown"])

    #expect(output.contains("❌ Error: Unknown option: --unknown."))
}

@Test func suggestStationsOnlyPrintsStations() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["suggest", "Praha", "--stations-only", "--timetable", "pid"]
    )

    #expect(output.contains("🚏 Stations (Prague + PID):\n\n1. Praha hl.n."))
    #expect(output.contains("station"))
}

@Test func suggestStationsOnlySearchesTheStationCatalogAndKeepsTheSuggestionsKey() async throws {
    let query = "Praha hlavní"
    let station = TransitSuggestion(timetableIdentifier: "pid", text: "Praha hlavní nádraží", description: "station")
    let client = MockIDOSClient(stationResultsByPrefix: [query: [station]])
    let runner = englishCommandRunner(client: client)
    let options = ["Praha", "hlavní", "-T", "pid", "-o", "json"]
    let general = try jsonDictionary(await runner.output(for: ["suggest"] + options))
    let filtered = try jsonDictionary(await runner.output(for: ["suggest", "--stations-only"] + options))

    #expect((general["suggestions"] as? [[String: Any]])?.isEmpty == true)
    #expect(filtered["query"] as? String == query)
    #expect((filtered["suggestions"] as? [[String: Any]])?.first?["text"] as? String == station.text)
    #expect(filtered["stations"] == nil)
}

@Test func stationsAliasKeepsItsOriginalJSONKey() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["stations", "Praha", "-T", "pid", "-o", "json", "-l", "1"]
    )
    let json = try jsonDictionary(output)

    #expect((json["query"] as? String) == "Praha")
    #expect((json["timetable"] as? [String: Any])?["displayName"] as? String == "Prague + PID")
    #expect((json["stations"] as? [[String: Any]])?.first?["text"] as? String == "Praha hl.n.")
    #expect(json["suggestions"] == nil)
}

@Test(arguments: [["suggest", "Praha", "--stations-only=true"], ["departures", "Praha", "--stations-only"]])
func stationsOnlyIsAFlagSpecificToSuggest(arguments: [String]) async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: arguments)

    #expect(output.contains("❌ Error: Unknown option: --stations-only."))
}

@Test func connectionCommandPrintsConnections() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("1. 🕒 \u{001B}[1m12:04\u{001B}[0m → \u{001B}[1m15:44\u{001B}[0m (3 hod 40 min)\n"))
    #expect(output.contains("🚆"))
    #expect(output.contains("R9"))
    #expect(!output.contains("🆔"))
    #expect(!output.contains("vlaky:0-74552-18.06.2026 12:04:00"))
    #expect(!output.contains("tariff zone P"))
    #expect(!output.contains("Currently no delay"))
}

@Test(arguments: ["text", "markdown", "html", "json"])
func connectionDetailUsesThePrintedReferenceInAnotherInvocation(format: String) async throws {
    let url = try #require(URL(string: "https://example.test/traffic?from=Praha&to=Brno"))
    let query = "AB-cd:Ef.1%2Bz%3D"
    let shortRef = "vlaky:AB-cd:Ef.1+z="
    let serviceID = "vlaky:0-74552-18.06.2026 12:04:00"
    let serviceRef = "vlaky:0-74552-18.06.2026@12:04:00"
    let publishedLink = "https://idos.cz/en/vlaky/spojeni/prehled/?p=\(query)"
    var match = connectionResult(id: "396829589", duration: "3 h 40 min", legNames: ["R 1"])
    match.shareURL = publishedLink
    match.legs[0].id = serviceID
    let search = englishCommandRunner(client: MockIDOSClient(connectionResults: [match], loadServiceDetail: { _, _, _ in
        Issue.record("Printing a service reference must not fetch the route")
        throw IDOSError.invalidResponse
    }))
    let reader = englishCommandRunner(client: MockIDOSClient(
        failConnectionsWithNetworkError: true,
        expectedServiceTimetable: "vlaky",
        loadConnectionDetail: { connection, timetable, language in
            #expect(connection.id == shortRef)
            #expect(connection.shareURL == "https://idos.cz/vlaky/spojeni/prehled/?p=\(query)")
            #expect(timetable.slug == "vlaky")
            #expect(language == .czech)
            return TransitConnectionDetail(
                information: [TransitConnectionInformation(text: "Poznámka k jízdě")],
                trafficRestrictions: [TransitConnectionInformation(
                    text: "Náhradní autobusová doprava",
                    links: [.init(label: "Výlukový jízdní řád", url: url)]
                )],
                fares: [TransitConnectionFare(section: "Praha → Brno", tariffs: ["250 Kč", "120 Kč"])]
            )
        }
    ))

    let args = ["connections", "Praha", "Brno", "-T", "vlaky", "-l", "1", "-o", format]
    let plain = await search.output(for: args)
    let verbose = await search.output(for: args + ["--verbose"])
    let linked = await search.output(for: args + ["--detail"])
    let both = await search.output(for: args + ["--verbose", "--detail"])
    if format == "json" {
        let results = try #require(try jsonDictionary(linked)["connections"] as? [[String: Any]])
        #expect(results.first?["id"] as? String == "396829589")
        let leg = try #require((results.first?["legs"] as? [[String: Any]])?.first)
        #expect(leg["id"] as? String == serviceID)
        let printed = try #require(leg["detailReference"] as? String)
        #expect(printed == serviceRef)
        let opened = try jsonDictionary(await reader.output(for: ["detail", printed, "-o", "json"]))
        #expect((opened["service"] as? [String: Any])?["id"] as? String == serviceID)
        #expect(results.first?["detailReference"] as? String == shortRef)
        #expect(results.first?["shareURL"] as? String == publishedLink)
        #expect(!plain.contains("detailReference"))
        #expect(!verbose.contains("detailReference"))
        let combinedResults = try #require(try jsonDictionary(both)["connections"] as? [[String: Any]])
        #expect(combinedResults.first?["detailReference"] as? String == shortRef)
        let legs = try #require(combinedResults.first?["legs"] as? [[String: Any]])
        #expect(legs.first?["detailReference"] as? String == serviceRef)
    } else {
        for result in [linked, both] {
            #expect(result.contains("kastan detail \(shortRef)"))
            #expect(result.contains("kastan detail \(serviceRef)"))
            #expect(!result.contains("🔗"))
            #expect(!result.contains(publishedLink))
        }
        #expect(!linked.contains("⚡ Shortest"))
        #expect(both.contains("⚡ Shortest"))
        for result in [plain, verbose] {
            #expect(!result.contains(shortRef))
            #expect(!result.contains("kastan detail "))
            #expect(!result.contains(serviceRef))
        }
        for result in [plain, verbose, linked, both] {
            #expect(!result.contains("396829589"))
            #expect(!result.contains(serviceID))
        }
    }
    let detailOutput = await reader.output(for: ["detail", shortRef, "-o", "json", "--language", "cs"])
    let shorthand = await reader.output(for: [shortRef, "-o", "json", "--language", "cs"])
    #expect(shorthand == detailOutput)
    let detail = try jsonDictionary(detailOutput)
    #expect(detail["id"] as? String == shortRef)
    #expect((detail["timetable"] as? [String: Any])?["slug"] as? String == "vlaky")
    let fares = try #require(detail["fares"] as? [[String: Any]])
    #expect(fares.first?["section"] as? String == "Praha → Brno")
    #expect(fares.first?["tariffs"] as? [String] == ["250 Kč", "120 Kč"])
    let restrictions = try #require(detail["trafficRestrictions"] as? [[String: Any]])
    #expect(restrictions.first?["text"] as? String == "Náhradní autobusová doprava")
    let links = try #require(restrictions.first?["links"] as? [[String: String]])
    #expect(links == [["label": "Výlukový jízdní řád", "url": url.absoluteString]])
    let information = try #require(detail["information"] as? [[String: Any]])
    #expect(information.first?["text"] as? String == "Poznámka k jízdě")
}

@Test(arguments: ["text", "markdown", "html"])
func connectionDetailAcceptsTheFullLinkAndRendersAllHumanReadableFormats(format: String) async throws {
    let url = try #require(URL(string: "https://example.test/traffic?from=Praha&to=Brno"))
    let unsafeURL = try #require(URL(string: "javascript:alert(1)"))
    let runner = englishCommandRunner(client: MockIDOSClient(loadConnectionDetail: { connection, timetable, _ in
        #expect(timetable.slug == "frydekmistek")
        #expect(connection.shareURL == "https://idos.cz/frydekmistek/spojeni/prehled/?p=abc")
        return TransitConnectionDetail(
            information: [
                TransitConnectionInformation(text: "Board at the front"),
                TransitConnectionInformation(text: "Transdev Slezsko a.s.; Frýdek-Místek; 602 554 902"),
                TransitConnectionInformation(text: "Wi-Fi available"),
            ],
            trafficRestrictions: [TransitConnectionInformation(
                text: "Replacement service <bus>",
                links: [.init(label: "Notice", url: url), .init(label: "Unsafe", url: unsafeURL)]
            )],
            fares: [
                TransitConnectionFare(section: "Praha > Brno", tariffs: ["250 Kč", "120 Kč", "175 Kč"]),
                TransitConnectionFare(section: "Brno > Břeclav", tariffs: ["80 Kč"]),
            ]
        )
    }))
    let arguments = [
        "detail", "https://idos.cz/en/frydekmistek/spojeni/prehled/?p=abc", "-o", format,
    ]
    let compact = await runner.output(for: arguments)
    #expect(compact.contains("Traffic restrictions"))
    #expect(compact.contains("Replacement service"))
    #expect(compact.contains("Wi-Fi available"))
    #expect(!compact.contains("Basic fares"))
    #expect(!compact.contains("Praha → Brno"))
    #expect(!compact.contains("Kč"))
    #expect(!compact.contains("Transdev"))
    #expect(!compact.contains("602 554 902"))

    let output = await runner.output(for: arguments + ["--verbose"])
    #expect(output.contains("🏢 Transdev Slezsko a.s.; Frýdek-Místek; 602 554 902"))

    #expect(output.contains("Connection detail (Urban Public Transport Frýdek-Místek)"))
    #expect(output.contains("Traffic restrictions"))
    #expect(output.contains("Basic fares"))
    #expect(!output.contains("ℹ️ Information"))
    let expectedFares = ["Praha → Brno", "🎫 250 Kč", "🎫 120 Kč", "🎫 175 Kč", "Brno → Břeclav", "🎫 80 Kč"]
    let fareLines = output.split(separator: "\n").filter { line in expectedFares.contains { line.contains($0) } }
    #expect(fareLines.count == expectedFares.count)
    #expect(zip(fareLines, expectedFares).allSatisfy { $0.contains($1) })
    #expect(output.contains("ℹ️ Board at the front"))
    #expect(output.contains("🛜 Wi-Fi available"))
    if format == "text" {
        #expect(output.contains("🚧 Replacement service <bus>"))
        #expect(output.contains("Notice: \(url.absoluteString)"))
    } else {
        #expect(output.contains("🚧 Replacement service &lt;bus&gt;"))
        #expect(output.contains("<a href=\"https://example.test/traffic?from=Praha&amp;to=Brno\">Notice</a>"))
        #expect(!output.contains("javascript:"))
    }
    #expect(!output.contains("•"))
    #expect(!output.contains("\n- "))
    #expect(!output.contains("<li>"))

    let plain = await runner.output(for: arguments + ["--plain"])
    #expect(plain.contains("Wi-Fi available"))
    #expect(!plain.contains("Transdev"))
    #expect(!plain.contains("Kč"))
    let plainVerbose = await runner.output(for: arguments + ["--plain", "-v"])
    #expect(plainVerbose.contains("Transdev"))
    #expect(plainVerbose.contains("250 Kč"))
    #expect(!plain.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F })
}

@Test(arguments: ["vlaky:abc.123", "v:abc.123", "https://idos.cz/en/vlaky/spojeni/prehled/?p=abc.123"])
func rootCommandOpensConnectionDetails(reference: String) async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(
        rejectsSuggestions: true,
        loadConnectionDetail: { connection, timetable, _ in
            #expect(connection.id == "vlaky:abc.123")
            #expect(timetable.identifier == "vlaky")
            return TransitConnectionDetail(information: [.init(text: "Board at the front")])
        }
    ), aliasFile: temporaryAliasFile())
    let explicit = await runner.output(for: ["detail", reference])
    let shorthand = await runner.output(for: [reference])
    #expect(shorthand.contains("Board at the front"))
    #expect(shorthand == explicit)
    let json = await runner.output(for: ["-o", "json", reference, "-v"])
    #expect(try jsonDictionary(json)["id"] as? String == "vlaky:abc.123")
}

@Test(arguments: ["VA": "vlakyautobusy", "jmk": "idsjmk", "ŽR": "zdarnadsazavou", "zr": "zdarnadsazavou"])
func detailShortcutsExpandOnlyTheTimetable(shortcut: String, identifier: String) async throws {
    let token = "AB-cd:Ef.1+z="
    let runner = englishCommandRunner(client: MockIDOSClient(
        rejectsSuggestions: true,
        loadConnectionDetail: { connection, timetable, _ in
            #expect(timetable.identifier == identifier)
            #expect(connection.shareURL == "https://idos.cz/\(identifier)/spojeni/prehled/?p=AB-cd:Ef.1%2Bz%3D")
            return .init()
        }
    ), aliasFile: temporaryAliasFile())
    let input = "\(shortcut):\(token)"
    for arguments in [[input], ["detail", input]] {
        let output = await runner.output(for: arguments + ["-o=json"])
        #expect(try jsonDictionary(output)["id"] as? String == "\(identifier):\(token)")
    }
}

@Test func connectionDetailUsesEnDashesOnlyForDisplayedFareSeparators() async throws {
    let tariff = "60 Kč, Tarif ODIS - jízdné REGION - papírové jízdenky (tar. vzd. 20 km)"
    let other = "Frýdek-Místek\u{00A0}-\u{00A0}zóny 2-18-51 – e-jízdenka"
    let runner = englishCommandRunner(client: MockIDOSClient(loadConnectionDetail: { _, _, _ in
        TransitConnectionDetail(fares: [.init(section: "ODIS", tariffs: [tariff, other])])
    }))
    let args = ["detail", "odis:abc"]
    for format in ["text", "markdown", "html"] {
        let output = await runner.output(for: args + ["-v", "-o", format])
        #expect(output.contains("60 Kč, Tarif ODIS – jízdné REGION – papírové jízdenky (tar. vzd. 20 km)"))
        #expect(output.contains("Frýdek-Místek\u{00A0}–\u{00A0}zóny 2-18-51 – e-jízdenka"))
    }
    let json = await runner.output(for: args + ["-o", "json"])
    let fares = try #require(try jsonDictionary(json)["fares"] as? [[String: Any]])
    #expect(fares.first?["tariffs"] as? [String] == [tariff, other])
}

@Test func connectionDetailRendersEmptyPublishedDetails() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(loadConnectionDetail: { _, _, _ in .init() }))
    let args = ["detail", "vlaky:abc"]
    let text = await runner.output(for: args + ["--language", "cs"])
    let verbose = await runner.output(for: args + ["--language", "cs", "-v"])
    let note = "IDOS u tohoto spojení neuvádí základní jízdné ani výluky."
    #expect(!text.contains(note))
    #expect(verbose.contains(note))
    let json = await runner.output(for: args + ["-o", "json"])
    let detail = try jsonDictionary(json)
    for key in ["fares", "trafficRestrictions", "information"] {
        #expect((detail[key] as? [Any])?.isEmpty == true)
    }
}

@Test(arguments: ["text", "markdown", "html", "json"])
func connectionDetailShowsTheLinkedItineraryEvenWithOnlyCarrierInformation(format: String) async throws {
    let url = try #require(URL(string: "https://www.cd.cz"))
    let itinerary = TransitConnection(
        timetableIdentifier: "vlaky", id: "967177289", departureDate: .init(year: 2026, month: 12, day: 7),
        departureTime: "19:02", departureStation: "Frýdek-Místek", arrivalTime: "19:54", arrivalStation: "Veřovice",
        duration: "52 min", legs: [TransitConnectionLeg(
            name: "S6 (Os 3136)", transportMode: .train, departureTime: "19:02", fromStation: "Frýdek-Místek",
            arrivalTime: "19:54", toStation: "Veřovice"
        )]
    )
    let runner = englishCommandRunner(client: MockIDOSClient(loadConnectionDetail: { _, _, _ in
        TransitConnectionDetail(
            information: [.init(
                text: "České dráhy, a.s.; nábřeží L. Svobody 1222/12, 110 15 Praha 1; +420 221 111 122",
                links: [.init(label: "České dráhy, a.s.", url: url)]
            )],
            connection: itinerary
        )
    }))
    let args = ["detail", "vlaky:abc", "-o", format, "--language", "cs"]
    let output = await runner.output(for: args)
    let verbose = await runner.output(for: args + ["--verbose"])

    if format == "json" {
        let json = try jsonDictionary(output)
        #expect(Set(json.keys) == ["id", "timetable", "fares", "trafficRestrictions", "information"])
        #expect(output.contains("České dráhy, a.s."))
        #expect(verbose == output)
        return
    }
    #expect(output.contains("Frýdek-Místek →"))
    #expect(!output.contains("České dráhy, a.s."))
    #expect(!output.contains(url.absoluteString))
    #expect(!output.contains("🏢"))
    let heading = try #require(verbose.range(of: "Frýdek-Místek →"))
    let information = try #require(verbose.range(of: "České dráhy, a.s."))
    #expect(heading.lowerBound < information.lowerBound)
    #expect(output.contains("19:02"))
    #expect(output.contains("19:54"))
    #expect(output.contains("Veřovice (52 min)"))
    let words = output.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(words.contains("📅 pondělí 7. prosince 2026"))
    #expect(output.contains("S6 (Os 3136)"))
    let note = "IDOS u tohoto spojení neuvádí základní jízdné ani výluky."
    #expect(!output.contains(note))
    #expect(verbose.contains(note))
    #expect(!output.contains("Celá trasa spoje není dostupná."))
    #expect(verbose.contains("Celá trasa spoje není dostupná."))
    #expect(verbose.contains(url.absoluteString))
    #expect(verbose.contains("🏢 "))
    #expect(!output.contains("ℹ️ Informace"))
    #expect(!verbose.contains("ℹ️ Informace"))
    if format == "text" {
        #expect(verbose.contains("\n\n🏢 České dráhy, a.s."))
        let english = await runner.output(for: ["detail", "vlaky:abc", "--language", "en"])
        #expect(english.contains("Monday, December 7, 2026"))
    }
    #expect(verbose.components(separatedBy: "České dráhy, a.s.").count == 2)
}

@Test(arguments: ["text", "markdown", "html", "json"])
func connectionDetailShowsTheBoardedSegmentOrTheFullServiceRoute(format: String) async throws {
    let serviceID = "vlaky:0-69725-07.12.2026 19:02:00"
    let serviceRef = "vlaky:0-69725-07.12.2026@19:02:00"
    let itinerary = TransitConnection(
        timetableIdentifier: "vlaky", id: "967177289", departureTime: "19:02", departureStation: "Frýdek-Místek",
        arrivalTime: "19:54", arrivalStation: "Veřovice", duration: "52 min", legs: [TransitConnectionLeg(
            name: "S6 (Os 3136)", id: serviceID, transportMode: .train, departureTime: "19:02", fromStation: "Frýdek-Místek",
            arrivalTime: "19:54", toStation: "Veřovice"
        )]
    )
    let runner = englishCommandRunner(client: MockIDOSClient(
        loadConnectionDetail: { _, _, _ in .init(connection: itinerary) },
        loadServiceDetail: { id, timetable, language in
            #expect(format != "json")
            #expect(id == serviceID)
            #expect(timetable.slug == "vlaky")
            #expect(language == .czech)
            return TransitServiceDetail(id: id, timetable: timetable, name: "S6 (Os 3136)", stops: [
                .init(name: "Frýdek-Místek", departureTime: "18:02"),
                .init(name: "Earlier branch", departureTime: "18:06"),
                .init(name: "Veřovice", arrivalTime: "18:54"),
                .init(name: "Frýdek-Místek", departureTime: "19:02"),
                .init(name: "Baška", departureTime: "19:06"),
                .init(name: "Frýdlant n.Ostr.", arrivalTime: "19:16", departureTime: "19:20"),
                .init(name: "Veřovice", arrivalTime: "19:54", departureTime: "19:59"),
                .init(name: "Mořkov hl.trať", departureTime: "20:05"),
            ])
        }
    ))
    let arguments = ["detail", "vlaky:abc", "-o", format, "--language", "cs"]
    let output = await runner.output(for: arguments)
    let verbose = await runner.output(for: arguments + ["--verbose"])
    let linked = await runner.output(for: arguments + ["--detail"])
    let linkedVerbose = await runner.output(for: arguments + ["--verbose", "--detail"])
    if format == "json" {
        let compact = try jsonDictionary(output)
        #expect(compact["legs"] == nil)
        let legs = try #require(try jsonDictionary(linked)["legs"] as? [[String: Any]])
        #expect(legs.first?["id"] as? String == serviceID)
        #expect(legs.first?["detailReference"] as? String == serviceRef)
        #expect(!linked.contains("Baška"))
        #expect(output == verbose)
        #expect(linked == linkedVerbose)
        return
    }
    for result in [output, verbose] {
        #expect(!result.contains("kastan detail "))
        #expect(!result.contains(serviceRef))
        #expect(!result.contains(serviceID))
    }
    for result in [linked, linkedVerbose] {
        #expect(result.contains("kastan delay-history vlaky:abc"))
        #expect(result.contains("kastan detail \(serviceRef)"))
        #expect(!result.contains("Detail spoje:"))
        #expect(!result.contains(serviceID))
    }
    #expect(linked.contains("Baška"))
    #expect(!linked.contains("Mořkov hl.trať"))
    #expect(linkedVerbose.contains("Mořkov hl.trať"))
    #expect(output.contains("19:06"))
    #expect(output.contains("Baška"))
    #expect(output.contains("19:16"))
    #expect(output.contains("19:20"))
    #expect(output.contains("Frýdlant n.Ostr."))
    #expect(!output.contains("Earlier branch"))
    #expect(!output.contains("19:59"))
    #expect(!output.contains("Mořkov"))
    #expect(verbose.contains("Earlier branch"))
    #expect(verbose.contains("Baška"))
    #expect(verbose.contains("Mořkov hl.trať"))
    let lines = verbose.split(separator: "\n")
    #expect(lines.filter { $0.contains("Frýdek-Místek · Nástup") }.count == 1)
    #expect(lines.contains { $0.contains("╭─") && $0.contains("19:02") && $0.contains("Frýdek-Místek · Nástup") })
    #expect(lines.filter { $0.contains("Veřovice · Výstup") }.count == 1)
    #expect(lines.contains { $0.contains("╰─") && $0.contains("19:54") && $0.contains("19:59") && $0.contains("Veřovice · Výstup") })
    #expect(lines.filter { $0.contains("│") }.count == 2)
    #expect(lines.contains { $0.contains("│") && $0.contains("Baška") })
    #expect(!output.contains("╭─"))

    let plainVerbose = await runner.output(for: arguments + ["--verbose", "--plain"])
    for marker in ["╭─", "│", "╰─"] {
        #expect(plainVerbose.contains(marker))
    }
}

@Test(arguments: ["text", "markdown", "html"], ["Bus 980 (863980 57)", "Bus 863980", "Bus 980"])
func connectionDetailShowsTheFullBusLineOnlyInVerboseOutput(format: String, detailedName: String) async {
    let bus = TransitConnectionLeg(
        name: "Bus 980", id: "example", transportMode: .bus,
        departureTime: "15:49", fromStation: "Anenská", arrivalTime: "16:13", toStation: "Frýdlant"
    )
    let itinerary = TransitConnection(
        timetableIdentifier: "odis", id: "1", departureTime: bus.departureTime, departureStation: bus.fromStation,
        arrivalTime: bus.arrivalTime, arrivalStation: bus.toStation, duration: "24 min", legs: [bus]
    )
    let runner = englishCommandRunner(client: MockIDOSClient(
        loadConnectionDetail: { _, _, _ in .init(connection: itinerary) },
        loadServiceDetail: { id, timetable, _ in
            TransitServiceDetail(id: id, timetable: timetable, name: detailedName, stops: [
                .init(name: bus.fromStation, departureTime: bus.departureTime),
                .init(name: bus.toStation, arrivalTime: bus.arrivalTime),
            ])
        }
    ))
    let arguments = ["detail", "odis:abc", "--format", format]
    let plain = await runner.output(for: arguments)
    let verbose = await runner.output(for: arguments + ["--verbose"])
    #expect(plain.contains("Bus 980"))
    #expect(!plain.contains("863980"))
    #expect(verbose.contains("Bus 980"))
    #expect(verbose.contains("Bus 980 (863980)") == detailedName.contains("863980"))
    #expect(!verbose.contains("Bus 863980"))
    #expect(!verbose.contains("863980 57"))
}

@Test(arguments: ["connections", "departures", "arrivals"], ["text", "markdown", "html", "json"])
func verboseResultsIncludeFullBusLineNumbersWhenAvailable(command: String, format: String) async {
    let serviceID = "odis:1-2041-08.12.2026 15:49:00"
    let unavailableID = "odis:1-2046-08.12.2026 16:11:00"
    var first = connectionResult(id: "1", duration: "20 min", legNames: ["Bus 980"], transportMode: .bus)
    first.legs[0].id = serviceID
    var second = connectionResult(id: "2", duration: "20 min", legNames: ["Bus 980"], transportMode: .bus)
    second.legs[0].id = unavailableID
    let departures = [serviceID, unavailableID].map {
        TransitDeparture(id: $0, time: "15:49", lineName: "Bus 980", transportMode: .bus, destination: "Rožnov")
    }
    let runner = englishCommandRunner(client: MockIDOSClient(
        expectedConnectionTimetable: "odis", connectionResults: [first, second],
        expectedDepartureIsArrival: command == "arrivals", departureResults: departures,
        loadServiceDetail: { id, timetable, language in
            #expect(format != "json")
            #expect(language == .czech)
            #expect(timetable.slug == "odis")
            if id == unavailableID { throw IDOSError.invalidResponse }
            #expect(id == serviceID)
            return TransitServiceDetail(id: id, timetable: timetable, name: "Bus 980 (863980 57)", stops: [])
        }
    ))
    let search = command == "connections" ? ["Praha", "Brno"] : ["--station", "Ostrava,Hrabůvka,Benzina"]
    let arguments = [command] + search + ["-T", "odis", "--format", format]
    let plain = await runner.output(for: arguments)
    #expect(plain.components(separatedBy: "Bus 980").count == 3)
    #expect(!plain.contains("863980"))
    if format == "json" {
        let verbose = await runner.output(for: arguments + ["--verbose"])
        #expect(verbose == plain)
    } else {
        let verbose = await runner.output(for: arguments + ["--verbose", "--language", "cs"])
        #expect(verbose.components(separatedBy: "Bus 980").count == 3)
        #expect(verbose.components(separatedBy: "Bus 980 (863980)").count == 2)
    }
}

@Test func connectionDetailKeepsOtherLegsWhenOneServiceRouteFails() async {
    let firstID = "vlaky:0-123-18.06.2026 11:00:00"
    let secondID = "vlaky:0-456-18.06.2026 12:30:00"
    let itinerary = TransitConnection(
        timetableIdentifier: "vlaky", id: "22", departureTime: "11:00", departureStation: "Praha",
        arrivalTime: "14:00", arrivalStation: "Brno", duration: "3 h", legs: [
            .init(name: "R 1", id: firstID, transportMode: .train, departureTime: "11:00", fromStation: "Praha",
                  arrivalTime: "12:00", toStation: "Pardubice"),
            .init(name: "R 2", id: secondID, transportMode: .train, departureTime: "12:30", fromStation: "Pardubice",
                  arrivalTime: "14:00", toStation: "Brno"),
        ]
    )
    let runner = englishCommandRunner(client: MockIDOSClient(
        loadConnectionDetail: { _, _, _ in .init(connection: itinerary) },
        loadServiceDetail: { id, timetable, _ in
            if id == firstID { throw IDOSError.invalidResponse }
            #expect(id == secondID)
            return TransitServiceDetail(id: id, timetable: timetable, name: "R 2", stops: [
                .init(name: "Pardubice", departureTime: "12:30"),
                .init(name: "Svitavy", departureTime: "13:10"),
                .init(name: "Brno", departureTime: "14:00"),
            ])
        }
    ))
    let output = await runner.output(for: ["detail", "vlaky:abc", "--verbose", "--detail"])
    let shorthand = await runner.output(for: ["vlaky:abc", "--detail", "--plain"])
    let compact = await runner.output(for: ["vlaky:abc", "--plain"])
    #expect(!compact.contains("kastan detail "))
    #expect(compact.contains("Svitavy"))
    for result in [output, shorthand] {
        #expect(result.contains("kastan detail vlaky:0-123-18.06.2026@11:00:00"))
        #expect(result.contains("kastan detail vlaky:0-456-18.06.2026@12:30:00"))
    }
    #expect(output.contains("R 1\n"))
    #expect(output.contains("12:00"))
    #expect(output.contains("R 2\n"))
    #expect(output.contains("13:10"))
    #expect(output.contains("Svitavy"))
    #expect(output.components(separatedBy: "The full service route is unavailable.").count == 2)
}

@Test(arguments: [
    "396829589", "vlaky:", "../vlaky:abc", "not a reference", "fm:0-1066-31.02.2026@11:07:00",
    "https://example.test/vlaky/spojeni/prehled/?p=abc", "http://idos.cz/vlaky/spojeni/prehled/?p=abc",
    "https://idos.cz/vlaky/odjezdy/?p=abc", "https://idos.cz/vlaky/spojeni/prehled/?p=one&p=two",
])
func detailRejectsInvalidReferencesBeforeFetching(input: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(for: ["detail", input])
    #expect(output.contains("Invalid detail link."))
    #expect(output.contains("kastan connections --detail"))
}

@Test func detailSearchLinksOnlyDatedServicesEvenWithoutAJourneyPermalink() async throws {
    var connection = connectionResult(id: "1", duration: "6 h", legNames: ["R 1", "Walk", "R 2", "R 3", "R 4", "R 5"])
    connection.legs[0].id = "vlaky:0-123-18.06.2026 12:00:00"
    connection.legs[1].transportMode = .walk
    connection.legs[1].id = "vlaky:0-234-18.06.2026 13:00:00"
    connection.legs[2].id = "invalid"
    connection.legs[3].id = "0-345-18.06.2026 15:00:00"
    connection.legs[5].id = "vlaky:0-456-18.06.2026 17:00:00"
    let runner = englishCommandRunner(client: MockIDOSClient(
        connectionResults: [connection],
        loadConnectionDetail: { [connection] _, _, _ in .init(connection: connection) },
        loadServiceDetail: { _, _, _ in
            Issue.record("Rendering references should not fetch service routes")
            throw IDOSError.invalidResponse
        }
    ))
    let args = ["Praha", "Brno", "-T", "vlaky", "--detail"]
    let output = await runner.output(for: ["connections"] + args)
    #expect(output.contains("🕒"))
    #expect(!output.contains("Connection detail:"))
    #expect(output.components(separatedBy: "kastan detail ").count == 3)
    let search = try jsonDictionary(await runner.output(for: args + ["-o", "json"]))
    let match = try #require((search["connections"] as? [[String: Any]])?.first)
    #expect(match["detailReference"] == nil)
    let detail = try jsonDictionary(await runner.output(for: ["vlaky:abc", "--detail", "-o", "json"]))
    for result in [match, detail] {
        let legs = try #require(result["legs"] as? [[String: Any]])
        #expect(legs.map { $0["id"] as? String } == connection.legs.map(\.id))
        #expect(legs.map { $0["detailReference"] as? String } == [
            "vlaky:0-123-18.06.2026@12:00:00", nil, nil, nil, nil, "vlaky:0-456-18.06.2026@17:00:00"
        ])
    }
}

@Test func detailDocumentsBothInputsAndRejectsUnsupportedFormats() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let help = await runner.output(for: ["detail", "--help"])
    let empty = await runner.output(for: ["detail"])
    let wrongFormat = await runner.output(for: ["detail", "vlaky:abc", "-o", "pdf"])
    #expect(help.contains("\n  kastan detail <reference> [-v] [--detail] [-c]"))
    #expect(help.contains("\n  --detail"))
    #expect(help.contains("\n  kastan detail <service-id> [-T id] [-v]"))
    #expect(help.contains("-c, --add-to-calendar"))
    #expect(help.contains("-v, --verbose"))
    let unwrappedHelp = help.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(unwrappedHelp.contains("Show each full service route, mark boarding and alighting"))
    #expect(!help.contains("Show tariff zones"))
    #expect(help.contains("kastan connections Praha Brno -T vlaky -l 1 --detail"))
    #expect(help.contains("-T, --timetable"))
    #expect(unwrappedHelp.contains("Open the linked connection or service"))
    #expect(unwrappedHelp.contains("ics — calendar file for the linked connection or service"))
    #expect(empty.contains("Usage: kastan detail <reference>"))
    #expect(wrongFormat.contains("Invalid output format: pdf"))
}

@Test func connectionDetailRejectsUnsupportedDataSources() async {
    let runner = CommandRunner(dataSourceRegistry: .builtIn)
    let output = await runner.output(for: ["detail", "mock:connection:1", "--source", "mock", "--language", "en"])
    #expect(output.contains("Connection details are not available"))
}

@Test func connectionCommandHighlightsDirectAndShortestResultsIndependently() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(connectionResults: [
            connectionResult(id: "1", duration: "3 h 40 min", legNames: ["R 1"]),
            connectionResult(id: "2", duration: "3 h 15 min", legNames: ["R 2", "R 3"]),
            connectionResult(id: "3", duration: "3 h 50 min", legNames: ["R 4", "R 5"]),
        ])
    ).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--limit", "3", "-v"]
    )
    let lines = output.split(separator: "\n")
    let first = lines.first { $0.hasPrefix("1. ") }
    let second = lines.first { $0.hasPrefix("2. ") }
    let third = lines.first { $0.hasPrefix("3. ") }

    #expect(first?.contains("➡️  Direct") == true)
    #expect(first?.contains("⚡ Shortest") == false)
    #expect(second?.contains("➡️  Direct") == false)
    #expect(second?.contains("⚡ Shortest") == true)
    #expect(third?.contains("➡️  Direct") == false)
    #expect(third?.contains("⚡ Shortest") == false)
    #expect(third?.contains("🕒") == true)
}

@Test func connectionCommandHighlightsAllResultsTiedForShortestDuration() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(connectionResults: [
            connectionResult(id: "1", duration: "2 h 5 min", legNames: ["R 1"]),
            connectionResult(id: "2", duration: "125 min", legNames: ["R 2", "R 3"]),
        ])
    ).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--limit", "2", "-v"]
    )
    let resultHeadings = output.split(separator: "\n").filter { $0.hasPrefix("1. ") || $0.hasPrefix("2. ") }

    #expect(resultHeadings.count == 2)
    #expect(resultHeadings.allSatisfy { $0.contains("⚡ Shortest") })
}

@Test(arguments: ["text", "markdown", "html"])
func connectionBadgesFollowTheTimeSummaryAndAppearOnlyInVerboseOutput(format: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let arguments = ["connections", "Praha", "Brno", "-T", "vlaky", "-l", "1", "-o", format]
    let concise = await runner.output(for: arguments)
    let verbose = await runner.output(for: arguments + ["--verbose"])

    for label in ["➡️  Direct", "⚡ Shortest"] {
        #expect(!concise.contains(label))
    }
    let labels = "➡️  Direct · ⚡ Shortest"
    let suffix = format == "html" ? "<span class=\"badges\">\(labels)</span>" : labels
    #expect(verbose.contains("(3 hod 40 min) — \(suffix)"))
    #expect(concise.contains("🕒"))
}

@Test(arguments: ["text", "markdown", "html"])
func connectionHeadingsKeepTheRouteWhenLegsDoNotShowBothEndpoints(format: String) async {
    let withLegs = connectionResult(id: "1", duration: "4 h", legNames: ["R 1", "R 2"])
    var differentDeparture = withLegs
    differentDeparture.id = "2"
    differentDeparture.legs[0].fromStation = "Praha-Libeň"
    var differentArrival = withLegs
    differentArrival.id = "3"
    differentArrival.legs[1].toStation = "Brno-Židenice"
    let withoutLegs = connectionResult(id: "4", duration: "", legNames: [])
    let runner = englishCommandRunner(client: MockIDOSClient(connectionResults: [
        withLegs, differentDeparture, differentArrival, withoutLegs,
    ]))

    let output = await runner.output(for: ["connections", "Praha", "Brno", "-T", "vlaky", "-l", "4", "-o", format])
    let headings = output.split(separator: "\n").filter { $0.contains("🕒") }

    #expect(headings.map { $0.contains("Praha hl.n.") && $0.contains("Brno hl.n.") } == [false, true, true, true])
    #expect(headings.map { $0.contains("(4 h)") } == [true, true, true, false])
    #expect(headings.allSatisfy { !$0.contains("()") })
    #expect(output.contains("Pardubice hl.n."))
}

@Test func connectionCommandPassesLimitToIDOSRequest() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedConnectionResultLimit: 12,
            validatesConnectionResultLimit: true
        )
    ).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--limit", "12"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
}

@Test func connectionCommandMarksUnknownTransportAsGenericRoute() async {
    let runner = englishCommandRunner(
        client: MockIDOSClient(connectionResults: [
            connectionResult(id: "1", duration: "4 h", legNames: ["Mystery service"], transportMode: nil),
        ])
    )
    let text = await runner.output(
        for: ["connections", "Praha", "Brno", "--timetable", "vlaky", "--limit", "1"]
    )
    let markdown = await runner.output(
        for: ["connections", "Praha", "Brno", "--timetable", "vlaky", "--format", "markdown", "--limit", "1"]
    )

    #expect(text.contains("   🛣️ Mystery service"))
    #expect(markdown.contains("| 🛣️ Mystery service |"))
}

@Test func connectionCommandPrintsVerboseConnections() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--limit", "1", "--verbose"]
    )

    #expect(output.contains("         🗺️ tariff zone P\n         platform 4"))
    #expect(!output.contains("kastan detail "))
    #expect(output.contains("      🏢 České dráhy, a.s."))
    #expect(output.contains("      ⏱️ Currently no delay"))
}

@Test(arguments: ["text", "markdown", "html"])
func connectionsShowTypicalPunctualityOnlyWithVerbose(format: String) async {
    let historical = [
        ("Departure tends to be on time", "Odjezd bývá včas"),
        ("Příjezd bývá včas", "Příjezd bývá včas"),
        ("Departure tends to be delayed", "Odjezd bývá zpožděn"),
        ("Arrival tends to be delayed", "Příjezd bývá zpožděn"),
    ]
    let statuses = historical.map(\.0) + ["Currently no delay", "Delay 12 min"]
    let connections = statuses.enumerated().map { index, status in
        var connection = connectionResult(id: String(index), duration: "4 h", legNames: ["R \(index)"])
        connection.legs[0].delay = status
        return connection
    }
    let runner = englishCommandRunner(client: MockIDOSClient(connectionResults: connections))
    let arguments = ["connections", "Praha", "Brno", "-T", "vlaky", "-l", "6", "-o", format, "--language", "cs"]
    let plain = await runner.output(for: arguments)
    let verbose = await runner.output(for: arguments + ["--verbose"])

    for (_, label) in historical {
        #expect(!plain.contains(label))
        #expect(verbose.components(separatedBy: label).count == 2)
    }
    for label in ["Aktuálně bez zpoždění", "Delay 12 min"] {
        #expect(!plain.contains(label))
        #expect(verbose.contains(label))
    }
}

@Test func connectionCommandRequestsViaPlaces() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedVia: ["Pardubice", "Olomouc"])).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky",
            "--via", "Pardubice", "--via=Olomouc", "--limit", "1",
        ]
    )

    #expect(output.contains("🧭 Connections Praha → Brno via Pardubice, Olomouc (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandAcceptsShortOptions() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedIsArrival: true,
            expectedOnlyDirect: true,
            expectedVia: ["Pardubice"],
            expectedMaxTransfers: 0,
            expectedMinimumTransferTime: 10
        )
    ).output(
        for: [
            "connections", "-f", "Praha", "-t", "Brno", "-T", "vlaky", "-d", "18.6.2026",
            "-m", "15:00", "-a", "-x", "-V", "Pardubice", "-X", "0", "-M", "10", "-v", "-l", "1",
        ]
    )

    #expect(output.contains("🧭 Connections Praha → Brno via Pardubice (Trains)"))
    #expect(output.contains("         🗺️ tariff zone P\n         platform 4"))
}

@Test func connectionCommandAcceptsCombinedShortFlags() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedOnlyDirect: true)
    ).output(
        for: ["connections", "-vx", "-f", "Praha", "-t", "Brno", "-T", "vlaky", "-l", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("         🗺️ tariff zone P\n         platform 4"))
}

@Test func rootCommandAcceptsCombinedShortFlagsBeforeRoute() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedOnlyDirect: true)
    ).output(
        for: ["-vx", "Praha", "Brno", "-T", "vlaky", "-l", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("         🗺️ tariff zone P\n         platform 4"))
}

@Test func rootCommandAcceptsCombinedShortFlagsWithValueOptionAtEnd() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedOnlyDirect: true)
    ).output(
        for: ["-vxT", "vlaky", "Praha", "Brno", "-l", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("         🗺️ tariff zone P\n         platform 4"))
}

@Test func connectionCommandAcceptsHyphenRouteExpression() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha-Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func rootCommandAcceptsHyphenRouteExpression() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["Praha-Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func rootCommandRecognizesAPlainHyphenatedStationWithoutSelectingIt() async {
    let name = "frýdek-místek"
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: "Frýdek-Místek", description: "station")
    let client = MockIDOSClient(
        expectedDepartureTimetable: "vlaky", expectedStation: name,
        departureResults: [TransitDeparture(
            timetableIdentifier: "vlaky", id: "vlaky:0-74552-18.06.2026 12:04:00", time: "12:04",
            lineName: "R 1", transportMode: .train, destination: "Ostrava"
        )],
        stationResultsByPrefix: [name: [station]]
    )
    let runner = englishCommandRunner(client: client)
    let output = await runner.output(for: [name, "-T", "vlaky"])
    #expect(output.contains("🚏 Departures \(name) (Trains)"))
    let linked = await runner.output(for: [name, "-T", "vlaky", "--detail", "--lang", "cs", "--plain"])
    #expect(linked.contains("Odjezdy \(name) (Vlaky)"))
    #expect(linked.contains("\n   kastan detail vlaky:0-74552-18.06.2026@12:04:00 --plain"))
    #expect(!linked.contains("🔗"))
    #expect(!linked.contains("\u{001B}[90m"))
}

@Test func connectionOptionsDistinguishAHyphenRouteWithoutAStationLookup() async {
    let client = MockIDOSClient(expectedOnlyDirect: true, rejectsSuggestions: true)
    let output = await englishCommandRunner(client: client).output(for: ["Praha-Brno", "-T", "vlaky", "--direct"])
    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
}

@Test func rootCommandDistinguishesAQualifiedHyphenatedStationFromARoute() async {
    let name = "Frýdek-Místek"
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: "9802")
    let destination = TransitSuggestion(timetableIdentifier: "vlaky", text: "Brno", description: "station", value: "100003", value2: "321")
    let client = MockIDOSClient(
        expectedToSelection: TransitPlaceSelection(suggestion: destination),
        expectedDepartureTimetable: "vlaky", expectedStation: name,
        expectedStationSelection: TransitPlaceSelection(suggestion: station),
        suggestionResultsByPrefix: ["Brno": [destination]], stationResultsByPrefix: [name: [station]]
    )
    let runner = englishCommandRunner(client: client)
    let departures = await runner.output(for: ["\(name) (stanice)", "-T", "vlaky"])
    let filteredDepartures = await runner.output(for: [name, "--place-type", "only:station", "-T", "vlaky"])
    let connections = await runner.output(for: ["Praha-Brno (stanice)", "-T", "vlaky"])

    #expect(departures.contains("🚏 Departures \(name) (Trains)"))
    #expect(filteredDepartures.contains("🚏 Departures \(name) (Trains)"))
    #expect(connections.contains("🧭 Connections Praha → Brno (Trains)"))
}

@Test func connectionCommandAcceptsTwoPositionalPlaces() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha", "Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func rootCommandAcceptsTwoPositionalPlaces() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["Praha", "Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test(arguments: [
    ["vlaky", "Praha", "Brno"],
    ["connections", "vlaky", "Praha", "Brno"],
    ["-l", "1", "trains", "Praha", "--time", "12:00", "Brno"],
])
func knownTimetableCanPrecedeTwoPlaces(arguments: [String]) async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: arguments)
    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
}

@Test(arguments: [
    ["departures", "fm", "Frýdek,Na,veselé"]: false,
    ["departures", "frydekmistek", "--arrival", "Frýdek,Na,veselé"]: true,
    ["departures", "MHD Frýdek-Místek", "Frýdek,Na,veselé", "-l", "1"]: false,
    ["departures", "frý mís", "Frýdek,Na,veselé"]: false,
    ["arrivals", "fm", "Frýdek,Na,veselé"]: true,
    ["arrivals", "fm", "Frýdek,Na,veselé", "--departure"]: false,
    ["arrivals", "-p", "fm", "Frýdek,Na,veselé"]: false,
    ["arrivals", "fm", "Frýdek,Na,veselé", "--arrival"]: true,
    ["arrivals", "-a", "fm", "Frýdek,Na,veselé"]: true,
])
func knownTimetableCanPrecedeABoardStation(arguments: [String], arrival: Bool) async {
    let client = MockIDOSClient(
        expectedDepartureTimetable: "frydekmistek", expectedStation: "Frýdek,Na,veselé",
        expectedDepartureIsArrival: arrival, rejectsSuggestions: true
    )
    let output = await englishCommandRunner(client: client).output(for: arguments)
    #expect(output.contains(arrival ? "🚏 Arrivals Frýdek,Na,veselé" : "🚏 Departures Frýdek,Na,veselé"))
}

@Test func loneTimetableShortcutRemainsADepartureStation() async {
    let client = MockIDOSClient(expectedDepartureTimetable: "vlakyautobusymhdvse", expectedStation: "fm")
    let output = await englishCommandRunner(client: client).output(for: ["departures", "fm"])
    #expect(output.contains("🚏 Departures fm (All timetables)"))
}

@Test(arguments: [
    ["departures", "custom-id", "Praha"],
    ["departures", "fm", "Praha", "-T", "odis"],
])
func departuresRejectUnknownOrDuplicatePositionalTimetables(arguments: [String]) async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: arguments)
    #expect(output.contains("Usage: kastan departures"))
}

@Test(arguments: [
    "Žďár nad Sázavou": "zdarnadsazavou", "Zdar nad Sazavou": "zdarnadsazavou",
    "mhd  ZDAR nad sazavou": "zdarnadsazavou", "Vlaky + autobusy": "vlakyautobusy",
    "Vsechny jizdni rady": "vlakyautobusymhdvse", "MHD Jablonec nad Nisou": "jablonec",
])
func connectionSearchAcceptsTimetableNames(name: String, identifier: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient(expectedConnectionTimetable: identifier))
    for arguments in [["Praha", "Brno", "-T", name], ["connections", name, "Praha", "Brno"]] {
        let output = await runner.output(for: arguments)
        #expect(output.contains("🧭 Connections Praha → Brno"))
    }
}

@Test(arguments: [
    "vla aut": "vlakyautobusy", "TRA  bu": "vlakyautobusy", "vla": "vlasim", "vlaky": "vlaky",
    "ž n s": "zdarnadsazavou", "Z N S": "zdarnadsazavou", "ž sá": "zdarnadsazavou",
    "MHD žď n sá": "zdarnadsazavou", "frý mís": "frydekmistek", "zl otr": "zlin",
    "úst n lab": "ustinadlabem", "id jm": "idsjmk", "jabl n ni": "jablonec",
])
func timetablePrefixesWorkWithAndWithoutTheOption(query: String, identifier: String) async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(expectedConnectionTimetable: identifier))
    for arguments in [[query, "Praha", "Brno"], ["connections", query, "Praha", "Brno"], ["Praha", "Brno", "-T", query]] {
        let output = await runner.output(for: arguments)
        #expect(output.contains("🧭 Connections Praha → Brno"))
    }
    let output = await runner.output(for: ["suggest", "Praha", "--timetable=\(query)", "-o=json"])
    let json = try jsonDictionary(output)
    #expect((json["timetable"] as? [String: Any])?["slug"] as? String == identifier)
}

@Test func timetablePrefixesRespectWordOrderAndPreserveCustomSlugs() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let invalid = await runner.output(for: ["suggest", "Praha", "-T", "aut vla"])
    #expect(invalid.contains("Invalid timetable"))
    let custom = await runner.output(for: ["suggest", "Praha", "-T", "custom-id", "-o=json"])
    #expect((try jsonDictionary(custom)["timetable"] as? [String: Any])?["slug"] as? String == "custom-id")
}

@Test(arguments: [AppLanguage.czech, .english])
func timetableOptionAcceptsEveryListedName(language: AppLanguage) async throws {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let localization = Localization(language: language)
    let outputLanguage = language == .czech ? "en" : "cs"
    for timetable in TransitTimetable.known {
        let name = localization.timetableName(timetable)
        let output = await runner.output(for: [
            "suggest", "Praha", "--timetable=\(name)", "--language", outputLanguage, "-o=json",
        ])
        let json = try jsonDictionary(output)
        #expect((json["timetable"] as? [String: Any])?["slug"] as? String == timetable.identifier, "\(name)")
    }
}

@Test(arguments: [
    "v": "vlaky", "t": "vlaky",
    "a": "autobusy", "b": "autobusy",
    "va": "vlakyautobusy", "av": "vlakyautobusy", "tb": "vlakyautobusy", "bt": "vlakyautobusy",
    "vše": "vlakyautobusymhdvse", "vse": "vlakyautobusymhdvse", "all": "vlakyautobusymhdvse",
    "praha": "pid", "pha": "pid", "bm": "idsjmk", "jmk": "idsjmk",
    "ha": "havirov", "hav": "havirov", "hb": "havlickuvbrod", "fm": "frydekmistek",
    "tr": "trebic", "tri": "trinec", "kv": "karlovyvary", "ko": "kolin", "ml": "marianskelazne",
    "žr": "zdarnadsazavou", "zr": "zdarnadsazavou", "šU": "sumperk", "dč": "decin",
    "únl": "ustinadlabem", "unl": "ustinadlabem", "úl": "ustinadlabem", "ul": "ustinadlabem",
    "nmnm": "novemestonamorave", "nmm": "novemestonamorave", "zao": "zlin", "zo": "zlin",
])
func idosTimetableShortcutsResolveToCatalogIDs(shortcut: String, identifier: String) async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(expectedConnectionTimetable: identifier))
    for arguments in [[shortcut, "Praha", "Brno"], ["Praha", "Brno", "-T", shortcut]] {
        let output = await runner.output(for: arguments)
        #expect(output.contains("🧭 Connections Praha → Brno"))
    }

    let suggestions = await runner.output(for: ["suggest", "Praha", "--timetable=\(shortcut.uppercased())", "-o=json"])
    let json = try jsonDictionary(suggestions)
    #expect((json["timetable"] as? [String: Any])?["slug"] as? String == identifier)
}

@Test func cityShortcutsCoverTheCatalogAndOnlyShareExpectedInitials() {
    let catalog = TransitTimetable.known
    let ids = Set(catalog.map(\.identifier))
    let aliases = IDOSTimetableShortcuts.byIdentifier
    #expect(Set(aliases.keys).isSubset(of: ids))
    for timetable in catalog {
        let id = timetable.identifier
        #expect(IDOSTimetableShortcuts.identifiers(for: id).isEmpty)
        let prefix = "Urban Public Transport "
        guard timetable.displayName.hasPrefix(prefix) else { continue }
        let shortcuts = aliases[id] ?? []
        for shortcut in shortcuts {
            let plain = shortcut.folding(options: .diacriticInsensitive, locale: Locale(identifier: "cs_CZ"))
            #expect(IDOSTimetableShortcuts.identifiers(for: plain).contains(id))
        }
        #expect(([id] + shortcuts).contains { $0.count <= 3 && ($0 == id || IDOSTimetableShortcuts.identifiers(for: $0) == [id]) })

        let words = timetable.displayName.dropFirst(prefix.count).split { $0 == " " || $0 == "-" }
        guard words.count > 1 else { continue }
        for parts in [words, words.filter({ !["n.", "nad", "na", "a"].contains($0) })] {
            let initials = String(parts.compactMap(\.first))
            let plain = initials.folding(options: .diacriticInsensitive, locale: Locale(identifier: "cs_CZ")).lowercased()
            let matches = IDOSTimetableShortcuts.identifiers(for: initials)
            #expect(matches == IDOSTimetableShortcuts.identifiers(for: plain))
            switch plain {
            case "kv": #expect(matches == ["karlovyvary"])
            case "ko": #expect(matches == ["kolin"])
            case "ml": #expect(matches == ["marianskelazne"])
            default: #expect(matches.contains(id))
            }
        }
    }
    let shared = aliases.values.flatMap { $0 }.filter { IDOSTimetableShortcuts.identifiers(for: $0).count > 1 }
    #expect(Set(shared) == ["vm", "kno"])
}

@Test(arguments: [
    ["VM", "Praha", "Brno"], ["connections", "vm", "Praha", "Brno"],
    ["departures", "vm", "Nádraží"],
    ["v mez", "Praha", "Brno"], ["connections", "v m", "Praha", "Brno"], ["Praha", "Brno", "-T", "v mez"],
    ["Praha", "Brno", "-T", "vm"], ["suggest", "Praha", "--timetable=vm"],
    ["vm:abc.123"], ["detail", "VM:abc.123"], ["delay-history", "vm:abc.123"],
])
func ambiguousCityShortcutsShowUsableAlternatives(arguments: [String]) async {
    let runner = englishCommandRunner(client: MockIDOSClient(rejectsSuggestions: true))
    guard case .failure(let message) = await runner.run(arguments) else {
        Issue.record("Expected an ambiguous timetable")
        return
    }
    #expect(message.contains("matches several timetables"))
    #expect(message.contains("val, valasskemezirici"))
    #expect(message.contains("vel, velkemezirici"))
}

@Test func ambiguousCityShortcutsRespectLanguageAndJSON() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(for: ["kno", "Praha", "Brno", "--language", "cs", "-o=json"])
    let message = try #require(try jsonDictionary(output)["error"] as? String)
    #expect(message.contains("Zkratka kno označuje více jízdních řádů"))
    #expect(message.contains("klá, klasterecnadohri — MHD Klášterec nad Ohří"))
    #expect(message.contains("kos, kostelecnadorlici — MHD Kostelec nad Orlicí"))
}

@Test func positionalTimetableKeepsHyphenatedPlaceNamesIntact() async {
    let client = MockIDOSClient(expectedConnectionTimetable: "odis", expectedFrom: "Frýdek-Místek", expectedTo: "Ostrava")
    let output = await englishCommandRunner(client: client).output(for: ["odis", "Frýdek-Místek", "Ostrava"])
    #expect(output.contains("🧭 Connections Frýdek-Místek → Ostrava (ODIS)"))
}

@Test(arguments: [["Brno", "Praha"], ["Brno", "→", "Praha"]])
func placeMatchingATimetableAliasRemainsAnOrigin(arguments: [String]) async {
    let client = MockIDOSClient(expectedConnectionTimetable: "vlakyautobusymhdvse", expectedFrom: "Brno", expectedTo: "Praha")
    let output = await englishCommandRunner(client: client).output(for: arguments)
    #expect(output.contains("🧭 Connections Brno → Praha (All timetables)"))
}

@Test func positionalTimetableMustMatchStopAliases() async throws {
    let file = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(name: "home", station: "Ostrava", timetable: try IDOSTimetable.resolve("odis")))
    try file.save(database)

    let runner = englishCommandRunner(client: MockIDOSClient(), aliasFile: file)
    let output = await runner.output(for: ["vlaky", "home", "Praha"])
    #expect(output.contains("Stop alias home belongs to ODIS, but requested timetable is Trains."))
    let departures = await runner.output(for: ["departures", "vlaky", "home"])
    #expect(departures.contains("Stop alias home belongs to ODIS, but requested timetable is Trains."))
}

@Test func connectionCommandAcceptsAsciiArrowRouteExpression() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha->Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(!output.contains("->"))
    #expect(output.contains("R9"))
}

@Test func rootCommandAcceptsAsciiArrowRouteExpression() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["Praha->Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandAcceptsUnicodeArrowRouteExpression() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha→Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func rootCommandAcceptsUnicodeArrowRouteExpression() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["Praha→Brno", "--timetable", "vlaky", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandPrintsMarkdown() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--format", "markdown", "--limit", "1"]
    )

    #expect(output.contains("## 🧭 Connections"))
    #expect(output.contains("### 1. 🕒 **12:04** → **15:44** (3 hod 40 min)\n"))
    #expect(!output.contains("⏱️ Duration:"))
    #expect(output.contains("| Line | From | Departure | To | Arrival |"))
    #expect(output.contains("| 🚆 <span style=\"color: #008000\">R9 (R 981 Vysočina)</span> | Praha hl.n. | **12:04** | Brno hl.n. | **15:44** |"))
    #expect(output.contains(#"🚆 <span style="color: #008000">R9 (R 981 Vysočina)</span>"#))
    #expect(!output.contains("🆔"))
    #expect(!output.contains("vlaky:0-74552-18.06.2026 12:04:00"))
    #expect(!output.contains("From Tariff Zone"))
    #expect(!output.contains("Currently no delay"))
}

@Test func connectionCommandPrintsVerboseMarkdown() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky",
            "--format", "markdown", "--limit", "1", "--verbose",
        ]
    )

    #expect(output.contains("| Line | From | 🗺️ From Tariff Zone | From Platform | Departure | To | 🗺️ To Tariff Zone | To Platform | Arrival | 🏢 Carrier | ⏱️ Delay |"))
    #expect(output.contains("| 🚆 <span style=\"color: #008000\">R9 (R 981 Vysočina)</span> | Praha hl.n. | P | 4 | **12:04** | Brno hl.n. | 100 |  | **15:44** | České dráhy, a.s. | Currently no delay |"))
    #expect(!output.contains("kastan detail "))
}

@Test func connectionCommandPrintsLocalizedSemanticHTML() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky",
            "--format", "html", "--limit", "1", "--verbose", "--detail", "--language", "cs",
        ]
    )

    #expect(output.contains("<html lang=\"cs\">"))
    #expect(output.contains("<h1>🧭 Spojení</h1>"))
    #expect(output.contains("🕒 <strong>12:04</strong> → <strong>15:44</strong> (3 hod 40 min) — <span class=\"badges\">➡️  Přímý · ⚡ Nejrychlejší</span></h2>"))
    #expect(!output.contains("⏱️ <strong>Doba jízdy:"))
    #expect(output.contains("<span style=\"color: #008000\">R9 (R 981 Vysočina)</span>"))
    #expect(!output.contains("<th scope=\"col\">ID spoje</th>"))
    #expect(output.contains("<p class=\"detail-reference\"><code>kastan detail vlaky:abc</code></p>"))
    #expect(output.contains("Aktuálně bez zpoždění"))
}

@Test func requestedHTMLErrorsStayMachineRecognizableAndEscaped() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "connections", "Praha", "Brno", "--max-transfers=<value>",
            "--format", "html",
        ]
    )

    #expect(output.hasPrefix("<!doctype html>"))
    #expect(output.contains("<h1>❌ Error</h1>"))
    #expect(output.contains("Invalid --max-transfers: &lt;value&gt;"))
    #expect(!output.contains("--max-transfers: <value>"))
}

@Test func connectionCommandPrintsMarkdownWithVia() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedVia: ["Pardubice"])).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--via", "Pardubice",
            "--timetable", "vlaky", "--format", "markdown", "--limit", "1",
        ]
    )

    #expect(output.contains("**Via:** Pardubice"))
}

@Test func connectionCommandPrintsJSONWithTransferLimits() async throws {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedIsArrival: true, expectedMaxTransfers: 0, expectedMinimumTransferTime: 10)
    ).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky",
            "--arrival", "--max-transfers", "0", "--min-transfer-time", "10", "--format", "json", "--limit", "1",
        ]
    )
    let json = try jsonDictionary(output)
    let request = json["request"] as? [String: Any]

    #expect(request?["isArrival"] as? Bool == true)
    #expect(request?["maxTransfers"] as? Int == 0)
    #expect(request?["minimumTransferTime"] as? Int == 10)
    let connection = (json["connections"] as? [[String: Any]])?.first
    #expect(connection?["id"] as? String == "396829589")
    let leg = (connection?["legs"] as? [[String: Any]])?.first
    #expect(leg?["id"] as? String == "vlaky:0-74552-18.06.2026 12:04:00")
    #expect(connection?["isDirect"] as? Bool == true)
    #expect(connection?["isShortest"] as? Bool == true)
}

@Test func connectionCommandPassesAndPrintsEveryAdditionalJourneyOption() async throws {
    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedTransportModeFilter: .init(
                operation: .only,
                modes: [.regionalTrain, .longDistanceBus, .cityMetro]
            ),
            expectedCarrierFilter: .init(operation: .exclude, names: ["RegioJet", "LEO Express"]),
            expectedLineFilter: .init(operation: .only, names: ["R19", "Ex3"]),
            expectedMinimumTransferTime: -1,
            expectedMaximumTransferTime: 360,
            expectedMaximumWalkingTime: 45,
            expectedMaximumCityWalkingTime: 20,
            expectedWalkToNearbyStops: true,
            expectedSameNameWalkingTransfersOnly: false,
            expectedWheelchairAccessibleConnectionsOnly: true,
            expectedLowFloorConnectionsOnly: false,
            expectedPreferTrainsOverBuses: true,
            expectedTrainConnectionsForWheelchairPassengers: false,
            expectedTrainConnectionsForPassengersWithChildren: true,
            expectedConnectionsForPassengersWithBicycles: false,
            expectedPreferBusyRoutes: true,
            expectedBedOrCouchettePreference: .use,
            expectedTrainsWithoutCompulsoryReservationOnly: true
        )
    ).output(
        for: [
            "connections", "Praha", "Brno", "--timetable", "vlaky",
            "--min-transfer-time", "-1",
            "--transport-mode", "only:regional-train",
            "--transport-mode", "only:long-distance-bus",
            "--transport-mode", "only:city-metro",
            "--carrier", "exclude:RegioJet", "--carrier", "exclude: LEO Express ",
            "--line", "only:R19", "--line", "only:Ex3",
            "--max-transfer-time", "360",
            "--max-walking-time", "45",
            "--max-city-walking-time", "20",
            "--walk-to-nearby-stops", "true",
            "--same-name-walking-transfers-only", "false",
            "--wheelchair-accessible-connections-only", "true",
            "--low-floor-connections-only", "false",
            "--prefer-trains-over-buses", "true",
            "--train-connections-for-wheelchair-passengers", "false",
            "--train-connections-for-passengers-with-children", "true",
            "--connections-for-passengers-with-bicycles", "false",
            "--prefer-busy-routes", "true",
            "--bed-or-couchette-preference", "use",
            "--trains-without-compulsory-reservation-only", "true",
            "--format", "json", "--limit", "1",
        ]
    )
    let request = try #require(jsonDictionary(output)["request"] as? [String: Any])

    #expect(request["minimumTransferTime"] as? Int == -1)
    let transportModeFilter = try #require(request["transportModeFilter"] as? [String: Any])
    #expect(transportModeFilter["operation"] as? String == "only")
    #expect(
        transportModeFilter["modes"] as? [String]
            == ["regionalTrain", "longDistanceBus", "cityMetro"]
    )
    let carrierFilter = try #require(request["carrierFilter"] as? [String: Any])
    #expect(carrierFilter["operation"] as? String == "exclude")
    #expect(carrierFilter["names"] as? [String] == ["RegioJet", "LEO Express"])
    let lineFilter = try #require(request["lineFilter"] as? [String: Any])
    #expect(lineFilter["operation"] as? String == "only")
    #expect(lineFilter["names"] as? [String] == ["R19", "Ex3"])
    #expect(request["maximumTransferTime"] as? Int == 360)
    #expect(request["maximumWalkingTime"] as? Int == 45)
    #expect(request["maximumCityWalkingTime"] as? Int == 20)
    #expect(request["walkToNearbyStops"] as? Bool == true)
    #expect(request["sameNameWalkingTransfersOnly"] as? Bool == false)
    #expect(request["wheelchairAccessibleConnectionsOnly"] as? Bool == true)
    #expect(request["lowFloorConnectionsOnly"] as? Bool == false)
    #expect(request["preferTrainsOverBuses"] as? Bool == true)
    #expect(request["trainConnectionsForWheelchairPassengers"] as? Bool == false)
    #expect(request["trainConnectionsForPassengersWithChildren"] as? Bool == true)
    #expect(request["connectionsForPassengersWithBicycles"] as? Bool == false)
    #expect(request["preferBusyRoutes"] as? Bool == true)
    #expect(request["bedOrCouchettePreference"] as? String == "use")
    #expect(request["trainsWithoutCompulsoryReservationOnly"] as? Bool == true)
}

@Test(arguments: ["ics", "ical", "calendar"], [AppLanguage.english, .czech])
func connectionDetailExportsTheLinkedItinerary(format: String, language: AppLanguage) async {
    let summary = language == .czech ? "Spojení Praha hl.n. → Brno hl.n." : "Connection Praha hl.n. → Brno hl.n."
    let calendar = ["BEGIN:VCALENDAR", "VERSION:2.0", "BEGIN:VEVENT", "SUMMARY:🚆 \(summary)", "END:VEVENT",
                    "END:VCALENDAR", ""].joined(separator: "\r\n")
    let runner = englishCommandRunner(client: MockIDOSClient(
        failConnectionsWithNetworkError: true,
        loadPermanentCalendar: { permalink, timetable, selectedLanguage in
            #expect(permalink.absoluteString == "https://idos.cz/vlaky/spojeni/prehled/?p=abc")
            #expect(timetable.identifier == "vlaky")
            #expect(selectedLanguage == language.idosLanguage)
            return calendar
        }
    ))
    let reference = language == .czech ? "vlaky:abc" : "https://idos.cz/en/vlaky/spojeni/prehled/?p=abc"
    let output = await runner.output(
        for: [
            "detail", reference, "--format", format, "--language", language.rawValue, "--plain",
        ]
    )

    #expect(output == calendar)
}

@Test(arguments: ["-c", "--add-to-calendar"], ["text", "markdown", "html", "json"])
func connectionDetailImportsTheLinkedItinerary(flag: String, format: String) async throws {
    let calendar = """
    BEGIN:VCALENDAR
    VERSION:2.0
    BEGIN:VEVENT
    SUMMARY:Praha hl.n. → Brno hl.n.
    END:VEVENT
    END:VCALENDAR
    """
    let runner = englishCommandRunner(
        client: MockIDOSClient(
            failConnectionsWithNetworkError: true,
            loadPermanentCalendar: { permalink, timetable, language in
                #expect(permalink.absoluteString == "https://idos.cz/vlaky/spojeni/prehled/?p=abc")
                #expect(timetable.identifier == "vlaky")
                #expect(language == .english)
                return calendar
            }
        ),
        calendarImporter: MockCalendarImporter(path: "/tmp/kastan-test.ics", expectedCalendar: calendar)
    )
    let reference = flag == "-c" ? "vlaky:abc" : "https://idos.cz/en/vlaky/spojeni/prehled/?p=abc"
    let output = await runner.output(for: ["detail", reference, flag, "-o", format])
    #expect(output.contains("/tmp/kastan-test.ics"))
    if format == "json" {
        let json = try jsonDictionary(output)
        #expect(json["path"] as? String == "/tmp/kastan-test.ics")
        #expect(json["reference"] as? String == "vlaky:abc")
        #expect((json["timetable"] as? [String: Any])?["slug"] as? String == "vlaky")
    } else {
        #expect(output.contains(format == "text" ? "Opened calendar import" : "Calendar Import"))
    }
}

@Test func connectionCommandPrintsJSONWithVia() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedVia: ["Pardubice"])).output(
        for: [
            "connections", "--from", "Praha", "--to", "Brno", "--via", "Pardubice",
            "--timetable", "vlaky", "--format", "json", "--limit", "1",
        ]
    )
    let json = try jsonDictionary(output)
    let request = json["request"] as? [String: Any]

    #expect(request?["via"] as? [String] == ["Pardubice"])
}

@Test func connectionCommandRequestsDirectConnections() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedOnlyDirect: true)).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--direct", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandRequestsArrivalTime() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedIsArrival: true)).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--time", "15:00", "--arrival", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandRequestsDepartureTime() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedIsArrival: false)).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--time", "15:00", "--departure", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandRejectsUnknownOptions() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--unknown"]
    )

    #expect(output.contains("❌ Error: Unknown option: --unknown."))
}

@Test func connectionCommandRejectsUnknownOptionsAsJSON() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--format", "json", "--unknown"]
    )
    let json = try jsonDictionary(output)

    #expect(json["error"] as? String == "Unknown option: --unknown.")
}

@Test func connectionCommandPrintsNetworkErrors() async {
    let output = await englishCommandRunner(client: MockIDOSClient(failConnectionsWithNetworkError: true)).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky"]
    )

    #expect(output.contains("❌ Error: Network request failed. Check your internet connection."))
}

@Test(arguments: [
    ["connections", "frýdek-místek", "ostrava"],
    ["connections", "--from", "frýdek-místek", "--to", "ostrava"],
    ["frýdek-místek → ostrava"],
])
func plainConnectionPlacesGoDirectlyToIDOS(arguments: [String]) async {
    let client = MockIDOSClient(
        expectedConnectionTimetable: IDOSTimetable.defaultTimetable.slug,
        expectedFrom: "frýdek-místek", expectedTo: "ostrava", expectedVia: ["Veřovice", "sí pe"],
        rejectsSuggestions: true
    )
    let result = await englishCommandRunner(client: client).run(arguments + ["--via", "Veřovice", "--via", "sí pe"])
    guard case .success(let output) = result else {
        Issue.record("Expected a connection search without a suggestion lookup")
        return
    }
    #expect(output.contains("R9"))
}

@Test func emptyConnectionResultsDoNotImplyAnAmbiguousPlace() async {
    let client = MockIDOSClient(
        expectedConnectionTimetable: "pid", expectedFrom: "Santoška", expectedTo: "sí pe",
        connectionResults: [], suggestionResultsByPrefix: ["sí pe": ambiguousPIDStationSuggestions()]
    )
    let output = await englishCommandRunner(client: client).output(for: ["connections", "Santoška", "sí pe", "-T", "pid"])
    #expect(output.contains("IDOS returned no connections."))
}

@Test func connectionCommandReportsAmbiguousQualifiedPlaceNames() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(suggestionResultsByPrefix: ["sí pe": ambiguousPIDStationSuggestions()])
    ).output(
        for: ["connections", "Santoška", "sí pe (stop)", "--timetable", "pid"]
    )

    #expect(output.contains("❌ Error: Ambiguous place name: sí pe (stop) (Prague + PID)."))
    #expect(output.contains("1. Sídliště Petrovice - stop (Praha)"))
    #expect(output.contains("2. Sídliště Petřiny - stop (Praha)"))
}

@Test(arguments: ["cs", "en"])
func ambiguousPlaceDescriptionsFollowTheSearchLanguage(language: String) async {
    let name = "Frýdek-Místek"
    let district = "district \(name)"
    let suggestions = [
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station, \(district)",
                          region: district, value: "100003", value2: "9802"),
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "municipality, \(district)",
                          region: district, value: "1", value2: "2242"),
    ]
    let runner = englishCommandRunner(client: MockIDOSClient(suggestionResultsByPrefix: [name: suggestions]))
    let output = await runner.output(for: [
        "connections", "-T", "vlaky", "--from", name, "--to", "Veřovice", "--lang", language,
        "--place-type", "exclude:stop",
    ])
    let station = language == "cs" ? "stanice, okres \(name)" : "station, \(district)"
    let municipality = language == "cs" ? "obec, okres \(name)" : "municipality, \(district)"
    let qualifier = language == "cs" ? "stanice" : "station"

    #expect(output.contains("1. \(name) - \(station)\n   --from '\(name) (\(qualifier))'"))
    #expect(output.contains("2. \(name) - \(municipality)\n"))
}

@Test func placeDescriptionsPreserveProviderSpecificNames() {
    let localization = Localization(language: .czech)
    let detail = "stop (Praha), district Praha, trains, PT, Infocentrum DP"

    #expect(localization.placeDescription(detail, dataSourceID: .idos) == "zastávka (Praha), okres Praha, vlaky, MHD, Infocentrum DP")
    #expect(localization.placeDescription(detail, dataSourceID: "regional") == detail)
}

@Test(arguments: ["--from", "--to", "--via"])
func connectionCommandAcceptsEachPrintedChoiceForPlacesWithTheSameName(option: String) async throws {
    let name = "Frýdek-Místek"
    let suggestions = [
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: "9802"),
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "municipality", value: "1", value2: "2242"),
    ]
    let initial = ["connections", "-T", "vlaky", "--via", "Pardubice"]
    let from = option == "--from" ? [] : ["--from", "Praha"]
    let to = option == "--to" ? [] : ["--to", "Brno"]
    let arguments = initial + from + to
    var lookup = [name: suggestions]
    for (index, city) in ["Praha", "Brno", "Pardubice"].enumerated() {
        lookup[city] = [TransitSuggestion(timetableIdentifier: "vlaky", text: city, description: "municipality",
                                          value: "1", value2: String(index + 1))]
    }
    let runner = englishCommandRunner(client: MockIDOSClient(suggestionResultsByPrefix: lookup))
    guard case .failure(let output) = await runner.run(arguments + [option, name, "--place-type", "exclude:stop"]) else {
        Issue.record("Expected an ambiguity for \(option)")
        return
    }
    #expect(output.contains("1. Frýdek-Místek - station"))
    #expect(output.contains("2. Frýdek-Místek - municipality"))

    let prefix = "   \(option) '"
    let values = output.split(separator: "\n").filter { $0.hasPrefix(prefix) && $0.hasSuffix("'") }
        .map { String($0.dropFirst(prefix.count).dropLast()) }
    try #require(values.count == suggestions.count)
    #expect(Set(values).count == 2)

    for (suggestion, value) in zip(suggestions, values) {
        let selection = try #require(TransitPlaceSelection(suggestion: suggestion))
        let client = MockIDOSClient(
            expectedFrom: option == "--from" ? name : "Praha",
            expectedTo: option == "--to" ? name : "Brno",
            expectedFromSelection: option == "--from" ? selection : nil,
            expectedToSelection: option == "--to" ? selection : nil,
            expectedVia: option == "--via" ? ["Pardubice", name] : ["Pardubice"],
            expectedViaSelections: option == "--via" ? [nil, selection] : nil,
            suggestionResultsByPrefix: [name: suggestions]
        )
        guard case .success = await englishCommandRunner(client: client).run(arguments + [option, value]) else {
            Issue.record("The printed choice did not work for \(option): \(value)")
            continue
        }
    }
}

@Test func placeChoiceKeepsAValueStartingWithAHyphenAttached() async {
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: "-Výhon", description: "station", value: "100003", value2: "123")
    let otherStation = TransitSuggestion(timetableIdentifier: "vlaky", text: "Výhonek", description: "station", value: "100003", value2: "456")
    let client = MockIDOSClient(expectedFrom: "-Výhon", expectedFromSelection: TransitPlaceSelection(suggestion: station),
                                suggestionResultsByPrefix: ["Výh": [station, otherStation]])
    let runner = englishCommandRunner(client: client)
    let arguments = ["connections", "-T", "vlaky", "--to", "Brno"]
    let output = await runner.output(for: arguments + ["--from", "Výh (station)"])
    let choice = "--from='-Výhon @place:idos/vlaky/100003%1F123'"
    #expect(output.contains(choice))
    guard case .success = await runner.run(arguments + [choice.replacingOccurrences(of: "'", with: "")]) else {
        Issue.record("Expected the attached choice to accept a place starting with a hyphen")
        return
    }
}

@Test func connectionCommandRejectsMalformedSelectionsAndSelectionsForAnotherTimetable() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let arguments = ["connections", "-T", "pid", "--to", "Praha", "--from"]
    let malformed = await runner.output(for: arguments + ["Frýdek-Místek @place:idos/vlaky/%ZZ"])
    let wrongTimetable = await runner.output(for: arguments + ["Frýdek-Místek @place:idos/vlaky/100003%1F9802"])
    #expect(malformed.contains("Invalid place selection for --from."))
    #expect(wrongTimetable.contains("Use the place selection for --from with --source idos --timetable vlaky."))
}

@Test(arguments: [" (stanice)", " stanice", ", stanice", ",stanice", " s", " (station)", " STANICE"])
func connectionCommandAcceptsNaturalStationQualifiers(suffix: String) async {
    let name = "Frýdek-Místek"
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station, district Frýdek-Místek",
                                    value: "100003", value2: "9802")
    let municipality = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "municipality",
                                         value: "1", value2: "2242")
    let client = MockIDOSClient(
        expectedFrom: name, expectedFromSelection: TransitPlaceSelection(suggestion: station),
        suggestionResultsByPrefix: [name: [municipality, station]]
    )
    let result = await englishCommandRunner(client: client).run(["connections", "-T", "vlaky", "--from", name + suffix, "--to", "Brno"])
    guard case .success = result else {
        Issue.record("Expected the station qualifier \(suffix) to resolve to \(name)")
        return
    }
}

@Test func connectionCommandPreservesAnExactNameEndingInATypeLabel() async {
    let name = "Obec, stanice"
    let stop = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "stop", value: "103", value2: "123")
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: "456")
    let client = MockIDOSClient(expectedFrom: name, suggestionResultsByPrefix: [name: [stop, station]])
    let result = await englishCommandRunner(client: client).run(["connections", "-T", "vlaky", "--from", name, "--to", "Brno"])
    guard case .success = result else {
        Issue.record("Expected a literal stop name to keep priority")
        return
    }
}

@Test func connectionCommandRejectsAnUnavailablePlaceType() async {
    let name = "Frýdek-Místek"
    let municipality = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "municipality")
    let client = MockIDOSClient(suggestionResultsByPrefix: [name: [municipality]])
    let output = await englishCommandRunner(client: client).output(for: ["connections", "-T", "vlaky", "--from", "\(name) s", "--to", "Brno"])
    #expect(output.contains("No place of type “station” was found for “Frýdek-Místek”."))
}

@Test func connectionCommandShowsExactChoicesWhenThePlaceTypeIsStillAmbiguous() async {
    let name = "Frýdek-Místek"
    let suggestions = [
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station, district Frýdek-Místek", value: "100003", value2: "9802"),
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station, district other", value: "100003", value2: "1234"),
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "municipality", value: "1", value2: "2242"),
    ]
    let client = MockIDOSClient(suggestionResultsByPrefix: [name: suggestions])
    let output = await englishCommandRunner(client: client).output(for: ["connections", "-T", "vlaky", "--from", "\(name) (station)", "--to", "Brno"])

    #expect(output.contains("--from '\(name) @place:idos/vlaky/100003%1F9802'"))
    #expect(output.contains("--from '\(name) @place:idos/vlaky/100003%1F1234'"))
    #expect(!output.contains("1%1F2242"))
}

@Test func connectionCommandLimitsMaximumTransfers() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedMaxTransfers: 0)).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--max-transfers", "0", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test(arguments: [["suggest"], ["suggest", "--stations-only"]])
func placeLookupFiltersByTypeBeforeApplyingTheLimit(command: [String]) async throws {
    let name = "Frýdek-Místek"
    let candidates = [
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "stop", value: "301003", value2: "1"),
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: "9802"),
    ]
    let client = MockIDOSClient(suggestionResultsByPrefix: [name: candidates], stationResultsByPrefix: [name: candidates])
    let output = await englishCommandRunner(client: client).output(for: command + ["\(name) (stanice)", "-T", "vlaky", "-l", "1", "-o", "json"])
    let json = try jsonDictionary(output)
    let rows = try #require(json["suggestions"] as? [[String: Any]])
    #expect(rows.count == 1)
    #expect(rows.first?["value2"] as? String == "9802")
}

@Test(arguments: [["suggest"], ["suggest", "--stations-only"]], [
    ["--place-type", "only:stanice", "--place-type=only:stop"],
    ["--place-type", "exclude:municipality", "--place-type=exclude:borough"],
])
func placeLookupCombinesRepeatedTypeFilters(command: [String], filters: [String]) async throws {
    let name = "Frýdek-Místek"
    let candidates = ["municipality", "borough", "station", "stop"].map { kind in
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: kind)
    }
    let client = MockIDOSClient(suggestionResultsByPrefix: [name: candidates], stationResultsByPrefix: [name: candidates])
    let output = await englishCommandRunner(client: client).output(for: command + [name, "-T", "vlaky", "-l", "2", "-o", "json"] + filters)
    let lookup = try jsonDictionary(output)
    let rows = try #require(lookup["suggestions"] as? [[String: Any]])
    #expect(rows.compactMap { $0["description"] as? String } == ["station", "stop"])
}

@Test func connectionsUseTheTypeFilterForAllSearchedPlaces() async {
    let names = ["Frýdek-Místek", "Brno", "Pardubice"]
    let stations = names.enumerated().map { index, name in
        TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: String(index + 1))
    }
    let suggestions = Dictionary(uniqueKeysWithValues: stations.map { station in
        (station.text, [TransitSuggestion(timetableIdentifier: "vlaky", text: station.text, description: "municipality"), station])
    })
    let selections = stations.map(TransitPlaceSelection.init(suggestion:))
    let client = MockIDOSClient(
        expectedFrom: names[0], expectedTo: names[1], expectedFromSelection: selections[0], expectedToSelection: selections[1],
        expectedVia: [names[2]], expectedViaSelections: [selections[2]], suggestionResultsByPrefix: suggestions
    )
    let result = await englishCommandRunner(client: client, aliasFile: temporaryAliasFile()).run([
        "connections", "-T", "vlaky", "--from", names[0], "--to", names[1], "--via", names[2], "--place-type", "exclude:municipality",
    ])
    guard case .success = result else {
        Issue.record("Expected the connection search to select all three stations")
        return
    }
}

@Test func connectionTypeFilterAlsoAppliesToAQualifiedPlace() async {
    let name = "Frýdek-Místek"
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: "9802")
    let municipality = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "municipality", value: "1", value2: "2242")
    let runner = englishCommandRunner(client: MockIDOSClient(suggestionResultsByPrefix: [name: [municipality, station]]))
    let output = await runner.output(for: [
        "connections", "-T", "vlaky", "--from", "\(name) (stanice)", "--to", "Brno", "--place-type", "exclude:station",
    ])
    #expect(output.contains("No place matching --place-type was found for --from value “Frýdek-Místek (stanice)”."))
}

@Test(arguments: [
    ["suggest", "Praha"], ["suggest", "--stations-only", "Praha"], ["departures", "Praha"],
    ["connections", "Praha", "Brno"], ["Praha", "Brno"], ["Frýdek-Místek"],
    ["station-timetables", "-L", "154", "-f", "Strašnická", "-t", "Sídliště Libuš"],
    ["aliases", "add", "home", "--station", "Praha", "-T", "vlaky"],
], [
    ["--place-type", "only:station", "--place-type=exclude:municipality"],
    ["--place-type=exclude:municipality", "--place-type", "only:station"],
])
func placeTypeFilterRejectsConflictingOperations(command: [String], filters: [String]) async {
    let runner = englishCommandRunner(client: MockIDOSClient(rejectsSuggestions: true), aliasFile: temporaryAliasFile())
    guard case .failure(let output) = await runner.run(command + filters) else {
        Issue.record("Expected a place type filter conflict")
        return
    }
    #expect(output.contains("Conflicting options: --place-type only and --place-type exclude."))
}

@Test func placeTypeFilterRejectsAnUnknownType() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["suggest", "Praha", "--place-type", "only:planet"])
    #expect(output.contains("Invalid --place-type: only:planet."))
    #expect(output.contains("only:station"))
    #expect(output.contains("exclude:borough"))
}

@Test func otherDataSourcesDoNotOfferTheIDOSPlaceTypeFilter() async {
    let runner = CommandRunner(dataSourceRegistry: .builtIn)
    let arguments = ["--source", "mock", "suggest", "--language", "en"]
    let help = await runner.output(for: arguments + ["--help"])
    let output = await runner.output(for: arguments + ["Mock", "--place-type", "only:station"])

    #expect(!help.contains("--place-type <only|exclude>:<type>"))
    #expect(output.contains("does not support --place-type."))
}

@Test func connectionCommandSetsMinimumTransferTime() async {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedMinimumTransferTime: 10)).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--min-transfer-time", "10", "--limit", "1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
    #expect(output.contains("R9"))
}

@Test func connectionCommandRejectsNegativeMaximumTransfers() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--max-transfers", "-1"]
    )

    #expect(output.contains("❌ Error: Invalid --max-transfers: -1. Use a non-negative integer."))
}

@Test func connectionCommandRejectsNegativeShortMaximumTransfers() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "-f", "Praha", "-t", "Brno", "-T", "vlaky", "-X", "-1"]
    )

    #expect(output.contains("❌ Error: Invalid -X: -1. Use a non-negative integer."))
}

@Test func connectionCommandAcceptsStandardMinimumTransferTime() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedMinimumTransferTime: -1)
    ).output(
        for: ["connections", "--from", "Praha", "--to", "Brno", "--timetable", "vlaky", "--min-transfer-time", "-1"]
    )

    #expect(output.contains("🧭 Connections Praha → Brno (Trains)"))
}

@Test func connectionCommandRejectsMinimumTransferTimeBelowStandard() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha", "Brno", "--timetable", "vlaky", "--min-transfer-time", "-2"]
    )

    #expect(output.contains("❌ Error: Invalid --min-transfer-time: -2. Use an integer of at least -1."))
}

@Test func connectionCommandRejectsInvalidBooleanJourneyOption() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha", "Brno", "--prefer-busy-routes", "yes"]
    )

    #expect(output == "❌ Error: Invalid --prefer-busy-routes: yes. Use one of: true, false.")
}

@Test func connectionCommandRejectsInvalidTransportModeFilter() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha", "Brno", "--transport-mode", "prefer:train"]
    )

    #expect(output.contains("❌ Error: Invalid --transport-mode: prefer:train."))
    #expect(output.contains("only:highest-quality-train"))
    #expect(output.contains("exclude:city-trolleybus"))
}

@Test func connectionCommandRejectsInvalidBedOrCouchettePreference() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["connections", "Praha", "Brno", "--bed-or-couchette-preference", "sometimes"]
    )

    #expect(
        output
            == "❌ Error: Invalid --bed-or-couchette-preference: sometimes. Use one of: no-limitation, use, do-not-use."
    )
}

@Test func connectionCommandRejectsBedOrCouchetteForIncompatibleTimetable() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedConnectionTimetable: "autobusy")
    ).output(
        for: [
            "connections", "Praha", "Brno", "--timetable", "autobusy",
            "--bed-or-couchette-preference", "use",
        ]
    )

    #expect(
        output
            == "❌ Error: Option --bed-or-couchette-preference is not supported for timetable Buses (autobusy)."
    )
}

@Test(arguments: [false, true])
func connectionsAndDeparturesSeparateNumberedResults(verbose: Bool) async {
    let client = MockIDOSClient(
        connectionResults: [
            connectionResult(id: "1", duration: "3 h", legNames: ["R 1"]),
            connectionResult(id: "2", duration: "4 h", legNames: ["R 2"]),
        ],
        departureResults: ["first", "second"].map {
            TransitDeparture(id: $0, time: "16:00", lineName: "S1", transportMode: .train, destination: "Ostrava")
        }
    )
    let runner = englishCommandRunner(client: client)
    let options = verbose ? ["--verbose"] : []
    let requests = [
        ["connections", "Praha", "Brno", "-T", "vlaky"],
        ["departures", "Ostrava,Hrabůvka,Benzina", "-T", "odis"],
    ]

    for arguments in requests {
        let output = await runner.output(for: arguments + options)
        #expect(output.contains("):\n\n1. "))
        #expect(output.contains("\n\n2. "))
        #expect(!output.hasSuffix("\n"))
    }
}

@Test func departuresCommandPrintsDepartures() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["departures", "--station", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis", "--time", "16:00", "--limit", "1"]
    )

    #expect(output.contains("🚏 Departures Ostrava,Hrabůvka,Benzina (ODIS)"))
    #expect(output.contains("\u{001B}[1m16:03\u{001B}[0m"))
    #expect(output.contains("🚌"))
    #expect(output.contains("Bus 980"))
    #expect(output.contains("Rožnov p.Radh.,,aut.st."))
    #expect(output.contains("via Frýdek-Místek,Místek,Anenská"))
    #expect(!output.contains("ID: odis:1-4286-18.06.2026 16:03:00"))
    #expect(!output.contains("tariff zone 70"))
    #expect(!output.contains("platform 1"))
    #expect(!output.contains("Currently no delay"))
}

@Test(arguments: ["en", "cs"])
func departuresCommandPrintsVerboseDepartures(language: String) async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "departures", "--station", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis",
            "--time", "16:00", "--limit", "1", "--verbose", "--language", language,
        ]
    )
    let tariffZone = language == "cs" ? "tarifní zóna 70" : "tariff zone 70"
    let platform = language == "cs" ? "nástupiště 1" : "platform 1"
    let delay = language == "cs" ? "Aktuálně bez zpoždění" : "Currently no delay"

    #expect(output.contains("Rožnov p.Radh.,,aut.st.\n   🗺️ \(tariffZone)\n   \(platform)\n"))
    #expect(!output.contains("odis:1-4286-18.06.2026 16:03:00"))
    #expect(output.contains("Transdev Slezsko a.s."))
    #expect(output.contains(delay))
}

@Test(arguments: ["departures", "arrivals"], ["text", "markdown", "html", "json"])
func boardDetailLinksAreIndependentOfVerbosity(command: String, format: String) async throws {
    let serviceID = "odis:1-4286-18.06.2026 16:03:00"
    let reference = "odis:1-4286-18.06.2026@16:03:00"
    let args = [command, "odis", "Ostrava,Hrabůvka,Benzina", "-o", format]
    for flags in [[], ["--verbose"], ["--detail"], ["--verbose", "--detail"]] {
        let runner = englishCommandRunner(client: MockIDOSClient(
            expectedDepartureIsArrival: command == "arrivals",
            loadServiceDetail: { id, timetable, language in
                #expect(flags.contains("--verbose") && format != "json")
                #expect(id == serviceID)
                #expect(timetable.slug == "odis")
                #expect(language == .english)
                return TransitServiceDetail(
                    id: id, timetable: timetable, name: "Bus 980 (863980 57)", stops: [],
                    shareURL: "https://idos.cz/en/odis/spojeni/prehled/?p=abc.123"
                )
            }
        ))
        let output = await runner.output(for: args + flags)
        let linked = flags.contains("--detail")
        #expect(output.contains("Bus 980"))
        #expect(!output.contains("abc.123"))
        if format == "json" {
            let rows = try #require(try jsonDictionary(output)["departures"] as? [[String: Any]])
            #expect(rows.first?["id"] as? String == serviceID)
            #expect(rows.first?["lineName"] as? String == "Bus 980")
            #expect(rows.first?["detailReference"] as? String == (linked ? reference : nil))
        } else {
            #expect(!output.contains(serviceID))
            #expect(!output.contains("https://idos.cz"))
            #expect(output.contains("863980") == flags.contains("--verbose"))
            #expect(!output.contains("🔗"))
            #expect(output.contains("kastan detail \(reference)") == linked)
            #expect(output.contains(reference) == linked)
            switch format {
            case "text": #expect(output.contains("\u{001B}[36mkastan detail \(reference)\u{001B}[0m") == linked)
            case "markdown": #expect(output.contains("style=\"color: #007c91\"") == linked)
            default: #expect(output.contains("class=\"detail-reference\"") == linked)
            }
        }
    }
}

@Test func verboseBoardSharesBusNumberLookupAcrossVisibleRowsWithDetailLinks() async {
    let serviceID = "odis:1-4286-18.06.2026 16:00:00"
    let rows = [serviceID, serviceID, "odis:1-4287-18.06.2026 16:05:00"].map {
        TransitDeparture(id: $0, time: "16:00", lineName: "Bus 980", transportMode: .bus, destination: "Ostrava")
    }
    await confirmation("Fetch the shared service once") { fetched in
        let runner = englishCommandRunner(client: MockIDOSClient(departureResults: rows, loadServiceDetail: { id, timetable, _ in
            #expect(id == serviceID)
            fetched()
            return TransitServiceDetail(id: id, timetable: timetable, name: "Bus 980 (863980 57)", stops: [])
        }))
        let result = await runner.output(for: ["departures", "odis", "Ostrava,Hrabůvka,Benzina", "-l", "2", "-v", "--detail"])
        #expect(result.components(separatedBy: "odis:1-4286-18.06.2026@16:00:00").count == 3)
        #expect(!result.contains("odis:1-4287"))
        #expect(result.components(separatedBy: "863980").count == 3)
    }
}

@Test func boardDetailKeepsRowsWithoutValidDatedServiceIDs() async throws {
    let rows = ["", "not-an-id", "odis:1-4287", "odis:1-4286-18.06.2026 16:00:00"].map {
        TransitDeparture(id: $0, time: "16:00", lineName: "S1", transportMode: .train, destination: "Ostrava")
    }
    let runner = englishCommandRunner(client: MockIDOSClient(departureResults: rows, loadServiceDetail: { _, _, _ in
        Issue.record("Station-board detail references must not fetch service details")
        throw IDOSError.invalidResponse
    }))
    let result = await runner.output(for: ["departures", "odis", "Ostrava,Hrabůvka,Benzina", "--detail", "-o", "json"])
    let output = try #require(try jsonDictionary(result)["departures"] as? [[String: Any]])
    #expect(output.compactMap { $0["id"] as? String } == rows.map(\.id))
    #expect(output.compactMap { $0["detailReference"] as? String } == ["odis:1-4286-18.06.2026@16:00:00"])
}

@Test(arguments: ["departures", "arrivals"])
func boardReferenceOpensTheExactRunWithoutAnItinerary(command: String) async throws {
    let serviceID = "frydekmistek:0-1066-17.12.2026 11:07:00"
    let station = "Frýdek,Na Veselé"
    let board = englishCommandRunner(client: MockIDOSClient(
        expectedDepartureTimetable: "frydekmistek", expectedStation: station,
        expectedDepartureIsArrival: command == "arrivals",
        departureResults: [
            TransitDeparture(id: serviceID, time: "11:07", lineName: "Bus 314", transportMode: .bus, destination: "Frýdek,žel.st.")
        ],
        loadServiceDetail: { _, _, _ in
            Issue.record("Printing a board reference should not need a service request")
            throw IDOSError.invalidResponse
        }
    ))
    let output = await board.output(for: [command, "fm", station, "--detail", "--plain", "--language", "cs"])
    let reference = try #require(output.split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("frydekmistek:") })
    #expect(reference == "frydekmistek:0-1066-17.12.2026@11:07:00")
    #expect(output.contains("kastan detail \(reference) --plain"))
    let reader = englishCommandRunner(client: MockIDOSClient(
        loadConnectionDetail: { _, _, _ in
            Issue.record("A board reference must not open the IDOS journey search")
            throw IDOSError.invalidResponse
        },
        loadServiceDetail: { id, timetable, language in
            #expect(id == serviceID)
            #expect(timetable.slug == "frydekmistek")
            #expect(language == .czech)
            return TransitServiceDetail(
                id: id, timetable: timetable, name: "Bus 314", transportMode: .bus, stops: [
                    .init(name: "Janovice,,škola", departureTime: "10:40"),
                    .init(name: station, departureTime: "11:07"),
                    .init(name: "Frýdek,žel.st.", arrivalTime: "11:09"),
                ], shareURL: "https://idos.cz/frydekmistek/spojeni/prehled/?p=unusable"
            )
        }
    ))
    let args = [String(reference), "--language", "cs", "--plain"]
    let detail = await reader.output(for: ["detail"] + args)
    let shorthand = await reader.output(for: args)
    #expect(detail == shorthand)
    #expect(!detail.contains(reference))
    let linked = await reader.output(for: args + ["--detail"])
    #expect(linked.contains("kastan detail \(reference) --plain"))
    #expect(detail.contains("314"))
    #expect(detail.contains("Janovice,,škola"))
    #expect(detail.contains(station))
    #expect(detail.contains("11:07"))
    #expect(detail.contains("Frýdek,žel.st."))
    #expect(detail.contains("11:09"))
    #expect(!detail.contains(serviceID))
    let json = await reader.output(for: ["detail", "-o", "json"] + args)
    let object = try jsonDictionary(json)
    #expect((object["service"] as? [String: Any])?["id"] as? String == serviceID)
    #expect(object["detailReference"] as? String == String(reference))
}

@Test func unavailableLegacyBoardLinkExplainsHowToGetANewReference() async {
    let reader = englishCommandRunner(client: MockIDOSClient(
        loadConnectionDetail: { _, _, _ in throw IDOSError.invalidResponse }
    ))
    let result = await reader.output(for: [
        "detail", "frydekmistek:rq.ogI.XKfFNcgpfb684lO5qsVNu98BiRM4MtvpDH.45TTFjYfvYrQ--", "--language", "cs",
    ])
    #expect(result.contains("staršího výpisu"))
    #expect(result.contains("--detail"))
}

@Test func datedBoardReferencesDoNotChangeIDOSPermalinkParsing() throws {
    let baseURL = try #require(URL(string: "https://idos.cz/"))
    let token = "0-1066-17.12.2026@11:07:00"
    let link = try #require(IDOSConnectionReference(argument: "fm:" + token, baseURL: baseURL) {
        $0 == "fm" ? "frydekmistek" : $0
    })
    #expect(link.serviceID == "frydekmistek:0-1066-17.12.2026 11:07:00")
    #expect(link.permalink(baseURL: baseURL) == nil)
    for argument in ["fm:unrelated@11:07:00", "fm:" + token + "-extra", "fm:0-1066-17.12.2026@25:00:00"] {
        let invalid = try IDOSConnectionReference(argument: argument, baseURL: baseURL)
        #expect(invalid == nil)
    }
    #expect(IDOSConnectionReference(permalink: "/fm/spojeni/prehled/?p=" + token, baseURL: baseURL) == nil)
}

@Test func datedBoardReferenceRejectsAnExtraTimetableAndExplainsDelayHistory() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let reference = "fm:0-1066-17.12.2026@11:07:00"
    let conflict = await runner.output(for: ["detail", reference, "-T", "odis"])
    #expect(conflict.contains("The link already specifies the timetable"))
    let history = await runner.output(for: ["delay-history", reference])
    #expect(history.contains("kastan connections --detail"))
    #expect(!history.contains("departures"))
}

@Test func detailReadsAnUnprefixedServiceIDWithATimetable() async {
    let serviceID = "0-1066-17.12.2026 11:07:00"
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        #expect(id == serviceID)
        #expect(timetable.slug == "frydekmistek")
        return TransitServiceDetail(id: id, timetable: timetable, name: "Bus 314", stops: [])
    }))
    let detail = await runner.output(for: ["detail", serviceID, "-T", "fm"])
    #expect(detail.contains("Bus 314"))
}

@Test func datedBoardReferenceExportsTheCompleteService() async throws {
    let serviceID = "vlaky:0-74552-18.06.2026 12:04:00"
    let reference = "vlaky:0-74552-18.06.2026@12:04:00"
    let calendar = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nEND:VCALENDAR\r\n"
    let runner = englishCommandRunner(
        client: MockIDOSClient(
            loadServiceDetail: { id, timetable, _ in
                #expect(id == serviceID)
                #expect(timetable.slug == "vlaky")
                return mockServiceDetail(id: id)
            },
            loadServiceCalendar: { service, language in
                #expect(service.id == serviceID)
                #expect(!service.stops.isEmpty)
                #expect(language == .english)
                return calendar
            }
        ),
        calendarImporter: MockCalendarImporter(path: "/tmp/kastan-test.ics", expectedCalendar: calendar)
    )
    let exported = await runner.output(for: ["detail", reference, "-o", "ics"])
    #expect(exported == calendar)
    let imported = await runner.output(for: [reference, "-c", "-o", "json"])
    let json = try jsonDictionary(imported)
    #expect(json["reference"] as? String == reference)
    #expect(json["path"] as? String == "/tmp/kastan-test.ics")
}

@Test func stationTimetablesCommandPrintsCompleteMHDStationTimetable() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "station-timetables", "--line", "Bus 154", "--from", "Strašnická",
            "--to", "Sídliště Libuš", "--timetable", "pid", "--date", "17.7.2026", "--whole-week",
        ]
    )

    #expect(output.contains("🗓️ Station Timetable 🚌 Bus 154 · Strašnická → Sídliště Libuš (Prague + PID)"))
    #expect(output.contains("🚧 Lockout timetable"))
    #expect(output.contains("🛤️ Route:\n\n1. 📍 Strašnická · +0 min · 🗺️ tariff zone 0 · platform 1 · Selected · request stop"))
    #expect(output.contains("\n\n2. 🚏 Na Hroudě · +1 min · 🗺️ tariff zone B · platform 2 · wheelchair accessible stop"))
    #expect(output.contains("🕒 Friday, July 17, 2026:"))
    #expect(output.contains("\u{001B}[1m5\u{001B}[0m: 13 35A 55"))
    #expect(output.contains("❓ Explanations:"))
    #expect(output.contains("A: runs only to stop Háje"))
    #expect(output.contains("ℹ️ Notes:"))
    #expect(output.contains("valid from July 1, 2026 (Wednesday)"))
    let explanations = try #require(output.range(of: "❓ Explanations:"))
    let notes = try #require(output.range(of: "ℹ️ Notes:"))
    #expect(explanations.lowerBound < notes.lowerBound)
}

@Test func stationTimetablesCommandSelectsODISMunicipality() async throws {
    let odis = try IDOSTimetable.resolve("odis")
    let municipality = try #require(
        try IDOSStationTimetableMunicipality.resolve("frydek-mistek", timetable: odis)
    )
    let output = await englishCommandRunner(client: MockIDOSClient(
        expectedStationTimetable: "odis",
        expectedStationTimetableMunicipality: municipality
    )).output(
        for: [
            "station-timetables", "-L", "Bus 154", "-f", "Strašnická",
            "-t", "Sídliště Libuš", "-T", "odis", "-wu", "Frýdek-Místek",
            "-d", "17.7.2026",
        ]
    )

    #expect(output.contains("(ODIS · Frýdek-Místek)"))
}

@Test func stationTimetablesCommandSelectsIREDOMunicipality() async throws {
    let iredo = try IDOSTimetable.resolve("iredo")
    let municipality = try #require(
        try IDOSStationTimetableMunicipality.resolve("Chrudim", timetable: iredo)
    )
    let output = await englishCommandRunner(client: MockIDOSClient(
        expectedStationTimetable: "iredo",
        expectedStationTimetableMunicipality: municipality,
        expectedStationTimetableLine: "Bus 1",
        expectedStationTimetableFrom: "Dopravní terminál",
        expectedStationTimetableTo: "Na Větrníku"
    )).output(
        for: [
            "station-timetables", "-L", "Bus 1", "-f", "Dopravní terminál",
            "-t", "Na Větrníku", "-T", "iredo", "-u", "Chrudim",
            "-d", "17.7.2026", "-w",
        ]
    )

    #expect(output.contains("(IREDO · Chrudim)"))
}

@Test(arguments: [" (zastávka)", " (stanice)", " s", ""])
func stationTimetablesCommandResolvesQualifiedStopsWithinTheLine(suffix: String) async throws {
    let timetable = try IDOSTimetable.resolve("odis")
    let municipality = try #require(try IDOSStationTimetableMunicipality.resolve("Frýdek-Místek", timetable: timetable))
    let from = "Řepiště,,U kříže"
    let to = "Místek,Riviéra"
    let line = "Bus 301"
    let client = MockIDOSClient(
        expectedStationTimetable: timetable.identifier, expectedStationTimetableMunicipality: municipality,
        expectedStationTimetableLine: line, expectedStationTimetableFrom: from, expectedStationTimetableTo: to,
        loadStationTimetableStops: { prefix, requestedLine, requestedTimetable, requestedMunicipality in
            #expect(requestedLine == line)
            #expect(requestedTimetable == timetable)
            #expect(requestedMunicipality == municipality)
            guard [from, to].contains(prefix) else { return [] }
            return [TransitSuggestion(timetableIdentifier: timetable.identifier, selectedText: prefix,
                                      text: "\(prefix) (ODIS)", description: "Station")]
        }
    )
    let filter = suffix.isEmpty ? ["--place-type", "only:stop"] : []
    let output = await englishCommandRunner(client: client).output(for: [
        "station-timetables", "-T", "odis", "-u", "Frýdek-Místek", "-L", line,
        "--from", from + suffix, "--to", to + suffix, "-d", "17.7.2026", "-w", "-o", "json",
    ] + filter)
    let request = try #require(jsonDictionary(output)["request"] as? [String: Any])
    #expect(request["from"] as? String == from)
    #expect(request["to"] as? String == to)
}

@Test func stationTimetablesCommandRejectsAQualifiedStopOutsideTheLine() async {
    let client = MockIDOSClient(loadStationTimetableStops: { _, _, _, _ in [] })
    let output = await englishCommandRunner(client: client).output(for: [
        "station-timetables", "-T", "pid", "-L", "154", "--from", "Karlovo náměstí (zastávka)", "--to", "Sídliště Libuš",
    ])
    #expect(output.contains("No place of type “stop” was found for “Karlovo náměstí”."))
}

@Test func stationTimetablesCommandSelectsIDOLMunicipality() async throws {
    let idol = try IDOSTimetable.resolve("idol")
    let municipality = try #require(
        try IDOSStationTimetableMunicipality.resolve("Liberec", timetable: idol)
    )
    let output = await englishCommandRunner(client: MockIDOSClient(
        expectedStationTimetable: "idol",
        expectedStationTimetableMunicipality: municipality,
        expectedStationTimetableLine: "Tram 2",
        expectedStationTimetableFrom: "Fügnerova",
        expectedStationTimetableTo: "Dolní Hanychov"
    )).output(
        for: [
            "station-timetables", "-L", "Tram 2", "-f", "Fügnerova",
            "-t", "Dolní Hanychov", "-T", "idol", "-u", "Liberec",
            "-d", "17.7.2026", "-w",
        ]
    )

    #expect(output.contains("(IDOL · Liberec)"))
}

@Test func stationTimetablesCommandRejectsMunicipalityOutsideSelectedTimetable() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "station-timetables", "-L", "Bus 154", "-f", "Strašnická",
            "-t", "Sídliště Libuš", "-T", "pid", "-u", "Ostrava",
        ]
    )

    #expect(output.contains("Timetable Prague + PID does not offer a municipality choice."))
}

@Test func stationTimetablesCommandAcceptsShortOptionsAndPrintsMarkdown() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "station-timetables", "-wL", "Bus 154", "-f", "Strašnická", "-t", "Sídliště Libuš",
            "-T", "pid", "-d", "17.7.2026", "-o", "markdown",
        ]
    )

    #expect(output.contains("## 🗓️ Station Timetable"))
    #expect(output.contains("**Line:** 🚌 Bus 154"))
    #expect(output.contains("| # | Station | Minutes | 🗺️ Tariff Zone | Platform | Selected | Notes |"))
    #expect(output.contains("| 1 | Strašnická | 0 | 0 | 1 | Yes | request stop |"))
    #expect(output.contains("### 🕒 Friday, July 17, 2026"))
    #expect(output.contains("| **5** | 13 35A 55 |"))
    #expect(output.contains("### ❓ Explanations"))
    #expect(output.contains("### ℹ️ Notes"))
}

@Test func stationTimetablesCommandPrintsStableJSON() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "station-timetable", "-L", "Bus 154", "-f", "Strašnická", "-t", "Sídliště Libuš",
            "-T", "pid", "-d", "17.7.2026", "-w", "-o", "json",
        ]
    )
    let json = try jsonDictionary(output)
    let request = try #require(json["request"] as? [String: Any])
    let result = try #require(json["stationTimetable"] as? [String: Any])
    let stops = try #require(result["stops"] as? [[String: Any]])

    #expect(request["line"] as? String == "Bus 154")
    #expect(request["wholeWeek"] as? Bool == true)
    #expect(result["lineName"] as? String == "Bus 154")
    #expect(stops.first?["isSelected"] as? Bool == true)
    #expect(stops.first?["platform"] as? String == "1")
    #expect((result["schedules"] as? [[String: Any]])?.count == 1)
    #expect(result["explanations"] as? [String] == ["A: runs only to stop Háje"])
    #expect(result["notes"] as? [String] == ["valid from 1.7.2026"])
}

@Test func stationTimetablesCommandLocalizesCzechOutputAndIDOSRequest() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedStationTimetableLanguage: .czech)
    ).output(
        for: [
            "station-timetables", "-L", "Bus 154", "-f", "Strašnická", "-t", "Sídliště Libuš",
            "-T", "pid", "-d", "17.7.2026", "-w", "--language", "cs",
        ]
    )

    #expect(output.contains("🗓️ Zastávkový jízdní řád"))
    #expect(output.contains("🚧 Výlukový jízdní řád"))
    #expect(output.contains("🛤️ Trasa:"))
    #expect(output.contains("tarifní zóna 0 · stanoviště 1 · Vybraná"))
    #expect(output.contains("❓ Vysvětlivky:"))
    #expect(output.contains("ℹ️ Poznámky:"))
}

@Test func stationTimetablesCommandRequiresLineAndDirectionAndRejectsUnknownOptions() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let missing = await runner.output(for: ["station-timetables", "--line", "Bus 154"])
    let unknown = await runner.output(
        for: [
            "station-timetables", "-L", "Bus 154", "-f", "Strašnická", "-t", "Sídliště Libuš",
            "--unknown",
        ]
    )

    #expect(missing.contains("Usage: kastan station-timetables"))
    #expect(unknown.contains("❌ Error: Unknown option: --unknown."))
}

@Test func detailWithServiceIDPrintsCompleteRoute() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let args = ["detail", "vlaky:0-74552-18.06.2026 12:04:00"]
    let compact = await runner.output(for: args)
    let output = await runner.output(for: args + ["--verbose"])
    #expect(compact.contains("""
    🛤️ Route:

    1. 📍  \u{001B}[1m11:45\u{001B}[0m Praha-Zahradní Město 🚧
    0 km   track 3

    2. 📍  \u{001B}[1m11:53\u{001B}[0m → \u{001B}[1m12:04\u{001B}[0m Praha hl.n. P 🚇
    7 km

    3. 📍  \u{001B}[1m15:44\u{001B}[0m Brno hl.n. ♿ 🚉
    262 km platform 3 track 1
    """))

    #expect(output.contains("🚆 \u{001B}[38;2;0;128;0mRJ 1051 RegioJet\u{001B}[0m · Service (Trains)"))
    #expect(output.contains("   🆔 Service ID: vlaky:0-74552-18.06.2026 12:04:00"))
    #expect(output.contains("   📅 Date: Thursday, June 18, 2026"))
    #expect(output.contains("""
    🛤️ Route:

    1. 📍  \u{001B}[1m11:45\u{001B}[0m Praha-Zahradní Město
    0 km   track 3
           🚧 Traffic restrictions

    2. 📍  \u{001B}[1m11:53\u{001B}[0m → \u{001B}[1m12:04\u{001B}[0m Praha hl.n.
    7 km   🗺️ tariff zone P
           🚇 transfer to the undeground

    3. 📍  \u{001B}[1m15:44\u{001B}[0m Brno hl.n.
    262 km platform 3 track 1
           ♿ wheelchair accessible station
           🚉 rail station
    """))
    #expect(!output.contains("platform/track 3/1"))
    #expect(output.contains("ℹ️ Information:"))
    #expect(output.contains("   🚧 Planned traffic restriction"))
    #expect(output.contains("   🏢 České dráhy, a.s."))
    #expect(!output.contains("   • "))
}

@Test func serviceStopHeadingsShowSharedOrMissingTimes() async {
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        TransitServiceDetail(id: id, timetable: timetable, name: "Bus 303", stops: [
            .init(name: "Frýdek,žel.st.", arrivalTime: "12:04", departureTime: "12:04"),
            .init(name: "Místek,poliklinika"),
            .init(name: "Baška,Hodoňovice,Kamenec", arrivalTime: "12:51", tariffZone: "49,511",
                  platform: "2", distance: "22 km"),
        ])
    }))
    let output = await runner.output(for: ["detail", "frydekmistek:0-410-17.12.2026@12:51:00", "--language", "cs"])
    #expect(output.contains("""
    1. 📍 \u{001B}[1m12:04\u{001B}[0m Frýdek,žel.st.

    2. 📍 Místek,poliklinika

    3. 📍 \u{001B}[1m12:51\u{001B}[0m Baška,Hodoňovice,Kamenec 49,511
    22 km nástupiště 2
    """))
}

@Test(arguments: ["text", "markdown", "html", "json"])
func serviceDistancesRespectOutputFormatAndVerbosity(format: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        TransitServiceDetail(id: id, timetable: timetable, name: "Tram 10", stops: [
            .init(name: "Anděl", tariffZone: "P", distance: "6.019 km"),
            .init(name: "Zborovská", distance: "6,500 km"),
        ])
    }))
    let args = ["detail", "pid:0-12391-17.12.2026@12:00:00", "-o", format]
    let czech = args + ["--language", "cs"]
    let rounded = await runner.output(for: czech)
    let verbose = await runner.output(for: czech + ["--verbose"])
    if format == "json" {
        #expect(rounded.contains("6.019 km"))
        #expect(rounded.contains("6,500 km"))
        #expect(verbose == rounded)
        return
    }
    let english = await runner.output(for: args + ["-v"])
    #expect(rounded.contains("6 km"))
    #expect(rounded.contains("7 km"))
    #expect(verbose.contains("6,019 km"))
    #expect(verbose.contains("6,500 km"))
    #expect(english.contains("6.019 km"))
    #expect(english.contains("6.500 km"))
    if format == "text" {
        #expect(rounded.contains("1. 📍 Anděl P\n6 km\n\n2. 📍 Zborovská\n7 km"))
        #expect(verbose.contains("1. 📍    Anděl\n6,019 km 🗺️ tarifní zóna P"))
    }
}

@Test func serviceDistancesAlignWithDoubleDigitStopNumbers() async {
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        var stops = Array(repeating: TransitServiceStop(name: "Stop"), count: 8)
        stops.append(.init(name: "Ninth", distance: "9 km"))
        stops.append(.init(name: "Tenth", tariffZone: "A", platform: "2", distance: "10 km"))
        stops.append(.init(name: "Last", platform: "3"))
        return TransitServiceDetail(id: id, timetable: timetable, name: "Bus", stops: stops)
    }))
    let args = ["detail", "frydekmistek:0-410-17.12.2026@12:51:00"]
    let compact = await runner.output(for: args)
    let output = await runner.output(for: args + ["-v"])
    let plain = await runner.output(for: args + ["-v", "--plain"])
    #expect(compact.contains("""
    9. 📍  Ninth
    9 km

    10. 📍 Tenth A
    10 km  platform 2

    11. 📍 Last
           platform 3
    """))
    #expect(output.contains("""
    9. 📍  Ninth
    9 km

    10. 📍 Tenth
    10 km  🗺️ tariff zone A
           platform 2

    11. 📍 Last
           platform 3
    """))
    #expect(plain.contains("""
    10.   Tenth
    10 km tariff zone A
          platform 2
    """))
}

@Test func serviceStopShowsODISZoneAndRailTransfer() async throws {
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        TransitServiceDetail(id: id, timetable: timetable, name: "Bus", stops: [
            .init(name: "Náměstí Republiky", arrivalTime: "14:57", tariffZone: "1-2", platform: "D",
                  distance: "14.000 km", notes: ["přestup na vlak"]),
            .init(name: "Další", platform: "1", notes: ["zastávka na znamení", "Dočasně přemístěna"]),
        ])
    }))
    let args = ["detail", "odis:2-6919-17.12.2026@14:53:00", "--language", "cs"]
    let text = await runner.output(for: args)
    let verbose = await runner.output(for: args + ["--verbose"])
    let plain = await runner.output(for: args + ["--plain"])
    let markdown = await runner.output(for: args + ["-o", "markdown"])
    let html = await runner.output(for: args + ["-o", "html"])
    let json = await runner.output(for: args + ["-o", "json"])

    #expect(text.contains("""
    🛤️ Trasa:

    1. 📍 \u{001B}[1m14:57\u{001B}[0m Náměstí Republiky 1-2 🚉
    14 km nástupiště D

    2. 📍 Další 🔔
          nástupiště 1
          Dočasně přemístěna
    """))
    #expect(verbose.contains("14,000 km 🗺️ tarifní zóna 1-2"))
    #expect(verbose.contains("nástupiště D"))
    #expect(verbose.contains("🚉 přestup na vlak"))
    #expect(!verbose.contains("kastan calendar"))
    #expect(plain.contains("1.    14:57 Náměstí Republiky 1-2\n14 km nástupiště D\n      přestup na vlak"))
    #expect(!plain.contains("🗺️") && !plain.contains("🚉"))
    #expect(markdown.contains("| 🗺️ Tarifní zóna |"))
    #expect(markdown.contains("| 1-2 | D |"))
    #expect(markdown.contains("| 🚉 přestup na vlak |"))
    #expect(html.contains("<th scope=\"col\">🗺️ Tarifní zóna</th>"))
    #expect(html.contains("<td>1-2</td><td>D</td>"))
    #expect(html.contains("<td>🚉 přestup na vlak</td>"))
    let service = try #require(try jsonDictionary(json)["service"] as? [String: Any])
    let stop = try #require((service["stops"] as? [[String: Any]])?.first)
    #expect(stop["tariffZone"] as? String == "1-2")
    #expect(stop["notes"] as? [String] == ["přestup na vlak"])
}

@Test func detailWithServiceIDNestsOnlyTariffZoneDescriptions() async throws {
    let heading = "TARIFNÍ OPATŘENÍ:"
    let zones = "Mezi zastávkami Ostrava,Hrabůvka,Benzina a Frýdek-Místek,Místek,Anenská se nacházejí tarifní zóny 1-2 (5 km), tarifní zóny 2-18-51 (2 km), tarifní zóna 51 (3 km), tarifní zóny 50-51 (2 km) a tarifní zóna 50 (1 km)."
    let next = "linka 985 [ODIS]"
    let notes = [heading, zones, next]
    let runner = englishCommandRunner(client: MockIDOSClient(loadServiceDetail: { id, timetable, _ in
        TransitServiceDetail(id: id, timetable: timetable, name: "Bus 985", stops: [], information: notes)
    }))
    let args = ["detail", "odis:15-1993-14.12.2026 12:29:00", "--language", "cs"]
    let text = await runner.output(for: args)
    let plain = await runner.output(for: args + ["--plain"])
    let markdown = await runner.output(for: args + ["-o", "markdown"])
    let html = await runner.output(for: args + ["-o", "html"])
    let json = await runner.output(for: args + ["-o", "json"])

    #expect(text.contains("   🎫 \(heading)\n      🗺️ \(zones)\n   🛤️ \(next)"))
    #expect(plain.contains("   \(heading)\n      \(zones)\n   \(next)"))
    #expect(markdown.contains("- 🎫 \(heading)\n  - 🗺️ \(zones)\n- 🛤️ \(next)"))
    #expect(html.contains("<li>🎫 \(heading)<ul><li>🗺️ \(zones)</li></ul></li>\n<li>🛤️ \(next)</li>"))
    let service = try #require(try jsonDictionary(json)["service"] as? [String: Any])
    #expect(service["information"] as? [String] == notes)
}

@Test func detailWithServiceIDPrintsMarkdown() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "detail", "vlaky:0-74552-18.06.2026 12:04:00", "--format", "markdown",
        ]
    )

    #expect(output.contains("## 🚆 <span style=\"color: #008000\">RJ 1051 RegioJet</span> · Service"))
    #expect(output.contains("🆔 **Service ID:** `vlaky:0-74552-18.06.2026 12:04:00`"))
    #expect(output.contains("📅 **Date:** Thursday, June 18, 2026"))
    #expect(output.contains("🗂️ **Timetable:** Trains"))
    #expect(output.contains("| # | Station | Arrival | Departure | 🗺️ Tariff Zone | Platform | Track | Platform/Track | Distance | Notes |"))
    #expect(output.contains("| 2 | Praha hl.n. | **11:53** | **12:04** | P |  |  |  | 7 km | 🚇 transfer to the undeground |"))
    #expect(output.contains("| 3 | Brno hl.n. | **15:44** |  |  |  |  | 3/1 | 262 km | ♿ wheelchair accessible station<br>🚉 rail station |"))
    #expect(output.contains("- 🚧 Planned traffic restriction"))
    #expect(!output.contains("České dráhy, a.s."))
}

@Test func detailWithServiceIDPrintsJSON() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["detail", "vlaky:0-74552-18.06.2026 12:04:00", "-o", "json"]
    )
    let json = try jsonDictionary(output)
    let service = json["service"] as? [String: Any]
    let stops = service?["stops"] as? [[String: Any]]

    #expect((service?["timetable"] as? [String: Any])?["slug"] as? String == "vlaky")
    #expect(service?["id"] as? String == "vlaky:0-74552-18.06.2026 12:04:00")
    #expect(stops?.count == 3)
    #expect(stops?[2]["notes"] as? [String] == ["wheelchair accessible station", "rail station"])
}

@Test func detailWithServiceIDLocalizesCzechOutput() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedServiceLanguage: .czech)
    ).output(
        for: ["detail", "vlaky:0-74552-18.06.2026 12:04:00", "--language", "cs", "-v"]
    )

    #expect(output.contains("· Spoj (Vlaky)"))
    #expect(output.contains("🆔 ID spoje: vlaky:0-74552-18.06.2026 12:04:00"))
    #expect(output.contains("📅 Datum: čtvrtek 18. června 2026"))
    #expect(output.contains("🛤️ Trasa:"))
    #expect(output.contains("2. 📍  \u{001B}[1m11:53\u{001B}[0m → \u{001B}[1m12:04\u{001B}[0m Praha hl.n."))
    #expect(output.contains("🚧 Omezení provozu"))
    #expect(output.contains("🚇 přestup na Metro"))
    #expect(output.contains("♿ bezbariérově přístupná stanice"))
    #expect(output.contains("🚉 zastávka s možností přestupu na železniční dopravu"))
    #expect(output.contains("🚧 Plánované omezení provozu"))
    #expect(output.contains("🏢 České dráhy, a.s."))
}

@Test func detailWithServiceIDPassesAnExplicitTimetableContext() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(expectedServiceTimetable: "odis")
    ).output(
        for: [
            "detail", "vlaky:0-74552-18.06.2026 12:04:00", "--timetable", "odis",
        ]
    )

    #expect(output.contains("RJ 1051 RegioJet"))
}

@Test func detailWithOnlyATimetableStillRequiresInput() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["detail", "--timetable", "vlaky"])

    #expect(output.contains("Usage: kastan detail <reference>"))
}

@Test func detailRejectsInvalidServiceIDBeforeNetworkRequest() async {
    let client = IDOSClient(baseURL: URL(string: "http://127.0.0.1:9")!)
    let output = await englishCommandRunner(client: client).output(
        for: ["detail", "not-an-id", "--timetable", "vlaky"]
    )

    #expect(output.contains("Invalid service ID: not-an-id."))
    #expect(!output.contains("Network request failed"))
}

@Test func departuresCommandAcceptsShortOptions() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["departures", "-s", "Ostrava,Hrabůvka,Benzina", "-T", "odis", "-m", "16:00", "-v", "-l", "1"]
    )

    #expect(output.contains("🚏 Departures Ostrava,Hrabůvka,Benzina (ODIS)"))
    #expect(output.contains("\n   🗺️ tariff zone 70\n   platform 1"))
}

@Test func departuresCommandPrintsResolvedStationName() async {
    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedStation: "Frýdek,sportovní",
            resolvedStationName: "Frýdek,Sportovní hala Polárka"
        )
    ).output(
        for: ["departures", "--from", "Frýdek,sportovní", "--timetable", "odis", "--time", "16:00", "--limit", "1"]
    )

    #expect(output.contains("🚏 Departures Frýdek,Sportovní hala Polárka (ODIS)"))
    #expect(!output.contains("🚏 Departures Frýdek,sportovní (ODIS)"))
}

@Test func departuresCommandAcceptsFromOption() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["departures", "--from", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis", "--time", "16:00", "--limit", "1"]
    )

    #expect(output.contains("🚏 Departures Ostrava,Hrabůvka,Benzina (ODIS)"))
    #expect(output.contains("\u{001B}[1m16:03\u{001B}[0m"))
}

@Test func rootCommandWithOnePlacePrintsDepartures() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: ["Ostrava,Hrabůvka,Benzina", "--timetable", "odis", "--time", "16:00", "--limit", "1"]
    )

    #expect(output.contains("🚏 Departures Ostrava,Hrabůvka,Benzina (ODIS)"))
    #expect(output.contains("\u{001B}[1m16:03\u{001B}[0m"))
}

@Test(arguments: [
    ["departures", "--arrival"]: true,
    ["arrivals"]: true,
    ["arrivals", "--departure"]: false,
])
func boardJSONPreservesTheDeparturesArrayAndSelectedMode(arguments: [String], arrival: Bool) async throws {
    let output = await englishCommandRunner(client: MockIDOSClient(expectedDepartureIsArrival: arrival)).output(
        for: arguments + [
            "--station", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis",
            "--time", "16:00", "--format", "json", "--limit", "1",
        ]
    )
    let json = try jsonDictionary(output)
    let request = json["request"] as? [String: Any]

    #expect(request?["station"] as? String == "Ostrava,Hrabůvka,Benzina")
    #expect(request?["isArrival"] as? Bool == arrival)
    #expect((json["departures"] as? [[String: Any]])?.first?["lineName"] as? String == "Bus 980")
}

@Test func departuresCommandPrintsMarkdown() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "departures", "--station", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis",
            "--format", "markdown", "--limit", "1",
        ]
    )

    #expect(output.contains("## 🚏 Departures"))
    #expect(output.contains("| # | Time | Line | Destination | Via |"))
    #expect(output.contains("| 1 | **16:03** | 🚌 <span style=\"color: #0000FF\">Bus 980</span> | Rožnov p.Radh.,,aut.st. | Frýdek-Místek,Místek,Anenská |"))
    #expect(output.contains(#"🚌 <span style="color: #0000FF">Bus 980</span>"#))
    #expect(!output.contains("| ID |"))
    #expect(!output.contains("Tariff Zone"))
    #expect(!output.contains("Currently no delay"))
}

@Test func departuresCommandPrintsVerboseMarkdown() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(
        for: [
            "departures", "--station", "Ostrava,Hrabůvka,Benzina", "--timetable", "odis",
            "--format", "markdown", "--limit", "1", "--verbose",
        ]
    )

    #expect(output.contains("| # | Time | Line | Destination | 🗺️ Tariff Zone | Platform | Via | 🏢 Carrier | ⏱️ Delay |\n"))
    #expect(output.contains("| 1 | **16:03** | 🚌 <span style=\"color: #0000FF\">Bus 980</span> | Rožnov p.Radh.,,aut.st. | 70 | 1 | Frýdek-Místek,Místek,Anenská | Transdev Slezsko a.s. | Currently no delay |"))
    #expect(!output.contains("odis:1-4286-18.06.2026 16:03:00"))
}

@Test(arguments: ["departures", "arrivals"])
func boardCommandsReportErrorsForTheInvokedCommand(command: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(for: [command, "--station", "Ostrava,Hrabůvka,Benzina", "--unknown"])
    let missing = await runner.output(for: [command])
    let unsupported = await runner.output(for: [command, "Praha", "--format", "ics"])

    #expect(output.contains("❌ Error: Unknown option: --unknown."))
    #expect(missing.contains("Usage: kastan \(command) [id] station"))
    #expect(unsupported.contains("iCal output is not available for \(command)."))
}

@Test(arguments: [
    ["departures", "sí pe"],
    ["departures", "--station", "sí pe", "--arrival"],
    ["departures", "--from", "sí pe"],
    ["sí pe", "--arrival"],
])
func plainBoardNamesGoDirectlyToIDOS(arguments: [String]) async {
    let isArrival = arguments.contains("--arrival")
    let client = MockIDOSClient(
        expectedDepartureTimetable: "pid", expectedStation: "sí pe", expectedDepartureIsArrival: isArrival,
        rejectsSuggestions: true, stationResultsByPrefix: ["sí pe": ambiguousPIDStationSuggestions()]
    )
    let output = await englishCommandRunner(client: client).output(for: arguments + ["-T", "pid"])
    #expect(output.contains(isArrival ? "🚏 Arrivals sí pe" : "🚏 Departures sí pe"))
}

@Test func departuresCommandReportsAmbiguousFilteredStationNames() async throws {
    let suggestions = ambiguousPIDStationSuggestions()
    let output = await englishCommandRunner(
        client: MockIDOSClient(stationResultsByPrefix: ["sí pe": suggestions])
    ).output(
        for: ["departures", "sí pe", "--timetable", "pid", "--place-type", "only:stop"]
    )

    #expect(output.contains("❌ Error: Ambiguous station name: sí pe (Prague + PID)."))
    #expect(output.contains("1. Sídliště Petrovice - stop (Praha)"))
    #expect(output.contains("2. Sídliště Petřiny - stop (Praha)"))
    let value = "Sídliště Petrovice @place:idos/pid/301003%1F6362"
    #expect(output.contains("--station '\(value)'"))

    let suggestion = try #require(suggestions.first)
    let client = MockIDOSClient(
        expectedDepartureTimetable: "pid",
        expectedStation: "Sídliště Petrovice",
        expectedStationSelection: TransitPlaceSelection(suggestion: suggestion)
    )
    let selected = await englishCommandRunner(client: client).output(for: ["departures", "-T", "pid", "--station", value])
    #expect(selected.contains("🚏 Departures Sídliště Petrovice"))
}

@Test(arguments: ["text", "markdown", "html"])
func plainTimetablesOmitTheFolderIcon(format: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(for: ["timetables", "--plain", "-o", format])
    #expect(output.contains("Timetables"))
    #expect(!output.contains("🗂"))
}

@Test func timetablesCommandPrintsCommonAliases() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["timetables"])

    #expect(output.contains("🗂️ Timetables:\n\n  "))
    #expect(output.contains("vlakyautobusymhdvse, vše, all – All timetables"))
    #expect(output.contains("vlaky, v, t – Trains"))
    #expect(output.contains("autobusy, a, b – Buses"))
    #expect(output.contains("vlakyautobusy, va, av, tb, bt – Trains + Buses"))
    #expect(output.contains("pid, praha, pha – Prague + PID"))
    #expect(output.contains("\n  idsjmk, jmk, brno, bm – IDS JMK / Brno\n"))
    #expect(output.contains("frydekmistek, fm – Urban Public Transport Frýdek-Místek"))
    #expect(output.contains("ustinadlabem, únl, úl – Urban Public Transport Ústí nad Labem"))
    #expect(output.contains("zdarnadsazavou, žr, žns, žs – Urban Public Transport Žďár nad Sázavou"))
    #expect(output.contains("sumperk, šu – Urban Public Transport Šumperk"))
    #expect(output.contains("odis – ODIS"))
    #expect(output.contains("idsok"))
    #expect(output.contains("IDSOK"))
    #expect(output.contains("iredo"))
    #expect(output.contains("IREDO"))
    #expect(output.contains("duk"))
    #expect(output.contains("DÚK"))
    #expect(output.contains("idpk"))
    #expect(output.contains("idzk"))
    #expect(output.contains("ideska"))
    #expect(output.contains("karlovyvary"))
    #expect(output.contains("zlin"))
}

@Test func timetableTablesGroupShortcutsWithTheID() async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let markdown = await runner.output(for: ["timetables", "--format", "markdown", "--language", "cs"])
    let html = await runner.output(for: ["timetables", "--format", "html"])

    #expect(markdown.contains("| ID a zkratky | Název |"))
    #expect(markdown.contains("| idsjmk, jmk, brno, bm | IDS JMK / Brno |"))
    #expect(html.contains("<th scope=\"col\">ID and shortcuts</th>"))
    #expect(html.contains("<td><code>idsjmk, jmk, brno, bm</code></td><td>IDS JMK / Brno</td>"))
}

@Test func timetablesCommandPrintsJSON() async throws {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["timetables", "-o=json"])
    let json = try jsonDictionary(output)
    let timetables = json["timetables"] as? [[String: Any]]
    let cityTimetables = timetables?.filter {
        ($0["displayName"] as? String)?.hasPrefix("Urban Public Transport ") == true
    }
    let addedCityCatalogs = [
        "ceskykrumlov": "Český Krumlov",
        "milevsko": "Milevsko",
        "vimperk": "Vimperk",
        "novemestonamorave": "Nové Město na Moravě",
        "dvurkralove": "Dvůr Králové n. L.",
        "kostelecnadorlici": "Kostelec nad Orlicí",
        "rychnov": "Rychnov nad Kněžnou",
        "jablonec": "Jablonec nad Nisou",
        "ustinadorlici": "Ústí nad Orlicí",
        "kralupy": "Kralupy nad Vltavou",
        "ricany": "Říčany",
        "roudnice": "Roudnice nad Labem",
        "varnsdorf": "Varnsdorf",
    ]

    #expect(timetables?.contains { $0["slug"] as? String == "vlakyautobusymhdvse" } == true)
    #expect(timetables?.contains { $0["displayName"] as? String == "All timetables" } == true)
    #expect(timetables?.count == 118)
    #expect(cityTimetables?.count == 104)
    let slugs = Set(timetables?.compactMap { $0["slug"] as? String } ?? [])
    #expect(slugs.isDisjoint(with: ["vlakyautobusymhd", "brandys", "mnisekpodbrdy"]))
    #expect(cityTimetables?.contains { $0["slug"] as? String == "praha" } == false)
    for (slug, city) in addedCityCatalogs {
        #expect(cityTimetables?.contains {
            $0["slug"] as? String == slug
                && $0["displayName"] as? String == "Urban Public Transport \(city)"
        } == true)
    }
}

@Test func timetablesCommandRejectsUnknownOptions() async {
    let output = await englishCommandRunner(client: MockIDOSClient()).output(for: ["timetables", "--unknown"])

    #expect(output.contains("❌ Error: Unknown option: --unknown."))
}

@Test func aliasesCommandAddsListsAndRemovesStopAliases() async throws {
    let aliasFile = temporaryAliasFile()
    let runner = englishCommandRunner(client: MockIDOSClient(), aliasFile: aliasFile)

    let addOutput = await runner.output(for: [
        "aliases", "add", "home", "-s", "Frýdek,Na Veselé", "-T", "odis",
    ])
    #expect(addOutput.contains("🌰 Alias added: home → Frýdek,Na Veselé (ODIS)"))

    let listOutput = await runner.output(for: ["aliases", "list"])
    #expect(listOutput.contains("🌰 Stop aliases:\n\n  home → Frýdek,Na Veselé (ODIS)"))

    let jsonOutput = await runner.output(for: ["aliases", "list", "-o", "json"])
    let json = try jsonDictionary(jsonOutput)
    let aliases = try #require(json["aliases"] as? [[String: Any]])
    #expect(aliases.first?["name"] as? String == "home")
    #expect(aliases.first?["station"] as? String == "Frýdek,Na Veselé")
    #expect((aliases.first?["timetable"] as? [String: Any])?["slug"] as? String == "odis")

    let removeOutput = await runner.output(for: ["aliases", "remove", "home"])
    #expect(removeOutput.contains("🌰 Alias removed: home → Frýdek,Na Veselé (ODIS)"))

    let emptyOutput = await runner.output(for: ["aliases", "list"])
    #expect(emptyOutput.contains("🌰 No stop aliases saved."))
}

@Test func aliasesCommandAddsStopAliasWithPositionalStation() async throws {
    let aliasFile = temporaryAliasFile()
    let runner = englishCommandRunner(client: MockIDOSClient(), aliasFile: aliasFile)

    let addOutput = await runner.output(for: [
        "aliases", "add", "s", "Sídliště Petrovice", "--timetable", "pid",
    ])

    #expect(addOutput.contains("🌰 Alias added: s → Sídliště Petrovice (Prague + PID)"))

    let listOutput = await runner.output(for: ["aliases", "list"])
    #expect(listOutput.contains("s → Sídliště Petrovice (Prague + PID)"))
}

@Test func unsupportedCalendarFormatLeavesAliasesUntouched() async throws {
    let aliasFile = temporaryAliasFile()
    let runner = englishCommandRunner(client: MockIDOSClient(), aliasFile: aliasFile)
    guard case .failure(let addError) = await runner.run([
        "aliases", "add", "home", "Praha", "-T", "pid", "--format", "ics",
    ]) else {
        Issue.record("Expected an error for calendar output when adding an alias")
        return
    }
    #expect(addError.contains("iCal output is not available for aliases."))
    #expect(try aliasFile.load().aliases.isEmpty)

    guard case .success = await runner.run(["aliases", "add", "home", "Praha", "-T", "pid"]) else {
        Issue.record("Expected the alias to be saved with the default format")
        return
    }
    guard case .failure(let removeError) = await runner.run(["aliases", "remove", "home", "-o", "ics"]) else {
        Issue.record("Expected an error for calendar output when removing an alias")
        return
    }
    #expect(removeError.contains("iCal output is not available for aliases."))
    #expect(try aliasFile.load().alias(named: "home")?.station == "Praha")
}

@Test func aliasesCommandRejectsAmbiguousStationNames() async {
    let aliasFile = temporaryAliasFile()
    let runner = englishCommandRunner(
        client: MockIDOSClient(stationResultsByPrefix: ["sí pe": ambiguousPIDStationSuggestions()]),
        aliasFile: aliasFile
    )

    let output = await runner.output(for: [
        "aliases", "add", "s", "sí pe", "--timetable", "pid",
    ])

    #expect(output.contains("❌ Error: Ambiguous station name: sí pe (Prague + PID)."))
    #expect(output.contains("1. Sídliště Petrovice - stop (Praha)"))
    #expect(output.contains("2. Sídliště Petřiny - stop (Praha)"))
    #expect(output.contains("--station 'Sídliště Petrovice @place:idos/pid/301003%1F6362'"))
}

@Test(arguments: [false, true])
func aliasAddPersistsAnExactStationForLaterSearches(useFilter: Bool) async throws {
    let name = "Frýdek-Místek"
    let aliasFile = temporaryAliasFile()
    let station = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "station", value: "100003", value2: "9802")
    let stop = TransitSuggestion(timetableIdentifier: "vlaky", text: name, description: "stop", value: "301003", value2: "987")
    let selection = try #require(TransitPlaceSelection(suggestion: station))
    let creator = englishCommandRunner(
        client: MockIDOSClient(stationResultsByPrefix: [name: [stop, station]]), aliasFile: aliasFile
    )
    let stationInput = useFilter ? name : "\(name) (stanice)"
    let filter = useFilter ? ["--place-type", "only:station"] : []
    let add = await creator.output(for: ["aliases", "add", "fm", "--station", stationInput, "-T", "vlaky"] + filter)
    #expect(add.contains("🌰 Alias added: fm → \(name) (Trains)"))

    // Older readers still see a usable station name and timetable.
    let alias = try #require(try aliasFile.load().alias(named: "fm"))
    #expect(alias.station == name)
    #expect(alias.timetable.identifier == "vlaky")

    let client = MockIDOSClient(
        expectedFrom: name, expectedFromSelection: selection,
        expectedDepartureTimetable: "vlaky", expectedStation: name, expectedStationSelection: selection
    )
    let reader = englishCommandRunner(client: client, aliasFile: aliasFile)
    let departures = await reader.output(for: ["departures", "--station", "FM"])
    let connections = await reader.output(for: ["connections", "--from", "fm", "--to", "Brno"])
    #expect(departures.contains("🚏 Departures \(name)"))
    #expect(connections.contains("🧭 Connections \(name) → Brno"))

    let update = await creator.output(for: ["aliases", "add", "FM", "--station", "Praha", "-T", "vlaky"])
    #expect(update.contains("🌰 Alias updated: FM → Praha (Trains)"))
    let updated = try aliasFile.loadWithSelections()
    let updatedAlias = try #require(updated.alias(named: "fm"))
    #expect(updatedAlias.station == "Praha")
    #expect(updated.stationSelection(for: updatedAlias) == nil)
}

@Test func aliasesCommandPrintsDatabasePath() async {
    let aliasFile = temporaryAliasFile()
    let output = await englishCommandRunner(client: MockIDOSClient(), aliasFile: aliasFile).output(for: ["aliases", "path"])

    #expect(output.contains("🌰 Alias database:"))
    #expect(output.contains(aliasFile.fileURL.path))
}

@Test func connectionCommandUsesStopAliasesAndInferredTimetable() async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(name: "home", station: "Frýdek,Na Veselé", timetable: try IDOSTimetable.resolve("odis")))
    try database.upsert(StopAlias(name: "work", station: "Ostrava,Hrabůvka,Benzina", timetable: try IDOSTimetable.resolve("odis")))
    try aliasFile.save(database)

    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedConnectionTimetable: "odis",
            expectedFrom: "Frýdek,Na Veselé",
            expectedTo: "Ostrava,Hrabůvka,Benzina"
        ),
        aliasFile: aliasFile
    ).output(for: ["connections", "--from", "home", "--to", "work", "--limit", "1"])

    #expect(output.contains("🧭 Connections Frýdek,Na Veselé → Ostrava,Hrabůvka,Benzina (ODIS)"))
}

@Test func connectionCommandUsesStopAliasesInRouteExpression() async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(name: "home", station: "Frýdek,Na Veselé", timetable: try IDOSTimetable.resolve("odis")))
    try database.upsert(StopAlias(name: "work", station: "Ostrava,Hrabůvka,Benzina", timetable: try IDOSTimetable.resolve("odis")))
    try aliasFile.save(database)

    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedConnectionTimetable: "odis",
            expectedFrom: "Frýdek,Na Veselé",
            expectedTo: "Ostrava,Hrabůvka,Benzina"
        ),
        aliasFile: aliasFile
    ).output(for: ["connections", "home→work", "--limit", "1"])

    #expect(output.contains("🧭 Connections Frýdek,Na Veselé → Ostrava,Hrabůvka,Benzina (ODIS)"))
}

@Test func connectionCommandUsesStopAliasesAsTwoPositionalPlaces() async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(name: "home", station: "Frýdek,Na Veselé", timetable: try IDOSTimetable.resolve("odis")))
    try database.upsert(StopAlias(name: "work", station: "Ostrava,Hrabůvka,Benzina", timetable: try IDOSTimetable.resolve("odis")))
    try aliasFile.save(database)

    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedConnectionTimetable: "odis",
            expectedFrom: "Frýdek,Na Veselé",
            expectedTo: "Ostrava,Hrabůvka,Benzina"
        ),
        aliasFile: aliasFile
    ).output(for: ["connections", "home", "work", "--limit", "1"])

    #expect(output.contains("🧭 Connections Frýdek,Na Veselé → Ostrava,Hrabůvka,Benzina (ODIS)"))
}

@Test func rootCommandUsesStopAliasesAsTwoPositionalPlaces() async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(name: "home", station: "Frýdek,Na Veselé", timetable: try IDOSTimetable.resolve("odis")))
    try database.upsert(StopAlias(name: "work", station: "Ostrava,Hrabůvka,Benzina", timetable: try IDOSTimetable.resolve("odis")))
    try aliasFile.save(database)

    let output = await englishCommandRunner(
        client: MockIDOSClient(
            expectedConnectionTimetable: "odis",
            expectedFrom: "Frýdek,Na Veselé",
            expectedTo: "Ostrava,Hrabůvka,Benzina"
        ),
        aliasFile: aliasFile
    ).output(for: ["home", "work", "--limit", "1"])

    #expect(output.contains("🧭 Connections Frýdek,Na Veselé → Ostrava,Hrabůvka,Benzina (ODIS)"))
}

@Test func departuresCommandUsesStopAliasAndInferredTimetable() async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(
        name: "benzina",
        station: "Ostrava,Hrabůvka,Benzina",
        timetable: try IDOSTimetable.resolve("odis")
    ))
    try aliasFile.save(database)

    let output = await englishCommandRunner(client: MockIDOSClient(), aliasFile: aliasFile).output(
        for: ["departures", "--station", "benzina", "--limit", "1"]
    )

    #expect(output.contains("🚏 Departures Ostrava,Hrabůvka,Benzina (ODIS)"))
}

@Test(arguments: ["work", "my-work", "vlaky:abc.123", "v:abc.123", "vm:abc.123"])
func rootCommandUsesStopAliasAsDepartureStation(name: String) async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(
        name: name,
        station: "Ostrava,Hrabůvka,Benzina",
        timetable: try IDOSTimetable.resolve("odis")
    ))
    try aliasFile.save(database)

    let output = await englishCommandRunner(client: MockIDOSClient(rejectsSuggestions: true), aliasFile: aliasFile).output(
        for: [name, "--limit", "1"]
    )

    #expect(output.contains("🚏 Departures Ostrava,Hrabůvka,Benzina (ODIS)"))
}

@Test func connectionCommandRejectsConflictingStopAliasTimetables() async throws {
    let aliasFile = temporaryAliasFile()
    var database = StopAliasDatabase()
    try database.upsert(StopAlias(name: "home", station: "Frýdek,Na Veselé", timetable: try IDOSTimetable.resolve("odis")))
    try database.upsert(StopAlias(name: "main", station: "Praha hl.n.", timetable: try IDOSTimetable.resolve("vlaky")))
    try aliasFile.save(database)

    let output = await englishCommandRunner(client: MockIDOSClient(), aliasFile: aliasFile).output(
        for: ["connections", "--from", "home", "--to", "main"]
    )

    #expect(output.contains("❌ Error: Stop aliases use conflicting timetables: ODIS and Trains."))
}

private let connectionInvocations = [
    ["connections", "Praha", "Brno", "-T", "vlaky"],
    ["Praha", "Brno", "-T", "vlaky"],
    ["Praha→Brno", "-T", "vlaky"],
    ["-f", "Praha", "-t", "Brno", "-T", "vlaky"],
]

private let journeyInvocations = connectionInvocations + [
    ["departures", "Praha", "-T", "pid"],
    ["arrivals", "Praha", "-T", "pid"],
    ["Praha", "-T", "pid"],
]

@Test(arguments: journeyInvocations, [
    ["--arrival", "--departure"], ["--departure", "--arrival"],
    ["--arrival", "-p"], ["-p", "--arrival"],
    ["-a", "--departure"], ["--departure", "-a"],
    ["-a", "-p"], ["-p", "-a"], ["-ap"], ["-pa"],
])
func journeyCommandsRejectConflictingTimeModes(invocation: [String], flags: [String]) async {
    await expectOptionConflict(invocation + flags, "--arrival and --departure")
}

@Test(arguments: connectionInvocations)
func connectionsRejectTheRemovedDetailsFlag(invocation: [String]) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(for: invocation + ["--details"])
    #expect(output.contains("Unknown option: --details."))
}

@Test(arguments: connectionInvocations, ["ics", "ical", "calendar"])
func connectionInvocationsRejectCalendarOutput(invocation: [String], format: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let formatOptions = [["--format", format], ["-o", format], ["--format=\(format)"], ["-o=\(format)"]]
    for formatOption in formatOptions {
        for flags in [formatOption, ["--detail"] + formatOption] {
            let output = await runner.output(for: invocation + flags)
            #expect(output.contains("iCal output is not available for connections."))
        }
    }
}

@Test(arguments: ["ics", "ical", "calendar"])
func connectionDetailRejectsExportWithCalendarImport(format: String) async {
    let invocation = ["detail", "vlaky:abc"]
    let formatOptions = [["--format", format], ["-o", format], ["--format=\(format)"], ["-o=\(format)"]]
    for formatOption in formatOptions {
        for flag in ["--add-to-calendar", "-c"] {
            await expectOptionConflict(invocation + [flag] + formatOption, "--add-to-calendar and --format ics")
            await expectOptionConflict(invocation + formatOption + [flag], "--add-to-calendar and --format ics")
        }
    }
    await expectOptionConflict(invocation + ["-co", format], "--add-to-calendar and --format ics")
}

@Test(arguments: connectionInvocations, ["--add-to-calendar", "-c"])
func connectionInvocationsRejectCalendarImport(invocation: [String], calendarFlag: String) async {
    let runner = englishCommandRunner(client: MockIDOSClient())
    let output = await runner.output(for: invocation + [calendarFlag])
    #expect(output.contains("Unknown option: \(calendarFlag)."))
}

private struct ConflictingFilterOperations: Sendable {
    let option: String
    let only: String
    let exclude: String
}

@Test(arguments: connectionInvocations, [
    ConflictingFilterOperations(option: "--transport-mode", only: "regional-train", exclude: "city-trolleybus"),
    ConflictingFilterOperations(option: "--carrier", only: "RegioJet", exclude: "LEO Express"),
    ConflictingFilterOperations(option: "--line", only: "R19", exclude: "Ex3"),
])
private func connectionInvocationsRejectConflictingFilterOperations(
    invocation: [String], filter: ConflictingFilterOperations
) async {
    let onlyValue = "only:\(filter.only)"
    let excludeValue = "exclude:\(filter.exclude)"
    let onlyOptions = [[filter.option, onlyValue], ["\(filter.option)=\(onlyValue)"]]
    let excludeOptions = [[filter.option, excludeValue], ["\(filter.option)=\(excludeValue)"]]
    let conflict = "\(filter.option) only and \(filter.option) exclude"
    for only in onlyOptions {
        for exclude in excludeOptions {
            await expectOptionConflict(invocation + only + exclude, conflict)
            await expectOptionConflict(invocation + exclude + only, conflict)
        }
    }
}

private func expectOptionConflict(
    _ arguments: [String], _ conflictingOptions: String, sourceLocation: SourceLocation = #_sourceLocation
) async {
    let runner = englishCommandRunner(
        client: MockIDOSClient(),
        aliasFile: temporaryAliasFile(),
        calendarImporter: MockCalendarImporter(path: "/tmp/kastan-test.ics")
    )
    guard case .failure(let output) = await runner.run(arguments) else {
        Issue.record("Expected an option conflict for \(arguments)", sourceLocation: sourceLocation)
        return
    }
    #expect(
        output == "❌ Error: Conflicting options: \(conflictingOptions). Use only one.",
        "Arguments: \(arguments)",
        sourceLocation: sourceLocation
    )
}

private func englishCommandRunner(
    client: IDOSClienting = IDOSClient(),
    aliasFile: StopAliasFile = StopAliasFile(),
    calendarImporter: CalendarImporting = SystemCalendarImporter()
) -> CommandRunner {
    CommandRunner(
        client: client,
        aliasFile: aliasFile,
        calendarImporter: calendarImporter,
        preferredLanguageIdentifiers: ["en"],
        environment: [:]
    )
}

/// Supplies two provider catalogs with the same timetable identifier so CLI routing cannot pass by accident.
private struct CLIRoutingDataSource: TransitDataSource {
    let descriptor: TransitDataSourceDescriptor
    let defaultTimetable: TransitTimetable

    init(
        id: TransitDataSourceID,
        timetableName: String,
        capabilities: Set<TransitDataSourceCapability> = [.timetables],
        connectionOptions: Set<TransitConnectionOption> = []
    ) {
        descriptor = TransitDataSourceDescriptor(
            id: id,
            displayName: timetableName,
            capabilities: capabilities,
            connectionOptions: connectionOptions
        )
        defaultTimetable = TransitTimetable(
            dataSourceID: id,
            identifier: "shared",
            displayName: timetableName
        )
    }

    func findConnections(request: TransitConnectionRequest) async throws -> [TransitConnection] {
        []
    }
}

private func timetableName(in output: String) throws -> String? {
    let json = try jsonDictionary(output)
    let timetables = try #require(json["timetables"] as? [[String: Any]])
    return timetables.first?["displayName"] as? String
}

private struct MockIDOSClient: IDOSClienting, TransitConnectionDetailProviding, IDOSPermanentCalendarProviding,
    IDOSDelayHistoryProviding
{
    let descriptor = TransitDataSourceDescriptor.idos
    var expectedConnectionTimetable = "vlaky"
    var expectedFrom = "Praha"
    var expectedTo = "Brno"
    var expectedFromSelection: TransitPlaceSelection? = nil
    var expectedToSelection: TransitPlaceSelection? = nil
    var expectedIsArrival = false
    var expectedOnlyDirect = false
    var expectedVia: [String] = []
    var expectedViaSelections: [TransitPlaceSelection?]? = nil
    var expectedTransportModeFilter: TransitConnectionTransportModeFilter? = nil
    var expectedCarrierFilter: TransitConnectionNameFilter? = nil
    var expectedLineFilter: TransitConnectionNameFilter? = nil
    var expectedMaxTransfers: Int? = nil
    var expectedMinimumTransferTime: Int? = nil
    var expectedMaximumTransferTime: Int? = nil
    var expectedMaximumWalkingTime: Int? = nil
    var expectedMaximumCityWalkingTime: Int? = nil
    var expectedWalkToNearbyStops: Bool? = nil
    var expectedSameNameWalkingTransfersOnly: Bool? = nil
    var expectedWheelchairAccessibleConnectionsOnly: Bool? = nil
    var expectedLowFloorConnectionsOnly: Bool? = nil
    var expectedPreferTrainsOverBuses: Bool? = nil
    var expectedTrainConnectionsForWheelchairPassengers: Bool? = nil
    var expectedTrainConnectionsForPassengersWithChildren: Bool? = nil
    var expectedConnectionsForPassengersWithBicycles: Bool? = nil
    var expectedPreferBusyRoutes: Bool? = nil
    var expectedBedOrCouchettePreference: TransitBedOrCouchettePreference? = nil
    var expectedTrainsWithoutCompulsoryReservationOnly: Bool? = nil
    var expectedConnectionResultLimit: Int? = nil
    var validatesConnectionResultLimit = false
    var failConnectionsWithNetworkError = false
    var connectionResults: [IDOSConnection]? = nil
    var expectedDepartureTimetable = "odis"
    var expectedStation = "Ostrava,Hrabůvka,Benzina"
    var expectedStationSelection: TransitPlaceSelection? = nil
    var resolvedStationName: String? = nil
    var expectedDepartureIsArrival = false
    var departureResults: [IDOSDeparture]? = nil
    var rejectsSuggestions = false
    var suggestionResultsByPrefix: [String: [IDOSSuggestion]] = [:]
    var stationResultsByPrefix: [String: [IDOSSuggestion]] = [:]
    var expectedServiceTimetable = IDOSTimetable.defaultTimetable.slug
    var expectedServiceLanguage: IDOSLanguage = .english
    var expectedStationTimetable = "pid"
    var expectedStationTimetableMunicipality: IDOSStationTimetableMunicipality? = nil
    var expectedStationTimetableLine = "Bus 154"
    var expectedStationTimetableFrom = "Strašnická"
    var expectedStationTimetableTo = "Sídliště Libuš"
    var expectedStationTimetableLanguage: IDOSLanguage = .english
    var loadConnectionSearchOptions: (@Sendable (TransitTimetable, TransitLanguage) throws -> TransitConnectionSearchOptions)?
    var loadDelayHistory: (@Sendable (IDOSConnectionReference, TransitLanguage) throws -> [IDOSDelayHistoryLeg])?
    var loadConnectionDetail: (@Sendable (TransitConnection, TransitTimetable, TransitLanguage) throws -> TransitConnectionDetail)?
    var loadDateLimits: (@Sendable (TransitServiceDetail, TransitLanguage) throws -> TransitServiceDateLimits)?
    var loadServiceDetail: (@Sendable (String, TransitTimetable, TransitLanguage) throws -> TransitServiceDetail)?
    var loadServiceCalendar: (@Sendable (TransitServiceDetail, TransitLanguage) throws -> String)?
    var loadPermanentCalendar: (@Sendable (URL, TransitTimetable, TransitLanguage) throws -> String)?
    var loadStationTimetableStops: (@Sendable (String, String, TransitTimetable, TransitStationTimetableMunicipality?) throws -> [TransitSuggestion])?

    func knownConnectionSearchOptions(for timetable: TransitTimetable) -> TransitConnectionSearchOptions? {
        nil
    }

    func connectionSearchOptions(
        for timetable: TransitTimetable,
        language: TransitLanguage
    ) async throws -> TransitConnectionSearchOptions {
        guard let loadConnectionSearchOptions else {
            Issue.record("Unexpected connection search options request")
            return TransitConnectionSearchOptions(options: [])
        }
        return try loadConnectionSearchOptions(timetable, language)
    }

    func suggest(prefix: String, limit: Int, timetable: IDOSTimetable) async throws -> [IDOSSuggestion] {
        #expect(!rejectsSuggestions, "Unexpected suggestion lookup for \(prefix)")
        if let suggestions = suggestionResultsByPrefix[prefix] {
            return Array(suggestions.prefix(limit))
        }

        return prefix == "Praha" ? Array(stationSuggestions.prefix(limit)) : []
    }

    func searchStations(prefix: String, limit: Int, timetable: IDOSTimetable) async throws -> [IDOSSuggestion] {
        #expect(!rejectsSuggestions, "Unexpected station lookup for \(prefix)")
        if let stations = stationResultsByPrefix[prefix] {
            return Array(stations.prefix(limit))
        }

        return prefix == "Praha" ? Array(stationSuggestions.prefix(limit)) : []
    }

    private var stationSuggestions: [IDOSSuggestion] {
        return [
            IDOSSuggestion(
                selectedText: "Praha hl.n.",
                text: "Praha hl.n.",
                description: "station, district Praha, trains, urban public transport",
                region: "district Praha",
                value: "100003",
                value2: "25948",
                iconId: 14,
                coorX: 50.082979,
                coorY: 14.43595
            )
        ]
    }

    func findConnections(request: IDOSConnectionRequest) async throws -> [IDOSConnection] {
        #expect(request.timetable.slug == expectedConnectionTimetable)
        #expect(request.from == expectedFrom)
        #expect(request.to == expectedTo)
        #expect(request.fromSelection == expectedFromSelection)
        #expect(request.toSelection == expectedToSelection)
        #expect(request.isArrival == expectedIsArrival)
        #expect(request.onlyDirect == expectedOnlyDirect)
        #expect(request.via == expectedVia)
        #expect(request.viaSelections == expectedViaSelections)
        #expect(request.transportModeFilter == expectedTransportModeFilter)
        #expect(request.carrierFilter == expectedCarrierFilter)
        #expect(request.lineFilter == expectedLineFilter)
        #expect(request.maxTransfers == expectedMaxTransfers)
        #expect(request.minimumTransferTime == expectedMinimumTransferTime)
        #expect(request.maximumTransferTime == expectedMaximumTransferTime)
        #expect(request.maximumWalkingTime == expectedMaximumWalkingTime)
        #expect(request.maximumCityWalkingTime == expectedMaximumCityWalkingTime)
        #expect(request.walkToNearbyStops == expectedWalkToNearbyStops)
        #expect(request.sameNameWalkingTransfersOnly == expectedSameNameWalkingTransfersOnly)
        #expect(
            request.wheelchairAccessibleConnectionsOnly
                == expectedWheelchairAccessibleConnectionsOnly
        )
        #expect(request.lowFloorConnectionsOnly == expectedLowFloorConnectionsOnly)
        #expect(request.preferTrainsOverBuses == expectedPreferTrainsOverBuses)
        #expect(
            request.trainConnectionsForWheelchairPassengers
                == expectedTrainConnectionsForWheelchairPassengers
        )
        #expect(
            request.trainConnectionsForPassengersWithChildren
                == expectedTrainConnectionsForPassengersWithChildren
        )
        #expect(
            request.connectionsForPassengersWithBicycles
                == expectedConnectionsForPassengersWithBicycles
        )
        #expect(request.preferBusyRoutes == expectedPreferBusyRoutes)
        #expect(request.bedOrCouchettePreference == expectedBedOrCouchettePreference)
        #expect(request.trainsWithoutCompulsoryReservationOnly == expectedTrainsWithoutCompulsoryReservationOnly)
        if validatesConnectionResultLimit {
            #expect(request.resultLimit == expectedConnectionResultLimit)
        }

        if failConnectionsWithNetworkError {
            throw IDOSError.networkUnavailable("")
        }

        if let connectionResults {
            return connectionResults
        }

        return [
            IDOSConnection(
                id: "396829589",
                departureTime: "12:04",
                departureStation: "Praha hl.n.",
                arrivalTime: "15:44",
                arrivalStation: "Brno hl.n.",
                duration: "3 hod 40 min",
                legs: [
                    IDOSConnectionLeg(
                        name: "R9 (R 981 Vysočina)",
                        id: "vlaky:0-74552-18.06.2026 12:04:00",
                        color: "#008000",
                        transportMode: .train,
                        departureTime: "12:04",
                        fromStation: "Praha hl.n.",
                        fromTariffZone: "P",
                        fromPlatform: "4",
                        arrivalTime: "15:44",
                        toStation: "Brno hl.n.",
                        toTariffZone: "100",
                        carrier: "České dráhy, a.s.",
                        delay: "Currently no delay"
                    )
                ],
                shareURL: "https://idos.cz/en/vlaky/spojeni/prehled/?p=abc"
            )
        ]
    }

    func serviceCalendar(for service: TransitServiceDetail, language: TransitLanguage) async throws -> String {
        let load = try #require(loadServiceCalendar)
        return try load(service, language)
    }

    func connectionCalendar(at permalink: URL, timetable: TransitTimetable, language: TransitLanguage) async throws -> String {
        let load = try #require(loadPermanentCalendar)
        return try load(permalink, timetable, language)
    }

    func delayHistory(for reference: IDOSConnectionReference, language: TransitLanguage) async throws -> [IDOSDelayHistoryLeg] {
        guard let loadDelayHistory else {
            Issue.record("Unexpected delay history request")
            return []
        }
        return try loadDelayHistory(reference, language)
    }

    func connectionDetail(
        for connection: TransitConnection,
        timetable: TransitTimetable,
        language: TransitLanguage
    ) async throws -> TransitConnectionDetail {
        guard let loadConnectionDetail else {
            Issue.record("Unexpected connection detail request")
            return TransitConnectionDetail()
        }
        return try loadConnectionDetail(connection, timetable, language)
    }

    func connectionFares(
        for connection: TransitConnection,
        timetable: TransitTimetable,
        language: TransitLanguage
    ) async throws -> [TransitConnectionFare] {
        try await connectionDetail(for: connection, timetable: timetable, language: language).fares
    }

    func findDepartures(request: IDOSDeparturesRequest) async throws -> [IDOSDeparture] {
        #expect(request.timetable.slug == expectedDepartureTimetable)
        #expect(request.station == expectedStation)
        #expect(request.stationSelection == expectedStationSelection)
        #expect(request.isArrival == expectedDepartureIsArrival)

        if let departureResults {
            return departureResults
        }

        return [
            IDOSDeparture(
                id: "odis:1-4286-18.06.2026 16:03:00",
                stationName: resolvedStationName,
                time: "16:03",
                lineName: "Bus 980",
                lineColor: "#0000FF",
                transportMode: .bus,
                destination: "Rožnov p.Radh.,,aut.st.",
                tariffZone: "70",
                platform: "1",
                via: "Frýdek-Místek,Místek,Anenská",
                carrier: "Transdev Slezsko a.s.",
                delay: "Currently no delay"
            )
        ]
    }

    func searchStationTimetableStops(
        prefix: String,
        line: String,
        limit: Int,
        timetable: TransitTimetable,
        municipality: TransitStationTimetableMunicipality?
    ) async throws -> [TransitSuggestion] {
        guard let loadStationTimetableStops else {
            Issue.record("Unexpected station timetable stop request")
            return []
        }
        return Array(try loadStationTimetableStops(prefix, line, timetable, municipality).prefix(limit))
    }

    func findStationTimetable(
        request: IDOSStationTimetableRequest,
        language: IDOSLanguage
    ) async throws -> IDOSStationTimetable {
        #expect(request.timetable.slug == expectedStationTimetable)
        #expect(request.municipality == expectedStationTimetableMunicipality)
        #expect(request.line == expectedStationTimetableLine)
        #expect(request.from == expectedStationTimetableFrom)
        #expect(request.to == expectedStationTimetableTo)
        #expect(request.date == "17.7.2026")
        #expect(request.wholeWeek)
        #expect(language == expectedStationTimetableLanguage)

        return IDOSStationTimetable(
            timetable: request.timetable,
            municipality: request.municipality,
            lineName: request.line,
            transportMode: .bus,
            fromStop: request.from,
            toStop: request.to,
            stops: [
                IDOSStationTimetableStop(
                    name: request.from,
                    minuteOffset: 0,
                    tariffZone: "0",
                    platform: "1",
                    isSelected: true,
                    notes: ["request stop"]
                ),
                IDOSStationTimetableStop(
                    name: "Na Hroudě",
                    minuteOffset: 1,
                    tariffZone: "B",
                    platform: "2",
                    notes: ["wheelchair accessible stop"]
                ),
            ],
            schedules: [
                IDOSStationTimetableSchedule(
                    label: "17.7.2026 Friday",
                    hours: [
                        IDOSStationTimetableHour(hour: "5", departures: ["13", "35A", "55"]),
                        IDOSStationTimetableHour(hour: "6", departures: []),
                    ]
                ),
            ],
            explanations: ["A: runs only to stop Háje"],
            notes: ["valid from 1.7.2026"],
            isLockout: true,
            shareURL: "https://idos.cz/en/pid/zjr/?l=154"
        )
    }

    func serviceDateLimits(
        for service: TransitServiceDetail, language: TransitLanguage
    ) async throws -> TransitServiceDateLimits {
        guard let loadDateLimits else { throw IDOSError.dateLimitsUnavailable }
        return try loadDateLimits(service, language)
    }

    func serviceDetail(id: String, timetable: IDOSTimetable) async throws -> IDOSServiceDetail {
        #expect(id == "vlaky:0-74552-18.06.2026 12:04:00")
        #expect(timetable.slug == expectedServiceTimetable)
        return mockServiceDetail(id: id)
    }

    func serviceDetail(
        id: String,
        timetable: IDOSTimetable,
        language: IDOSLanguage
    ) async throws -> IDOSServiceDetail {
        if let loadServiceDetail { return try loadServiceDetail(id, timetable, language) }
        if id == "odis:1-4286-18.06.2026 16:03:00" { throw IDOSError.invalidResponse }
        #expect(id == "vlaky:0-74552-18.06.2026 12:04:00")
        #expect(timetable.slug == expectedServiceTimetable)
        #expect(language == expectedServiceLanguage)
        return mockServiceDetail(id: id, language: language)
    }
}

private func mockServiceDetail(
    id: String,
    language: IDOSLanguage = .english
) -> IDOSServiceDetail {
    let isCzech = language == .czech
    return IDOSServiceDetail(
        id: id,
        timetable: IDOSTimetable(slug: "vlaky", displayName: "Trains"),
        name: "RJ 1051 RegioJet",
        color: "#008000",
        transportMode: .train,
        date: "18.6.2026",
        stops: [
            IDOSServiceStop(
                name: "Praha-Zahradní Město",
                departureTime: "11:45",
                track: "3",
                distance: "0 km",
                notes: [isCzech ? "Omezení provozu" : "Traffic restrictions"]
            ),
            IDOSServiceStop(
                name: "Praha hl.n.",
                arrivalTime: "11:53",
                departureTime: "12:04",
                tariffZone: "P",
                distance: "7 km",
                notes: [isCzech ? "přestup na Metro" : "transfer to the undeground"]
            ),
            IDOSServiceStop(
                name: "Brno hl.n.",
                arrivalTime: "15:44",
                platformTrack: "3/1",
                distance: "262 km",
                notes: isCzech
                    ? [
                        "bezbariérově přístupná stanice",
                        "zastávka s možností přestupu na železniční dopravu",
                    ]
                    : ["wheelchair accessible station", "rail station"]
            ),
        ],
        information: [
            isCzech ? "Plánované omezení provozu" : "Planned traffic restriction",
            "České dráhy, a.s.",
        ],
        shareURL: "https://idos.cz/service"
    )
}

private struct MockCalendarImporter: CalendarImporting {
    var path: String
    var expectedCalendar: String? = nil

    func add(calendar: String, fileName: String) throws -> URL {
        #expect(calendar.contains("BEGIN:VCALENDAR"))
        #expect(fileName == "kastan.ics")
        if let expectedCalendar {
            #expect(calendar == expectedCalendar)
        }

        return URL(fileURLWithPath: path)
    }
}

private func connectionResult(
    id: String,
    duration: String,
    legNames: [String],
    transportMode: IDOSTransportMode? = .train
) -> IDOSConnection {
    IDOSConnection(
        id: id,
        departureTime: "12:00",
        departureStation: "Praha hl.n.",
        arrivalTime: "16:00",
        arrivalStation: "Brno hl.n.",
        duration: duration,
        legs: legNames.enumerated().map { index, name in
            IDOSConnectionLeg(
                name: name,
                transportMode: transportMode,
                departureTime: "1\(index + 2):00",
                fromStation: index == 0 ? "Praha hl.n." : "Pardubice hl.n.",
                arrivalTime: "1\(index + 3):00",
                toStation: index == legNames.count - 1 ? "Brno hl.n." : "Pardubice hl.n."
            )
        }
    )
}

private func ambiguousPIDStationSuggestions() -> [IDOSSuggestion] {
    [
        IDOSSuggestion(
            timetableIdentifier: "pid",
            selectedText: "Sídliště Petrovice",
            text: "Sídliště Petrovice",
            description: "stop (Praha)",
            value: "301003",
            value2: "6362",
            iconId: 4
        ),
        IDOSSuggestion(
            timetableIdentifier: "pid",
            selectedText: "Sídliště Petřiny",
            text: "Sídliště Petřiny",
            description: "stop (Praha)",
            value: "301003",
            value2: "6363",
            iconId: 15
        ),
    ]
}

private func jsonDictionary(_ output: String) throws -> [String: Any] {
    let object = try JSONSerialization.jsonObject(with: Data(output.utf8))
    return try #require(object as? [String: Any])
}

private func temporaryAliasFile() -> StopAliasFile {
    StopAliasFile(fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent("kastan-tests-\(UUID().uuidString)")
        .appendingPathComponent("aliases.json"))
}
