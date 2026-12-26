import Foundation

public enum ItemKind: String, Codable, Sendable, CaseIterable {
    case event
    case task
}

public enum RecurrenceRule: String, Codable, Sendable, CaseIterable {
    case none
    case daily
    case weekdays
    case weekly
    case monthly

    public var displayName: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekdays: return "工作日"
        case .weekly: return "每周"
        case .monthly: return "每月"
        }
    }
}

public enum RecurrenceEngine {
    public static func nextDate(
        after dateString: String,
        rule: RecurrenceRule,
        calendar: Calendar = .current
    ) -> String? {
        guard rule != .none, let base = DateFormatting.date(from: dateString, calendar: calendar) else {
            return nil
        }
        switch rule {
        case .none:
            return nil
        case .daily:
            guard let next = calendar.date(byAdding: .day, value: 1, to: base) else { return nil }
            return DateFormatting.dateString(from: next, calendar: calendar)
        case .weekdays:
            var cursor = base
            for _ in 0..<7 {
                guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { return nil }
                cursor = next
                let wd = calendar.component(.weekday, from: cursor)
                if wd != 1 && wd != 7 {
                    return DateFormatting.dateString(from: cursor, calendar: calendar)
                }
            }
            return nil
        case .weekly:
            guard let next = calendar.date(byAdding: .day, value: 7, to: base) else { return nil }
            return DateFormatting.dateString(from: next, calendar: calendar)
        case .monthly:
            guard let next = calendar.date(byAdding: .month, value: 1, to: base) else { return nil }
            return DateFormatting.dateString(from: next, calendar: calendar)
        }
    }
}

public enum AnniversaryCalendarKind: String, Codable, Sendable, CaseIterable {
    case solar
    case lunar
}

public enum AnniversaryMode: String, Codable, Sendable, CaseIterable {
    case countdown
    case countup
}

public struct AnniversaryItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var notes: String
    public var calendarKind: AnniversaryCalendarKind
    public var mode: AnniversaryMode
    public var year: Int
    public var month: Int
    public var day: Int
    public var isLeapMonth: Bool
    public var repeatsYearly: Bool
    public var colorKey: String
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        calendarKind: AnniversaryCalendarKind = .solar,
        mode: AnniversaryMode = .countdown,
        year: Int = 2027,
        month: Int = 1,
        day: Int = 1,
        isLeapMonth: Bool = false,
        repeatsYearly: Bool = false,
        colorKey: String = "terracotta",
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.calendarKind = calendarKind
        self.mode = mode
        self.year = year
        self.month = month
        self.day = day
        self.isLeapMonth = isLeapMonth
        self.repeatsYearly = repeatsYearly
        self.colorKey = colorKey
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct TaskItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var notes: String
    /// Local calendar date string formatted as `YYYY-MM-DD`, nil if undated.
    public var date: String?
    /// Optional inclusive end date (`YYYY-MM-DD`) for multi-day spanning items.
    public var endDate: String?
    /// Start minute of the day in `0..<1440`.
    public var startMinute: Int?
    /// End minute of the day in `1...1440`. Nil (or equal to startMinute) means a point-in-time event.
    public var endMinute: Int?
    public var isAllDay: Bool
    public var isCompleted: Bool
    public var isImportant: Bool
    public var isUrgent: Bool
    public var colorKey: String
    public var icon: String
    public var kind: ItemKind
    public var recurrence: RecurrenceRule
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        date: String? = nil,
        endDate: String? = nil,
        startMinute: Int? = nil,
        endMinute: Int? = nil,
        isAllDay: Bool = false,
        isCompleted: Bool = false,
        isImportant: Bool = false,
        isUrgent: Bool = false,
        colorKey: String = "terracotta",
        icon: String = "calendar",
        kind: ItemKind = .task,
        recurrence: RecurrenceRule = .none,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.date = date
        self.endDate = endDate
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.isAllDay = isAllDay
        self.isCompleted = isCompleted
        self.isImportant = isImportant
        self.isUrgent = isUrgent
        self.colorKey = colorKey
        self.icon = icon
        self.kind = kind
        self.recurrence = recurrence
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var isMultiDay: Bool {
        guard let start = date, let end = endDate else { return false }
        return end > start
    }

    public func spans(date targetDate: String) -> Bool {
        guard let start = date else { return false }
        if start == targetDate { return true }
        guard let end = endDate, end > start else { return false }
        return targetDate >= start && targetDate <= end
    }

    public func spanDayCount(calendar: Calendar = .current) -> Int {
        guard let start = date, let end = endDate, end > start,
              let diff = DateFormatting.daysBetween(start, end, calendar: calendar) else {
            return 1
        }
        return max(1, diff + 1)
    }

    public var isOvernight: Bool {
        guard !isAllDay, let s = startMinute, let e = endMinute else { return false }
        return s >= 0 && s < 1440 && e >= 0 && e < s
    }

    public var hasTimeRange: Bool {
        guard !isAllDay, let s = startMinute, let e = endMinute else { return false }
        return s >= 0 && s < 1440 && e >= 0 && e <= 1440 && e != s
    }

    public var isPointEvent: Bool {
        guard !isAllDay, let s = startMinute else { return false }
        guard s >= 0 && s < 1440 else { return false }
        return endMinute == nil || endMinute == s
    }

    public var hasScheduledTime: Bool {
        hasTimeRange || isPointEvent
    }

    /// Countdown target minute on the item's date:
    /// For a time range (e.g. 10:00–11:00), counts down to the end time (11:00).
    /// For an overnight range (e.g. 23:00–01:00), targets next day (1440 + 60 = 1500).
    /// For a point event (e.g. 16:30), counts down to that point (16:30).
    public var countdownTargetMinute: Int? {
        if hasTimeRange, let e = endMinute {
            return isOvernight ? (1440 + e) : e
        }
        if isPointEvent { return startMinute }
        return nil
    }

    public var durationMinutes: Int? {
        guard hasTimeRange, let s = startMinute, let e = endMinute else { return nil }
        return e > s ? (e - s) : (1440 - s + e)
    }

    public var timeRangeLabel: String? {
        if hasTimeRange, let s = startMinute, let e = endMinute {
            if isOvernight {
                return "\(DateFormatting.formatMinute(s)) – 次日\(DateFormatting.formatMinute(e))"
            }
            return "\(DateFormatting.formatMinute(s)) – \(DateFormatting.formatMinute(e))"
        }
        if isPointEvent, let s = startMinute {
            return DateFormatting.formatMinute(s)
        }
        return nil
    }

    public var timeDisplayLabel: String? {
        if hasTimeRange, let s = startMinute, let e = endMinute {
            if isOvernight {
                return "\(DateFormatting.formatMinute(s))–次日\(DateFormatting.formatMinute(e))"
            }
            return "\(DateFormatting.formatMinute(s))–\(DateFormatting.formatMinute(e))"
        }
        if isPointEvent, let s = startMinute {
            return DateFormatting.formatMinute(s)
        }
        return nil
    }
}

public struct RoutineBlock: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var startMinute: Int
    public var endMinute: Int
    public var colorKey: String
    public var icon: String
    public var sortOrder: Int

    public init(
        id: UUID = UUID(),
        title: String,
        startMinute: Int,
        endMinute: Int,
        colorKey: String,
        icon: String,
        sortOrder: Int
    ) {
        self.id = id
        self.title = title
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.colorKey = colorKey
        self.icon = icon
        self.sortOrder = sortOrder
    }

    public var isOvernight: Bool {
        endMinute < startMinute
    }

    public var endMinuteNormalized: Int {
        endMinute % 1440
    }

    public var durationMinutes: Int {
        if endMinute > startMinute { return endMinute - startMinute }
        if endMinute < startMinute { return 1440 - startMinute + endMinute }
        return 0
    }

    public func contains(minute: Int) -> Bool {
        let m = ((minute % 1440) + 1440) % 1440
        if endMinute > startMinute {
            return m >= startMinute && m < endMinute
        }
        if endMinute < startMinute {
            return m >= startMinute || m < endMinute
        }
        return false
    }

    public func containsInclusive(minute: Double) -> Bool {
        let m = minute.truncatingRemainder(dividingBy: 1440)
        let norm = m < 0 ? m + 1440 : m
        if endMinute > startMinute {
            return norm >= Double(startMinute) && norm <= Double(endMinute)
        }
        if endMinute < startMinute {
            return norm >= Double(startMinute) || norm <= Double(endMinute)
        }
        return false
    }

    public var timeRangeLabel: String {
        if isOvernight {
            return "\(DateFormatting.formatMinute(startMinute)) – 次日\(DateFormatting.formatMinute(endMinute))"
        }
        return "\(DateFormatting.formatMinute(startMinute)) – \(DateFormatting.formatMinute(endMinute))"
    }
}

public struct RoutinePreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public static let maxPresets = 4

    public var id: UUID
    public var name: String
    public var blocks: [RoutineBlock]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        blocks: [RoutineBlock],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.blocks = blocks
        self.updatedAt = updatedAt
    }
}

public enum DateFormatting {
    private static let calendar = Calendar.current

    public static func dateString(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func date(from string: String, calendar: Calendar = .current) -> Date? {
        let parts = string.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 12
        return calendar.date(from: comps)
    }

    public static func addingDays(_ days: Int, to dateString: String, calendar: Calendar = .current) -> String {
        guard let base = date(from: dateString, calendar: calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: base) else {
            return dateString
        }
        return Self.dateString(from: moved, calendar: calendar)
    }

    public static func daysBetween(_ startDateStr: String, _ endDateStr: String, calendar: Calendar = .current) -> Int? {
        guard let start = date(from: startDateStr, calendar: calendar),
              let end = date(from: endDateStr, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day
    }

    public static func currentMinuteOfDay(from date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    public static func currentFractionalMinute(from date: Date, calendar: Calendar = .current) -> Double {
        let comps = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let h = Double(comps.hour ?? 0)
        let m = Double(comps.minute ?? 0)
        let s = Double(comps.second ?? 0)
        let ns = Double(comps.nanosecond ?? 0)
        return h * 60.0 + m + (s + ns / 1_000_000_000.0) / 60.0
    }

    public static func formatMinute(_ minute: Int) -> String {
        let clamped = max(0, min(1440, minute))
        let h = clamped / 60
        let m = clamped % 60
        return String(format: "%02d:%02d", h, m)
    }

    public static func parseMinute(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              m >= 0, m < 60 else { return nil }
        if h == 24 && m == 0 { return 1440 }
        guard h >= 0 && h < 24 else { return nil }
        return h * 60 + m
    }

    public static func formatDuration(_ minutes: Int) -> String {
        let safe = max(0, minutes)
        let h = safe / 60
        let m = safe % 60
        if h > 0 && m > 0 {
            return "\(h)时 \(m)分"
        } else if h > 0 {
            return "\(h)时"
        } else {
            return "\(m)分"
        }
    }

    /// Calm, anxiety-free countdown string with Chinese units (NO seconds).
    public static func formatCalmCountdown(remainingMinutes: Int) -> String {
        if remainingMinutes <= 0 { return "已结束" }
        if remainingMinutes < 60 {
            return "\(remainingMinutes)分"
        }
        if remainingMinutes < 1440 {
            let h = remainingMinutes / 60
            let m = remainingMinutes % 60
            return m == 0 ? "\(h)时" : "\(h)时 \(m)分"
        }
        let d = remainingMinutes / 1440
        let h = (remainingMinutes % 1440) / 60
        return h > 0 ? "\(d)天 \(h)时" : "\(d)天"
    }

    /// Day-only countdown label for Quadrant view (`今天`, `12天`, `已过3天`).
    public static func quadrantDayCountdown(
        from todayStr: String,
        to dateStr: String,
        calendar: Calendar = .current
    ) -> (text: String, isOverdue: Bool, isToday: Bool)? {
        guard let diff = daysBetween(todayStr, dateStr, calendar: calendar) else { return nil }
        if diff == 0 { return ("今天", false, true) }
        if diff > 0 { return ("\(diff)天", false, false) }
        return ("已过\(abs(diff))天", true, false)
    }

    /// Computes ceiling remaining minutes from `now` to `(dateStr, targetMinute)`.
    public static func remainingMinutes(
        from now: Date,
        toDate dateStr: String,
        targetMinute: Int,
        calendar: Calendar = .current
    ) -> Int? {
        guard let targetDay = date(from: dateStr, calendar: calendar) else { return nil }
        let startOfTargetDay = calendar.startOfDay(for: targetDay)
        guard let targetInstant = calendar.date(byAdding: .minute, value: targetMinute, to: startOfTargetDay) else {
            return nil
        }
        let diffSeconds = targetInstant.timeIntervalSince(now)
        if diffSeconds <= 0 { return 0 }
        return Int(ceil(diffSeconds / 60.0))
    }

    public static func formatClock(_ date: Date, showSeconds: Bool = false) -> String {
        let comps = calendar.dateComponents([.hour, .minute, .second], from: date)
        let h = comps.hour ?? 0
        let m = comps.minute ?? 0
        let s = comps.second ?? 0
        if showSeconds {
            return String(format: "%02d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%02d:%02d", h, m)
        }
    }

    public static func chineseWeekdayShort(for date: Date, calendar: Calendar = .current) -> String {
        let wd = calendar.component(.weekday, from: date)
        switch wd {
        case 1: return "日"
        case 2: return "一"
        case 3: return "二"
        case 4: return "三"
        case 5: return "四"
        case 6: return "五"
        case 7: return "六"
        default: return ""
        }
    }

    public static func chineseWeekdayFull(for date: Date, calendar: Calendar = .current) -> String {
        "星期" + chineseWeekdayShort(for: date, calendar: calendar)
    }

    public static func headerDateLabel(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.month, .day], from: date)
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return "\(m)月\(d)日"
    }

    public static func shortDateLabel(from dateString: String, calendar: Calendar = .current) -> String {
        guard let d = date(from: dateString, calendar: calendar) else { return dateString }
        let comps = calendar.dateComponents([.year, .month, .day], from: d)
        let currentYear = calendar.component(.year, from: Date())
        let y = comps.year ?? currentYear
        let m = comps.month ?? 1
        let day = comps.day ?? 1
        if y != currentYear {
            return "\(y)/\(m)/\(day)"
        }
        return "\(m)月\(day)日"
    }

    public static func monthYearLabel(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return "\(comps.year ?? 2026)年 \(comps.month ?? 1)月"
    }

    public static func dayNumber(for date: Date, calendar: Calendar = .current) -> String {
        "\(calendar.component(.day, from: date))"
    }
}
