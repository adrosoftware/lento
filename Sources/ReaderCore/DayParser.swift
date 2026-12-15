// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Reads a day typed into ⌘P ("today", "yesterday", "last Friday", "Dec 3", "3 December",
/// "2026-12-03"). A reader looks back, so a day without a year that hasn't come yet means last year's.
public enum DayParser {
    public static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard s.count >= 3 else { return nil }
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today)! }
        switch s {
        case "today": return today
        case "yesterday": return back(1)
        default: break
        }
        // Weekdays: "friday" and "last friday" both mean the most recent one before today.
        let words = s.split(separator: " ").map(String.init)
        let name = words.count == 2 && words[0] == "last" ? words[1] : words.count == 1 ? words[0] : ""
        if !name.isEmpty {
            let f = DateFormatter(); f.locale = locale
            let names = (f.weekdaySymbols ?? []).map { $0.lowercased() }
            let short = (f.shortWeekdaySymbols ?? []).map { $0.lowercased() }
            if let i = names.firstIndex(of: name) ?? short.firstIndex(of: name) {
                let wd = calendar.component(.weekday, from: today) - 1
                let diff = (wd - i + 7) % 7
                return back(diff == 0 ? 7 : diff)
            }
        }
        // Dates with or without a year.
        let withYear = ["yyyy-MM-dd", "MMM d yyyy", "MMMM d yyyy", "d MMM yyyy", "d MMMM yyyy", "M/d/yyyy"]
        let withoutYear = ["MMM d", "MMMM d", "d MMM", "d MMMM", "M/d"]
        let cleaned = s.replacingOccurrences(of: ",", with: " ").split(separator: " ").joined(separator: " ")
        for (formats, hasYear) in [(withYear, true), (withoutYear, false)] {
            for fmt in formats {
                let f = DateFormatter()
                f.locale = locale; f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = fmt
                f.isLenient = false
                guard let d = f.date(from: cleaned) else { continue }
                if hasYear { return calendar.startOfDay(for: d) }
                var c = calendar.dateComponents([.month, .day], from: d)
                c.year = calendar.component(.year, from: today)
                guard var day = calendar.date(from: c) else { continue }
                if day > today { day = calendar.date(byAdding: .year, value: -1, to: day)! }
                return calendar.startOfDay(for: day)
            }
        }
        return nil
    }
}
