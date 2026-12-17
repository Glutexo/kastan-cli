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
    let days: [Day]

    init(service: TransitServiceDetail, limits: TransitServiceDateLimits, date: TransitDate?) {
        serviceID = service.id
        name = service.name
        timetable = service.timetable
        if let date {
            days = [Day(date: date, status: Status(limits.status(on: date)))]
        } else {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = limits.timeZone ?? .current
            days = limits.days.map {
                Day(date: TransitDate($0.date, calendar: calendar), status: Status($0.status))
            }
        }
    }

    /// Keep a fixed Monday-first layout in all human-readable formats, including without emoji.
    func display(
        localization: Localization, style: (Status, String) -> String = { _, text in text }
    ) -> String {
        if days.count == 1, let day = days.first, let date = localization.date(day.date) {
            return "\(date) · " + style(day.status, localization.text(day.status.label))
        }
        let legend = [Status.runs, .doesNotRun, .informationUnavailable].map {
            style($0, "\($0.marker) \(localization.text($0.label))")
        }.joined(separator: "   ")
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: localization.language == .czech ? "cs_CZ" : "en_US")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let months = Dictionary(grouping: days) { $0.date.year * 100 + $0.date.month }
        var sections = [legend]
        for key in months.keys.sorted() {
            guard let month = months[key], let date = month.first?.date,
                  let first = TransitDate(year: date.year, month: date.month, day: 1).date(in: calendar)
            else { continue }
            let offset = (calendar.component(.weekday, from: first) + 5) % 7
            var lines = [
                "\(calendar.standaloneMonthSymbols[date.month - 1]) \(date.year)",
                localization.text(.calendarWeekdays),
            ]
            var cells = Array(repeating: "   ", count: offset)
            for day in month {
                while cells.count < offset + day.date.day - 1 { cells.append("   ") }
                let cell = String(format: "%2d", day.date.day) + day.status.marker
                cells.append(style(day.status, cell))
            }
            for start in stride(from: 0, to: cells.count, by: 7) {
                lines.append(cells[start...].prefix(7).joined(separator: " "))
            }
            sections.append(lines.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}
