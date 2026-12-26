import SwiftUI
import DayringCore

enum DraftTimeMode: String, CaseIterable {
    case range = "时段"
    case point = "时间点"
    case none = "待办"
}

enum DatePickerSpanMode: String, CaseIterable {
    case single = "日期"
    case span = "时间段"
}

struct DatePickerSelection: Equatable {
    var startDate: String?
    var endDate: String?
    var timeMode: DraftTimeMode = .none
    var startMinute: Int = 600
    var endMinute: Int = 660
    var recurrence: RecurrenceRule = .none

    var displayLabel: String? {
        guard let s = startDate else { return nil }
        var result = DateFormatting.shortDateLabel(from: s)
        if let e = endDate, e > s {
            result = "\(result) – \(DateFormatting.shortDateLabel(from: e))"
        } else if timeMode == .point {
            result = "\(result) \(DateFormatting.formatMinute(startMinute))"
        } else if timeMode == .range {
            if endMinute < startMinute {
                result = "\(result) \(DateFormatting.formatMinute(startMinute))–次日\(DateFormatting.formatMinute(endMinute))"
            } else {
                result = "\(result) \(DateFormatting.formatMinute(startMinute))–\(DateFormatting.formatMinute(endMinute))"
            }
        }
        if recurrence != .none {
            result += " · \(recurrence.displayName)"
        }
        return result
    }
}

struct DatePickerPopoverView: View {
    @Binding var selection: DatePickerSelection
    let accentColor: Color
    let onClear: () -> Void
    let onConfirm: () -> Void

    @State private var spanMode: DatePickerSpanMode = .single
    @State private var visibleMonth: Date = Date()
    @State private var showTimeEditor: Bool = false
    @State private var showRecurrenceEditor: Bool = false
    @State private var startTimeText: String = "10:00"
    @State private var endTimeText: String = "11:00"

    private let weekdayLabels = ["一", "二", "三", "四", "五", "六", "日"]
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2 // Monday first (`一` to `日`)
        return c
    }()

    var body: some View {
        let todayStr = DateFormatting.dateString(from: Date(), calendar: calendar)
        let info = monthDates(for: visibleMonth)

        VStack(spacing: 12) {
            // Segmented toggle: 日期 / 时间段
            HStack(spacing: 2) {
                ForEach(DatePickerSpanMode.allCases, id: \.self) { m in
                    let selected = (spanMode == m)
                    Button {
                        withAnimation(Motion.snappy) {
                            spanMode = m
                            if m == .single {
                                selection.endDate = nil
                            }
                        }
                    } label: {
                        Text(m.rawValue)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(selected ? Color.white : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2.5)
            .background(Capsule().fill(Palette.recessed))

            // 4 Quick-pick icon buttons (今天 / 明天 / +7天 / 无日期)
            HStack(spacing: 0) {
                quickIconButton(symbol: "sun.max", help: "今天") {
                    applyQuickDate(todayStr)
                }
                quickIconButton(symbol: "sunrise", help: "明天") {
                    applyQuickDate(DateFormatting.addingDays(1, to: todayStr, calendar: calendar))
                }
                quickIconButton(symbol: "calendar.badge.plus", help: "下周 (+7天)") {
                    applyQuickDate(DateFormatting.addingDays(7, to: todayStr, calendar: calendar))
                }
                quickIconButton(symbol: "moon", help: "无日期") {
                    selection.startDate = nil
                    selection.endDate = nil
                }
            }

            // Month navigation header
            HStack {
                Text(DateFormatting.monthYearLabel(for: visibleMonth, calendar: calendar))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                HStack(spacing: 8) {
                    Button { shiftMonth(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(Motion.snappy) { visibleMonth = Date() }
                    } label: {
                        Circle()
                            .strokeBorder(Palette.inkSecondary.opacity(0.65), lineWidth: 1.2)
                            .frame(width: 8, height: 8)
                    }
                    .buttonStyle(.plain)
                    .help("回到本月")

                    Button { shiftMonth(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)

            // Weekday labels
            HStack(spacing: 0) {
                ForEach(weekdayLabels, id: \.self) { label in
                    Text(label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity)
                }
            }

            // Compact calendar grid with subtle lunar day labels
            let rows = info.dates.count / 7
            VStack(spacing: 2) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { col in
                            let date = info.dates[row * 7 + col]
                            let dStr = DateFormatting.dateString(from: date, calendar: calendar)
                            let inMonth = calendar.component(.month, from: date) == info.month
                            let isToday = (dStr == todayStr)
                            let isStart = (selection.startDate == dStr)
                            let isEnd = (selection.endDate == dStr)
                            let isInRange: Bool = {
                                guard let s = selection.startDate, let e = selection.endDate, e > s else { return false }
                                return dStr > s && dStr < e
                            }()

                            Button {
                                handleDayTap(dStr)
                            } label: {
                                VStack(spacing: 1) {
                                    Text(DateFormatting.dayNumber(for: date, calendar: calendar))
                                        .font(.system(size: 12, weight: (isStart || isEnd || isToday) ? .semibold : .regular, design: .monospaced))
                                        .foregroundStyle(
                                            (isStart || isEnd) ? Color.white :
                                            (isToday ? accentColor : (inMonth ? Palette.ink : Palette.inkMuted.opacity(0.45)))
                                        )
                                    Text(AnniversaryEngine.shortLunarDayLabel(for: date))
                                        .font(.system(size: 8))
                                        .foregroundStyle(
                                            (isStart || isEnd) ? Color.white.opacity(0.85) :
                                            (inMonth ? Palette.inkMuted.opacity(0.85) : Palette.inkMuted.opacity(0.35))
                                        )
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 33)
                                .background(
                                    ZStack {
                                        if isInRange {
                                            Rectangle().fill(accentColor.opacity(0.14))
                                        }
                                        if isStart || isEnd {
                                            Circle()
                                                .fill(accentColor)
                                                .frame(width: 30, height: 30)
                                        } else if isToday {
                                            Circle()
                                                .fill(accentColor.opacity(0.12))
                                                .frame(width: 30, height: 30)
                                        }
                                    }
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Rectangle().fill(Palette.hairline).frame(height: 1)

            // Expandable optional time row
            VStack(spacing: 8) {
                Button {
                    withAnimation(Motion.snappy) { showTimeEditor.toggle() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "clock")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.inkSecondary)
                        Text("时间")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Text(timeSummaryText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Palette.inkMuted)
                        Image(systemName: showTimeEditor ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showTimeEditor {
                    HStack(spacing: 6) {
                        HStack(spacing: 2) {
                            ForEach(DraftTimeMode.allCases, id: \.self) { m in
                                let sel = (selection.timeMode == m)
                                Button {
                                    withAnimation(Motion.snappy) { selection.timeMode = m }
                                } label: {
                                    Text(m.rawValue)
                                        .font(.system(size: 10.5, weight: sel ? .semibold : .medium))
                                        .foregroundStyle(sel ? Palette.ink : Palette.inkSecondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(sel ? Color.white : Color.clear))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(Capsule().fill(Palette.recessed))

                        Spacer()

                        if selection.timeMode != .none {
                            TextField("10:00", text: $startTimeText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11, design: .monospaced))
                                .multilineTextAlignment(.center)
                                .frame(width: 44)
                                .padding(.vertical, 3.5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.recessed))
                            if selection.timeMode == .range {
                                Text("–").foregroundStyle(Palette.inkMuted)
                                TextField("11:00", text: $endTimeText)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11, design: .monospaced))
                                    .multilineTextAlignment(.center)
                                    .frame(width: 44)
                                    .padding(.vertical, 3.5)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Palette.recessed))
                            }
                        }
                    }
                }
                // Expandable optional recurrence row
                Button {
                    withAnimation(Motion.snappy) { showRecurrenceEditor.toggle() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "repeat")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.inkSecondary)
                        Text("重复")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Text(selection.recurrence.displayName)
                            .font(.system(size: 11))
                            .foregroundStyle(selection.recurrence == .none ? Palette.inkMuted : accentColor)
                        Image(systemName: showRecurrenceEditor ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showRecurrenceEditor {
                    HStack(spacing: 3) {
                        ForEach(RecurrenceRule.allCases, id: \.self) { rule in
                            let sel = (selection.recurrence == rule)
                            Button {
                                withAnimation(Motion.snappy) { selection.recurrence = rule }
                            } label: {
                                Text(rule.displayName)
                                    .font(.system(size: 10, weight: sel ? .semibold : .medium))
                                    .foregroundStyle(sel ? Palette.ink : Palette.inkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(sel ? Color.white : Color.clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Capsule().fill(Palette.recessed))
                }
            }

            // Bottom action row: 清除 / 确定
            HStack(spacing: 10) {
                Button {
                    selection = DatePickerSelection()
                    onClear()
                } label: {
                    Text("清除")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Palette.recessed)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    commitTimes()
                    onConfirm()
                } label: {
                    Text("确定")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Palette.darkCard)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 274)
        .onAppear {
            if let e = selection.endDate, let s = selection.startDate, e > s {
                spanMode = .span
            }
            if let s = selection.startDate, let d = DateFormatting.date(from: s, calendar: calendar) {
                visibleMonth = d
            }
            startTimeText = DateFormatting.formatMinute(selection.startMinute)
            endTimeText = DateFormatting.formatMinute(selection.endMinute)
        }
    }

    private var timeSummaryText: String {
        switch selection.timeMode {
        case .none: return "无"
        case .point: return startTimeText
        case .range: return "\(startTimeText)–\(endTimeText)"
        }
    }

    private func quickIconButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Palette.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func applyQuickDate(_ dateStr: String) {
        selection.startDate = dateStr
        if spanMode == .single {
            selection.endDate = nil
        }
        if let d = DateFormatting.date(from: dateStr, calendar: calendar) {
            withAnimation(Motion.snappy) { visibleMonth = d }
        }
    }

    private func handleDayTap(_ dStr: String) {
        if spanMode == .single {
            selection.startDate = dStr
            selection.endDate = nil
        } else {
            if let s = selection.startDate, selection.endDate == nil {
                if dStr > s {
                    selection.endDate = dStr
                } else if dStr < s {
                    selection.endDate = s
                    selection.startDate = dStr
                } else {
                    selection.endDate = nil
                }
            } else {
                selection.startDate = dStr
                selection.endDate = nil
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: visibleMonth) {
            withAnimation(Motion.snappy) { visibleMonth = next }
        }
    }

    private func commitTimes() {
        if selection.timeMode != .none, let s = DateFormatting.parseMinute(startTimeText), s < 1440 {
            selection.startMinute = s
            if selection.timeMode == .range, let e = DateFormatting.parseMinute(endTimeText), e >= 0, e <= 1440, e != s {
                selection.endMinute = e
            } else if selection.timeMode == .range {
                selection.endMinute = min(1440, s + 60)
            }
        }
    }

    private func monthDates(for anchor: Date) -> (month: Int, dates: [Date]) {
        let month = calendar.component(.month, from: anchor)
        let comps = calendar.dateComponents([.year, .month], from: anchor)
        guard let first = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: first) else {
            return (month, [])
        }
        let weekday = calendar.component(.weekday, from: first) // 1=Sun, 2=Mon...
        let leading = (weekday + 5) % 7
        let total = (leading + range.count <= 35) ? 35 : 42
        let start = calendar.date(byAdding: .day, value: -leading, to: first) ?? first
        let dates = (0..<total).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return (month, dates)
    }
}
