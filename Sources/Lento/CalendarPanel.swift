// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// A month above the article list. Each day shows how much was published (a dot that fills in);
/// clicking one lists that day's articles. It counts whatever the list is showing: everything, a
/// collection, a feed, a tag or a smart feed.
struct CalendarPanel: View {
    @Environment(AppModel.self) var model
    @Environment(\.theme) var t

    static let monthTitle: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMMM yyyy"); return f }()

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let busiest = max(model.dayCounts.values.max() ?? 1, 1)
        VStack(spacing: t.s(6)) {
            HStack(spacing: Tok.Space.s1) {
                Text(Self.monthTitle.string(from: model.calendarMonth))
                    .font(t.font(Tok.Typo.body, .semibold)).foregroundStyle(t.p.text)
                Spacer()
                if model.calendarDay != today {
                    Button("Today") { model.goToDay(Date()) }
                        .buttonStyle(.plain).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.accent).linkCursor()
                        .padding(.trailing, Tok.Space.s1)
                }
                PlainIconButton(symbol: "chevron.left", help: "Previous month") { model.shiftMonth(-1) }
                PlainIconButton(symbol: "chevron.right", help: "Next month") { model.shiftMonth(1) }
            }
            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                    Text(s).font(t.font(Tok.Typo.tiny, .medium)).foregroundStyle(t.p.textFaint).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: t.s(2)) {
                ForEach(model.calendarGrid, id: \.self) { day in
                    cell(day, count: model.dayCounts[day] ?? 0, busiest: busiest,
                         inMonth: cal.isDate(day, equalTo: model.calendarMonth, toGranularity: .month),
                         isToday: day == today, selected: day == model.calendarDay, future: day > today)
                }
            }
        }
        .padding(.horizontal, t.s(14)).padding(.bottom, Tok.Space.s3)
    }

    var weekdaySymbols: [String] {
        let cal = Calendar.current
        let s = cal.veryShortStandaloneWeekdaySymbols
        let i = cal.firstWeekday - 1
        return Array(s[i...] + s[..<i])
    }

    func cell(_ day: Date, count: Int, busiest: Int, inMonth: Bool, isToday: Bool, selected: Bool, future: Bool) -> some View {
        let n = Calendar.current.component(.day, from: day)
        return Button { model.goToDay(day) } label: {
            VStack(spacing: t.s(2)) {
                Text("\(n)")
                    .font(t.font(Tok.Typo.small, selected || isToday ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(selected ? t.p.onAccent : isToday ? t.p.accent : inMonth && !future ? t.p.text : t.p.textFaint.opacity(0.6))
                // How much was published: from a faint dot to a full one.
                Circle()
                    .fill(selected ? t.p.onAccent : t.p.accent)
                    .opacity(count == 0 ? 0 : 0.3 + 0.7 * Double(count) / Double(busiest))
                    .frame(width: t.s(4), height: t.s(4))
            }
            .frame(maxWidth: .infinity).frame(height: t.s(34))
            .background(selected ? t.p.accent : .clear, in: RoundedRectangle(cornerRadius: t.s(8), style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .help(count == 0 ? "Nothing published" : "\(count) article\(count == 1 ? "" : "s")")
    }
}
