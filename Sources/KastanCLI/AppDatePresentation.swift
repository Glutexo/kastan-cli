import Foundation
import Kastan

/// Formats civil dates for people without changing provider requests, identifiers, or exports.
enum AppDatePresentation {
    private static let providerDatePattern = try! NSRegularExpression(
        pattern: #"(?<![\w/.-])(?:(\d{4})-(\d{2})-(\d{2})|(\d{1,2})\s*\.\s*(\d{1,2}|[IVX]{1,4})\s*\.\s*(\d{4}))(?![\w/-]|\.\d)(?:[ \t]+([\p{L}]+)\.?(?!\p{L}))?"#
    )
    private static let romanMonths = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]
    private static let yearlessRomanDatePattern = try! NSRegularExpression(
        pattern: #"(?<![\w/.-])(\d{1,2})\s*\.\s*([IVX]{1,4})\.(?![\w/-]|\s*\d{4}\b)"#
    )
    private static let historyDatePattern = try! NSRegularExpression(
        pattern: #"^(\d{1,2})\s*\.\s*(\d{1,2})\s*\.\s*([\p{L}]+)\.?$"#
    )

    static func date(_ date: TransitDate, locale: Locale, style: DateFormatter.Style = .full) -> String? {
        guard let value = civilDate(date) else { return nil }
        let formatter = formatter(locale: locale, calendar: civilCalendar)
        formatter.dateStyle = style
        return formatter.string(from: value)
    }

    static func formatter(locale: Locale, calendar: Calendar, timeStyle: DateFormatter.Style = .none) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .full
        formatter.timeStyle = timeStyle
        return formatter
    }

    /// Localizes numeric dates inside provider labels while preserving surrounding words and times.
    static func providerLabel(_ value: String, locale: Locale, inProse: Bool = false) -> String {
        let formatter = formatter(locale: locale, calendar: civilCalendar)
        if inProse { formatter.dateStyle = .long }
        let source = value as NSString
        let regexRange = NSRange(location: 0, length: source.length)
        let result = NSMutableString(string: value)
        for match in providerDatePattern.matches(in: value, range: regexRange).reversed() {
            let isISO = match.range(at: 1).location != NSNotFound
            let groups = isISO ? (day: 3, month: 2, year: 1) : (day: 4, month: 5, year: 6)
            guard let day = Int(source.substring(with: match.range(at: groups.day))),
                  let month = monthNumber(source.substring(with: match.range(at: groups.month))),
                  let year = Int(source.substring(with: match.range(at: groups.year))),
                  let date = civilDate(TransitDate(year: year, month: month, day: day))
            else { continue }

            var replacementRange = match.range
            let suffix = match.range(at: 7)
            if suffix.location != NSNotFound,
               weekdayIndex(source.substring(with: suffix), formatter: formatter) != civilCalendar.component(.weekday, from: date) - 1 {
                let dateEnd = NSMaxRange(match.range(at: isISO ? 3 : 6))
                replacementRange.length = dateEnd - replacementRange.location
            }
            let displayDate = formatter.string(from: date)
            let weekday = formatter.weekdaySymbols[civilCalendar.component(.weekday, from: date) - 1]
            let replacement = inProse ? "\(displayDate) (\(weekday))" : displayDate
            result.replaceCharacters(in: replacementRange, with: replacement)
        }
        return formatYearlessRomanDates(result as String, locale: locale)
    }

    /// IDOS delay history omits the year. Use the weekday supplied by IDOS, even across New Year.
    static func historyLabel(_ value: String, locale: Locale) -> String {
        let source = value as NSString
        guard let match = historyDatePattern.firstMatch(in: value, range: NSRange(location: 0, length: source.length)),
              let day = Int(source.substring(with: match.range(at: 1))),
              let month = Int(source.substring(with: match.range(at: 2))),
              let date = civilDate(TransitDate(year: 2000, month: month, day: day))
        else { return providerLabel(value, locale: locale) }

        let formatter = formatter(locale: locale, calendar: civilCalendar)
        let sourceWeekday = source.substring(with: match.range(at: 3))
        let weekday = weekdayIndex(sourceWeekday, formatter: formatter).map { formatter.weekdaySymbols[$0] }
            ?? sourceWeekday
        formatter.setLocalizedDateFormatFromTemplate("MMMMd")
        let separator = locale.languageCode == "cs" ? " " : ", "
        return weekday + separator + formatter.string(from: date)
    }

    private static func formatYearlessRomanDates(_ value: String, locale: Locale) -> String {
        let source = value as NSString
        let matches = yearlessRomanDatePattern.matches(in: value, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return value }

        let formatter = formatter(locale: locale, calendar: civilCalendar)
        formatter.setLocalizedDateFormatFromTemplate("MMMMd")
        let result = NSMutableString(string: value)
        for match in matches.reversed() {
            guard let day = Int(source.substring(with: match.range(at: 1))),
                  let month = monthNumber(source.substring(with: match.range(at: 2))),
                  let date = civilDate(TransitDate(year: 2000, month: month, day: day))
            else { continue }
            result.replaceCharacters(in: match.range, with: formatter.string(from: date))
        }
        return result as String
    }

    private static func monthNumber(_ value: String) -> Int? {
        Int(value) ?? romanMonths.firstIndex(of: value).map { $0 + 1 }
    }

    private static func weekdayIndex(_ value: String, formatter: DateFormatter) -> Int? {
        let normalized = value.trimmingCharacters(in: .punctuationCharacters).lowercased()
        return [formatter.weekdaySymbols, formatter.shortWeekdaySymbols].lazy.compactMap { symbols in
            symbols?.firstIndex { $0.trimmingCharacters(in: .punctuationCharacters).lowercased() == normalized }
        }.first
    }

    private static var civilCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func civilDate(_ date: TransitDate) -> Date? {
        let calendar = civilCalendar
        guard date.year > 0, let value = date.date(in: calendar), TransitDate(value, calendar: calendar) == date
        else { return nil }
        return value
    }
}
