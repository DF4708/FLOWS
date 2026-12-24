// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import Foundation

/// Whether a place is open, and until when (owner, 2026-11-14): a red
/// "Closed" carries the time it opens again, or "(Permanently)"; a green
/// "Open" carries the time it closes, or "(Always open)". Nothing here is
/// guessed: a place with no hours on file has no status at all.
struct OpenStatus: Equatable, Sendable {
    enum Until: Equatable, Sendable {
        /// The moment the state flips: closing time when open, opening time
        /// when closed.
        case time(Date)
        /// Open around the clock, every day.
        case always
        /// Closed for good.
        case permanently
        /// The provider said open or closed and gave no times.
        case unknown
    }

    var isOpen: Bool
    var until: Until

    /// "Open" or "Closed".
    var lead: String { isOpen ? "Open" : "Closed" }

    /// The words in brackets after the lead, or nil when no time is known.
    func bracket(now: Date = Date(), calendar: Calendar = .current) -> String? {
        switch until {
        case .always: return "(Always open)"
        case .permanently: return "(Permanently)"
        case .unknown: return nil
        case .time(let date):
            let clock = date.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
            // A time on another day names the day: "opens Mon 6:00 AM".
            let day =
                calendar.isDate(date, inSameDayAs: now)
                ? ""
                : date.formatted(
                    Date.FormatStyle(timeZone: calendar.timeZone).weekday(.abbreviated)) + " "
            return "(\(isOpen ? "closes" : "opens") \(day)\(clock))"
        }
    }

    /// Both parts as one line, for VoiceOver and plain text.
    func words(now: Date = Date(), calendar: Calendar = .current) -> String {
        bracket(now: now, calendar: calendar).map { "\(lead) \($0)" } ?? lead
    }
}

/// The weekly hours rule. Pure: the same periods and the same minute give
/// the same answer on every device.
enum OpenHours {
    static let weekMinutes = 7 * 24 * 60

    /// One stretch of open time. Minutes count from Monday 00:00 in the
    /// place's own clock. `end` is after `start`; a stretch that runs past
    /// Sunday midnight simply ends beyond `weekMinutes`.
    struct Period: Equatable, Sendable {
        var start: Int
        var end: Int
    }

    /// A stretch from a day (0 = Monday), a start and an end in minutes of
    /// that day. An end at or before the start means it closes the next day.
    static func period(mondayDay: Int, startMinute: Int, endMinute: Int) -> Period? {
        guard (0..<7).contains(mondayDay), (0..<1440).contains(startMinute),
            (0...1440).contains(endMinute)
        else { return nil }
        let start = mondayDay * 1440 + startMinute
        var end = mondayDay * 1440 + endMinute
        if end <= start { end += 1440 }
        return Period(start: start, end: end)
    }

    /// "0830" → 510. Nil for anything that is not four digits of a real time.
    static func minutes(hhmm: String) -> Int? {
        let digits = Array(hhmm.utf8)
        guard digits.count == 4, digits.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        let hour = Int(digits[0] - 48) * 10 + Int(digits[1] - 48)
        let minute = Int(digits[2] - 48) * 10 + Int(digits[3] - 48)
        guard hour <= 24, minute < 60, hour * 60 + minute <= 1440 else { return nil }
        return hour * 60 + minute
    }

    /// The minute of the week (0 = Monday 00:00) that `date` is in `calendar`.
    static func minuteOfWeek(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        // Calendar's weekday: 1 = Sunday … 7 = Saturday.
        let mondayDay = ((parts.weekday ?? 2) + 5) % 7
        return mondayDay * 1440 + (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Open or closed at `minute` of the week, and how many minutes until
    /// that flips. Nil minutes with open = true means it never closes. Nil
    /// altogether when there are no periods to read.
    static func state(periods: [Period], minuteOfWeek minute: Int) -> (open: Bool, minutes: Int?)? {
        let valid = periods.filter { $0.end > $0.start && $0.start >= 0 && $0.start < weekMinutes }
        guard !valid.isEmpty else { return nil }
        // Is `at` (a minute of the week) inside a period? A period that
        // runs past the week's end also covers the start of the week.
        func ending(at: Int) -> Int? {
            var best: Int?
            for p in valid {
                for shift in [0, weekMinutes] where at + shift >= p.start && at + shift < p.end {
                    best = max(best ?? 0, p.end - shift - at)
                }
            }
            return best
        }
        if var left = ending(at: minute) {
            // Hours split at midnight (Mon 0-24, Tue 0-24 ...) are one open
            // stretch: follow each period into the one that starts as it ends.
            while left < weekMinutes, let more = ending(at: (minute + left) % weekMinutes) {
                left += more
            }
            return (true, left >= weekMinutes ? nil : left)
        }
        let wait = valid.map { (($0.start - minute) % weekMinutes + weekMinutes) % weekMinutes }.min()
        return (false, wait)
    }

    /// The status from weekly periods read at `now`. `secondsFromGMT` is the
    /// place's own clock when the provider gives one; nil reads the periods
    /// on the device's clock.
    static func status(
        periods: [Period], now: Date = Date(), secondsFromGMT: Int? = nil,
        calendar: Calendar = .current
    ) -> OpenStatus? {
        var placeCalendar = calendar
        if let secondsFromGMT, let zone = TimeZone(secondsFromGMT: secondsFromGMT) {
            placeCalendar.timeZone = zone
        }
        guard
            let found = state(
                periods: periods, minuteOfWeek: minuteOfWeek(now, calendar: placeCalendar))
        else { return nil }
        guard let minutes = found.minutes else {
            return OpenStatus(isOpen: found.open, until: found.open ? .always : .unknown)
        }
        // To the whole minute, so "closes 9:00 PM" is not 9:00:37.
        let floor = (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
        return OpenStatus(
            isOpen: found.open,
            until: .time(Date(timeIntervalSinceReferenceDate: floor + Double(minutes) * 60)))
    }

    /// A place's weekly hours and the clock they are read on (nil = this
    /// device's clock).
    struct Weekly: Equatable, Sendable {
        var periods: [Period]
        var secondsFromGMT: Int?
    }

    /// True only when the place is known to stay closed from `from` to `to`
    /// (a meal's time on the road): closed for good, or its weekly hours
    /// say closed at `from` with no opening before `to`, or it is closed
    /// now and next opens after `to`. Anything not known is false.
    static func closedThrough(
        weekly: Weekly?, status: OpenStatus?, from: Date, to: Date, calendar: Calendar = .current
    ) -> Bool {
        if let status, !status.isOpen, status.until == .permanently { return true }
        guard to >= from else { return false }
        if let weekly {
            var placeCalendar = calendar
            if let seconds = weekly.secondsFromGMT, let zone = TimeZone(secondsFromGMT: seconds) {
                placeCalendar.timeZone = zone
            }
            if let found = state(
                periods: weekly.periods, minuteOfWeek: minuteOfWeek(from, calendar: placeCalendar))
            {
                guard !found.open, let wait = found.minutes else { return false }
                return Double(wait) * 60 > to.timeIntervalSince(from)
            }
        }
        if let status, !status.isOpen, case .time(let opens) = status.until { return opens > to }
        return false
    }

    // MARK: - Reading the two providers

    /// Google Places (New) `regularOpeningHours.periods`: each has an `open`
    /// point and usually a `close` point, with day 0 = Sunday. A lone period
    /// that opens Sunday 00:00 and never closes is "always open".
    static func googlePeriods(_ raw: [[String: Any]]) -> (periods: [Period], always: Bool) {
        func point(_ any: Any?) -> Int? {
            guard let p = any as? [String: Any], let day = p["day"] as? Int,
                (0..<7).contains(day)
            else { return nil }
            let hour = p["hour"] as? Int ?? 0
            let minute = p["minute"] as? Int ?? 0
            guard (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
            return ((day + 6) % 7) * 1440 + hour * 60 + minute
        }
        if raw.count == 1, let only = raw.first, only["close"] == nil,
            let p = only["open"] as? [String: Any], (p["day"] as? Int) == 0,
            (p["hour"] as? Int ?? 0) == 0, (p["minute"] as? Int ?? 0) == 0
        {
            return ([], true)
        }
        var periods: [Period] = []
        for one in raw {
            guard let start = point(one["open"]), var end = point(one["close"]) else { continue }
            if end <= start { end += weekMinutes }
            periods.append(Period(start: start, end: end))
        }
        return (periods, false)
    }

    /// Yelp `business_hours[0].open`: day 0 = Monday, "start" and "end" as
    /// "HHMM"; an end at or before the start closes the next day.
    static func yelpPeriods(_ raw: [[String: Any]]) -> [Period] {
        raw.compactMap { one in
            guard let day = one["day"] as? Int,
                let start = (one["start"] as? String).flatMap(minutes(hhmm:)),
                let end = (one["end"] as? String).flatMap(minutes(hhmm:)), start < 1440
            else { return nil }
            return period(mondayDay: day, startMinute: start, endMinute: end)
        }
    }

    // MARK: - OpenStreetMap, the free source (owner, 2026-11-16)

    private static let osmDayNames = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    /// OpenStreetMap's `opening_hours` tag, the plain weekly forms only:
    /// "24/7", "Mo-Fr 08:00-17:00; Sa 09:00-13:00", "Mo,We 08:00-12:00,13:00-17:00",
    /// "06:00-22:00", "Su off". A later rule replaces the days it names, as
    /// the tag's own rules say. Holiday rules (PH, SH) are left out. Anything
    /// else (months, week numbers, sunrise, "open end", notes) gives nil:
    /// hours FLOWS cannot read are not shown, never guessed.
    static func osmPeriods(_ tag: String) -> [Period]? {
        let text = tag.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.utf8.count <= 200 else { return nil }
        var week: [[(start: Int, end: Int)]] = Array(repeating: [], count: 7)
        if text == "24/7" {
            week = Array(repeating: [(0, 1440)], count: 7)
        } else {
            for rule in text.split(separator: ";") {
                var words = rule.split(separator: " ").map(String.init)
                guard let first = words.first else { continue }
                var days = Array(0..<7)
                let named =
                    first.unicodeScalars.first.map { CharacterSet.letters.contains($0) } ?? false
                    && first != "off" && first != "closed"
                if named {
                    guard let picked = osmDays(first) else { return nil }
                    days = picked
                    words.removeFirst()
                }
                let rest = words.joined()
                var spans: [(start: Int, end: Int)] = []
                if rest == "off" || rest == "closed" {
                    spans = []
                } else if rest.isEmpty {
                    // "Mo-Fr" alone: open all day on those days.
                    guard named else { return nil }
                    spans = [(0, 1440)]
                } else {
                    for span in rest.split(separator: ",", omittingEmptySubsequences: false) {
                        let ends = span.split(separator: "-", omittingEmptySubsequences: false)
                        guard ends.count == 2, let start = osmMinute(ends[0]),
                            let end = osmMinute(ends[1]), start < 1440
                        else { return nil }
                        spans.append((start, end))
                    }
                }
                for day in days { week[day] = spans }
            }
        }
        var periods: [Period] = []
        for (day, spans) in week.enumerated() {
            for span in spans {
                guard let one = period(mondayDay: day, startMinute: span.start, endMinute: span.end)
                else { return nil }
                periods.append(one)
            }
        }
        return periods
    }

    /// "Mo-Fr,Su" → [0, 1, 2, 3, 4, 6]. A holiday part names no weekday. Nil
    /// for anything that is not a day list.
    private static func osmDays(_ selector: String) -> [Int]? {
        var out: [Int] = []
        for part in selector.split(separator: ",", omittingEmptySubsequences: false) {
            if part == "PH" || part == "SH" { continue }
            let ends = part.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            guard let firstName = ends.first, let from = osmDayNames.firstIndex(of: firstName)
            else { return nil }
            if ends.count == 1 {
                out.append(from)
            } else if ends.count == 2, let to = osmDayNames.firstIndex(of: ends[1]) {
                var day = from
                out.append(day)
                while day != to {
                    day = (day + 1) % 7
                    out.append(day)
                }
            } else {
                return nil
            }
        }
        return out
    }

    /// "8:30" or "08:30" → 510; "24:00" → 1440.
    private static func osmMinute(_ text: Substring) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].utf8.count), parts[1].utf8.count == 2,
            parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }),
            let hour = Int(parts[0]), let minute = Int(parts[1]), minute < 60,
            hour * 60 + minute <= 1440
        else { return nil }
        return hour * 60 + minute
    }

    /// Is this the same business by name? Letters and digits only, either
    /// name inside the other ("Shell" and "Shell Gas Station").
    static func sameBusiness(_ a: String, _ b: String) -> Bool {
        func key(_ s: String) -> String {
            String(
                String.UnicodeScalarView(
                    s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
        }
        let x = key(a)
        let y = key(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        if x.count >= 3, y.count >= 3 { return x.contains(y) || y.contains(x) }
        // A two-letter brand ("BP", "76") only matches as a whole word.
        func words(_ s: String) -> [String] {
            s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let short = x.count < 3 ? x : y
        guard short.count == 2 else { return false }
        return words(x.count < 3 ? b : a).contains(short)
    }
}

/// A phone number as a place gives it, and the link that calls it.
enum PhoneNumber {
    /// The digits to dial, with a leading + kept. Nil when there are too few
    /// digits to be a number.
    static func dialable(_ shown: String) -> String? {
        var out = ""
        for scalar in shown.unicodeScalars {
            if scalar == "+", out.isEmpty {
                out.append("+")
            } else if scalar.value >= 48, scalar.value <= 57 {
                out.unicodeScalars.append(scalar)
            }
        }
        let digits = out.hasPrefix("+") ? out.count - 1 : out.count
        return digits >= 7 && digits <= 15 ? out : nil
    }

    /// The number as the lists show it. A United States or Canada number
    /// reads one way, "(608) 274-9662", however the source wrote it; any
    /// other number is shown as it came.
    static func display(_ shown: String) -> String {
        guard let dial = dialable(shown) else { return shown }
        var digits = Array(dial.hasPrefix("+") ? dial.dropFirst() : dial[...])
        if digits.count == 11, digits.first == "1" { digits.removeFirst() } else if dial.hasPrefix("+") { return shown }
        guard digits.count == 10, digits[0] >= "2", digits[3] >= "2" else { return shown }
        return "(\(String(digits[0..<3]))) \(String(digits[3..<6]))-\(String(digits[6..<10]))"
    }

    static func callURL(_ shown: String) -> URL? {
        dialable(shown).flatMap { URL(string: "tel:\($0)") }
    }
}
