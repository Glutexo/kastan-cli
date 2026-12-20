import Foundation
import Kastan

/// A service's published operating days. Missing dates never imply that the service does not run.
struct ServiceCalendar: Encodable {
    enum Status: String, Encodable {
        case runs, doesNotRun, informationUnavailable

        init(_ value: TransitServiceDateLimits.DayStatus?) {
            switch value {
            case .runs: self = .runs
            case .doesNotRun: self = .doesNotRun
            case .informationUnavailable, nil: self = .informationUnavailable
            }
        }

        var marker: String {
            switch self {
            case .runs: "+"
            case .doesNotRun: "−"
            case .informationUnavailable: "?"
            }
        }

        var label: LocalizationKey {
            switch self {
            case .runs: .serviceRuns
            case .doesNotRun: .serviceDoesNotRun
            case .informationUnavailable: .serviceDayUnknown
            }
        }
    }

    struct Day: Encodable {
        let date: TransitDate
        let status: Status
    }

    let serviceID: String
    let name: String
    let timetable: TransitTimetable
    let route: String?
    let days: [Day]
    private let selectedDay: Day
    private let today: Day
    private let singleDay: Bool

    private enum CodingKeys: String, CodingKey {
        case serviceID, name, timetable, days
    }

    /// Show the selected service month unless the caller requests a single day or all months.
    init(
        service: TransitServiceDetail, limits: TransitServiceDateLimits, date: TransitDate?,
        allMonths: Bool, now: Date = Date()
    ) {
        serviceID = service.id
        name = service.name
        timetable = service.timetable
        if service.stops.count >= 2,
           let first = service.stops.first?.name, !first.isEmpty,
           let last = service.stops.last?.name, !last.isEmpty {
            route = "\(first) → \(last)"
        } else {
            route = nil
        }
        // Look up both statuses before filtering so today's summary survives a change of month.
        let selected = date ?? IDOSConnectionReference.serviceDate(from: service.id) ?? limits.referenceServiceDate
        selectedDay = Day(date: selected, status: Status(limits.status(on: selected)))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = limits.timeZone ?? .current
        let current = TransitDate(now, calendar: calendar)
        today = Day(date: current, status: Status(limits.status(on: current)))
        singleDay = date != nil
        if singleDay {
            days = [selectedDay]
            return
        }
        days = limits.days.compactMap { day in
            let date = TransitDate(day.date, calendar: calendar)
            if !allMonths, date.year != selected.year || date.month != selected.month { return nil }
            return Day(date: date, status: Status(day.status))
        }
    }

    /// Keep a fixed Monday-first layout in all human-readable formats, including without emoji.
    func display(
        localization: Localization, verbose: Bool = false, emphasize: (String) -> String,
        dayCommand: (TransitDate) -> String? = { _ in nil },
        style: (Status, String) -> String = { _, text in text }
    ) -> String {
        func commandLine(_ day: Day) -> String {
            dayCommand(day.date).map { "\n   " + $0 } ?? ""
        }
        func summary(_ day: Day, label: LocalizationKey) -> String {
            let date = localization.calendarSummaryDate(day.date).map(emphasize) ?? ""
            return "\(localization.text(label)), \(date) · " + style(day.status, localization.text(day.status.label))
                + commandLine(day)
        }
        if singleDay {
            let date = localization.date(selectedDay.date).map(emphasize) ?? ""
            return "\(date) · " + style(selectedDay.status, localization.text(selectedDay.status.label))
                + commandLine(selectedDay) + (today.date == selectedDay.date ? "" : commandLine(today))
        }
        var sections: [String] = []
        if days.isEmpty {
            sections.append(localization.text(.calendarMonthUnavailable))
        } else if verbose {
            let statuses = [Status.runs, .doesNotRun, .informationUnavailable].map {
                style($0, "\($0.marker) \(localization.text($0.label))")
            }.joined(separator: "   ")
            sections.append(statuses + "\n" + localization.text(.calendarBracketLegend))
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: localization.language == .czech ? "cs_CZ" : "en_US")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let months = Dictionary(grouping: days) { $0.date.year * 100 + $0.date.month }
        for key in months.keys.sorted() {
            guard let month = months[key], let date = month.first?.date,
                  let first = TransitDate(year: date.year, month: date.month, day: 1).date(in: calendar)
            else { continue }
            let offset = (calendar.component(.weekday, from: first) + 5) % 7
            var lines = [
                "\(calendar.standaloneMonthSymbols[date.month - 1]) \(date.year)",
                localization.text(.calendarWeekdays),
            ]
            // Reserve five columns per cell. Pad outside the styled text so the digits always line up.
            let emptyCell = "     "
            var cells = Array(repeating: emptyCell, count: offset)
            for day in month {
                while cells.count < offset + day.date.day - 1 { cells.append(emptyCell) }
                let number = String(day.date.day)
                let padding = number.count == 1 ? " " : ""
                let marker = day.status.marker
                if day.date == selectedDay.date {
                    cells.append(padding + style(day.status, emphasize("[\(number)]\(marker)")))
                } else if day.date == today.date {
                    cells.append(padding + style(day.status, "(\(number))\(marker)"))
                } else {
                    cells.append(" " + padding + style(day.status, number + marker) + " ")
                }
            }
            for start in stride(from: 0, to: cells.count, by: 7) {
                var line = cells[start...].prefix(7).joined(separator: " ")
                if line.last == " " { line.removeLast() }
                lines.append(line)
            }
            sections.append(lines.joined(separator: "\n"))
        }
        var summaries = [summary(today, label: .calendarToday)]
        if today.date != selectedDay.date {
            summaries.append(summary(selectedDay, label: .calendarSelectedDay))
        }
        sections.append(summaries.joined(separator: "\n"))
        return sections.joined(separator: "\n\n")
    }
}
