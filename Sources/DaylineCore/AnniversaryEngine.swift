import Foundation

public struct AnniversaryEvaluation: Equatable, Sendable {
    /// Resolved Gregorian date string (`YYYY-MM-DD`).
    public let resolvedGregorianDate: String
    /// Positive for upcoming countdown days remaining or countup days elapsed; 0 if today; negative if non-repeating countdown has passed.
    public let dayCount: Int
    public let isToday: Bool
    public let isPast: Bool
    /// For yearly-repeating countups, optional days until the next annual occurrence.
    public let nextYearlyDaysRemaining: Int?
    /// Human-readable primary date string (e.g. `2027年2月6日`).
    public let displayDateText: String
    /// Optional lunar label (e.g. `农历正月初一`).
    public let lunarBadgeText: String?

    public init(
        resolvedGregorianDate: String,
        dayCount: Int,
        isToday: Bool,
        isPast: Bool,
        nextYearlyDaysRemaining: Int?,
        displayDateText: String,
        lunarBadgeText: String?
    ) {
        self.resolvedGregorianDate = resolvedGregorianDate
        self.dayCount = dayCount
        self.isToday = isToday
        self.isPast = isPast
        self.nextYearlyDaysRemaining = nextYearlyDaysRemaining
        self.displayDateText = displayDateText
        self.lunarBadgeText = lunarBadgeText
    }
}

public enum AnniversaryEngine {
    private static let lunarMonthNames = [
        "", "正月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "冬月", "腊月"
    ]

    private static let lunarDayNames = [
        "", "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    public static func formatLunarDate(month: Int, day: Int, isLeapMonth: Bool) -> String {
        let mIdx = max(1, min(12, month))
        let dIdx = max(1, min(30, day))
        let prefix = isLeapMonth ? "闰" : ""
        return "\(prefix)\(lunarMonthNames[mIdx])\(lunarDayNames[dIdx])"
    }

    public static func shortLunarDayLabel(for date: Date, timeZone: TimeZone = .current) -> String {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = timeZone
        let comps = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        if d == 1 {
            let prefix = (comps.isLeapMonth == true) ? "闰" : ""
            return "\(prefix)\(lunarMonthNames[max(1, min(12, m))])"
        }
        return lunarDayNames[max(1, min(30, d))]
    }

    /// Returns a brief festival label when applicable, otherwise the short lunar day label.
    public static func calendarDaySubLabel(for date: Date, timeZone: TimeZone = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        let gc = gregorian.dateComponents([.month, .day], from: date)
        switch (gc.month ?? 0, gc.day ?? 0) {
        case (1, 1): return "元旦"
        case (2, 14): return "情人节"
        case (5, 1): return "劳动节"
        case (6, 1): return "儿童节"
        case (10, 1): return "国庆节"
        case (12, 24): return "平安夜"
        case (12, 25): return "圣诞节"
        default: break
        }
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = timeZone
        let lc = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
        if lc.isLeapMonth != true {
            switch (lc.month ?? 0, lc.day ?? 0) {
            case (1, 1): return "春节"
            case (1, 15): return "元宵"
            case (5, 5): return "端午"
            case (7, 7): return "七夕"
            case (8, 15): return "中秋"
            case (9, 9): return "重阳"
            default: break
            }
            if let tomorrow = gregorian.date(byAdding: .day, value: 1, to: date) {
                let tc = chinese.dateComponents([.month, .day, .isLeapMonth], from: tomorrow)
                if tc.month == 1 && tc.day == 1 && tc.isLeapMonth != true {
                    return "除夕"
                }
            }
        }
        return shortLunarDayLabel(for: date, timeZone: timeZone)
    }

    public static func lunarComponents(for date: Date, timeZone: TimeZone = .current) -> (month: Int, day: Int, isLeapMonth: Bool) {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = timeZone
        let c = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
        return (c.month ?? 1, c.day ?? 1, c.isLeapMonth ?? false)
    }

    public static func occurs(_ item: AnniversaryItem, on date: Date, calendar: Calendar = .current) -> Bool {
        let gregorian = makeGregorian(from: calendar)
        if item.calendarKind == .solar {
            let gc = gregorian.dateComponents([.year, .month, .day], from: date)
            let y = gc.year ?? 0
            let m = gc.month ?? 0
            let d = gc.day ?? 0
            if item.repeatsYearly {
                if item.month == 2 && item.day == 29 {
                    let isLeapYear = (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0)
                    return isLeapYear ? (m == 2 && d == 29) : (m == 2 && d == 28)
                }
                return m == item.month && d == item.day
            }
            return y == item.year && m == item.month && d == item.day
        } else {
            if item.repeatsYearly {
                let lc = lunarComponents(for: date, timeZone: calendar.timeZone)
                return lc.month == item.month && lc.day == item.day && lc.isLeapMonth == item.isLeapMonth
            }
            let targetStr = DateFormatting.dateString(from: date, calendar: gregorian)
            return evaluate(item, relativeTo: date, calendar: calendar).resolvedGregorianDate == targetStr
        }
    }

    public static func evaluate(
        _ item: AnniversaryItem,
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> AnniversaryEvaluation {
        let gregorian = makeGregorian(from: calendar)
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = calendar.timeZone
        let todayStart = gregorian.startOfDay(for: now)

        switch item.calendarKind {
        case .solar:
            return evaluateSolar(item, todayStart: todayStart, gregorian: gregorian, chinese: chinese)
        case .lunar:
            return evaluateLunar(item, todayStart: todayStart, gregorian: gregorian, chinese: chinese)
        }
    }

    private static func evaluateSolar(
        _ item: AnniversaryItem,
        todayStart: Date,
        gregorian: Calendar,
        chinese: Calendar
    ) -> AnniversaryEvaluation {
        let todayYear = gregorian.component(.year, from: todayStart)
        let resolvedDate: Date

        if item.mode == .countdown && item.repeatsYearly {
            let thisYear = clampedSolarDate(year: todayYear, month: item.month, day: item.day, calendar: gregorian)
            if thisYear >= todayStart {
                resolvedDate = thisYear
            } else {
                resolvedDate = clampedSolarDate(year: todayYear + 1, month: item.month, day: item.day, calendar: gregorian)
            }
        } else {
            resolvedDate = clampedSolarDate(year: item.year, month: item.month, day: item.day, calendar: gregorian)
        }

        let diffDays = gregorian.dateComponents([.day], from: todayStart, to: resolvedDate).day ?? 0
        let lunarInfo = chinese.dateComponents([.month, .day, .isLeapMonth], from: resolvedDate)
        let lunarText = "农历\(formatLunarDate(month: lunarInfo.month ?? 1, day: lunarInfo.day ?? 1, isLeapMonth: lunarInfo.isLeapMonth ?? false))"

        let displayDate = formatSolarDate(resolvedDate, calendar: gregorian)
        let resolvedStr = DateFormatting.dateString(from: resolvedDate, calendar: gregorian)

        if item.mode == .countup {
            let elapsed = -diffDays
            var nextRem: Int? = nil
            if item.repeatsYearly {
                let thisY = clampedSolarDate(year: todayYear, month: item.month, day: item.day, calendar: gregorian)
                let nextTarget = thisY >= todayStart ? thisY : clampedSolarDate(year: todayYear + 1, month: item.month, day: item.day, calendar: gregorian)
                nextRem = gregorian.dateComponents([.day], from: todayStart, to: nextTarget).day
            }
            return AnniversaryEvaluation(
                resolvedGregorianDate: resolvedStr,
                dayCount: elapsed,
                isToday: elapsed == 0,
                isPast: elapsed > 0,
                nextYearlyDaysRemaining: nextRem,
                displayDateText: displayDate,
                lunarBadgeText: lunarText
            )
        } else {
            return AnniversaryEvaluation(
                resolvedGregorianDate: resolvedStr,
                dayCount: diffDays,
                isToday: diffDays == 0,
                isPast: diffDays < 0,
                nextYearlyDaysRemaining: nil,
                displayDateText: displayDate,
                lunarBadgeText: lunarText
            )
        }
    }

    private static func evaluateLunar(
        _ item: AnniversaryItem,
        todayStart: Date,
        gregorian: Calendar,
        chinese: Calendar
    ) -> AnniversaryEvaluation {
        let lunarText = "农历\(formatLunarDate(month: item.month, day: item.day, isLeapMonth: item.isLeapMonth))"
        let resolvedDate: Date

        if item.mode == .countdown && item.repeatsYearly {
            resolvedDate = nextLunarOccurrence(
                from: todayStart,
                month: item.month,
                day: item.day,
                isLeapMonth: item.isLeapMonth,
                gregorian: gregorian,
                chinese: chinese
            ) ?? todayStart
        } else {
            resolvedDate = resolveLunarDate(
                lunarYear: item.year,
                month: item.month,
                day: item.day,
                isLeapMonth: item.isLeapMonth,
                gregorian: gregorian,
                chinese: chinese
            ) ?? todayStart
        }

        let diffDays = gregorian.dateComponents([.day], from: todayStart, to: resolvedDate).day ?? 0
        let displayDate = formatSolarDate(resolvedDate, calendar: gregorian)
        let resolvedStr = DateFormatting.dateString(from: resolvedDate, calendar: gregorian)

        if item.mode == .countup {
            let elapsed = -diffDays
            var nextRem: Int? = nil
            if item.repeatsYearly,
               let nextTarget = nextLunarOccurrence(
                   from: todayStart,
                   month: item.month,
                   day: item.day,
                   isLeapMonth: item.isLeapMonth,
                   gregorian: gregorian,
                   chinese: chinese
               ) {
                nextRem = gregorian.dateComponents([.day], from: todayStart, to: nextTarget).day
            }
            return AnniversaryEvaluation(
                resolvedGregorianDate: resolvedStr,
                dayCount: elapsed,
                isToday: elapsed == 0,
                isPast: elapsed > 0,
                nextYearlyDaysRemaining: nextRem,
                displayDateText: displayDate,
                lunarBadgeText: lunarText
            )
        } else {
            return AnniversaryEvaluation(
                resolvedGregorianDate: resolvedStr,
                dayCount: diffDays,
                isToday: diffDays == 0,
                isPast: diffDays < 0,
                nextYearlyDaysRemaining: nil,
                displayDateText: displayDate,
                lunarBadgeText: lunarText
            )
        }
    }

    /// Scans forward up to 400 days from `startDay` to find the earliest matching lunar date.
    /// If `isLeapMonth` is requested but absent in that year, falls back cleanly to the regular month.
    /// If `day == 30` in a 29-day lunar month, falls back cleanly to day 29.
    private static func nextLunarOccurrence(
        from startDay: Date,
        month: Int,
        day: Int,
        isLeapMonth: Bool,
        gregorian: Calendar,
        chinese: Calendar
    ) -> Date? {
        let clampedMonth = max(1, min(12, month))
        let clampedDay = max(1, min(30, day))

        // Pass 1: exact match (including leap month)
        for offset in 0..<400 {
            guard let cand = gregorian.date(byAdding: .day, value: offset, to: startDay) else { continue }
            let lc = chinese.dateComponents([.month, .day, .isLeapMonth], from: cand)
            if lc.month == clampedMonth && lc.day == clampedDay && (lc.isLeapMonth ?? false) == isLeapMonth {
                return gregorian.startOfDay(for: cand)
            }
        }
        // Pass 2: fallback for leap month absent in current cycle or 30th day of a 29-day month
        for offset in 0..<400 {
            guard let cand = gregorian.date(byAdding: .day, value: offset, to: startDay) else { continue }
            let lc = chinese.dateComponents([.month, .day, .isLeapMonth], from: cand)
            let dayMatch = (lc.day == clampedDay) || (clampedDay == 30 && lc.day == 29)
            if lc.month == clampedMonth && dayMatch {
                return gregorian.startOfDay(for: cand)
            }
        }
        return nil
    }

    /// Resolves a lunar date inside the Gregorian year window `[gregorianYear-01-01 ... (gregorianYear+1)-03-01]`.
    private static func resolveLunarDate(
        lunarYear: Int,
        month: Int,
        day: Int,
        isLeapMonth: Bool,
        gregorian: Calendar,
        chinese: Calendar
    ) -> Date? {
        let clampedMonth = max(1, min(12, month))
        let clampedDay = max(1, min(30, day))

        // 找到该农历年的正月初一（落在公历 lunarYear 年 1–2 月）
        var jan1Comps = DateComponents()
        jan1Comps.year = lunarYear
        jan1Comps.month = 1
        jan1Comps.day = 1
        guard let jan1 = gregorian.date(from: jan1Comps) else { return nil }
        var lunarYearStart: Date?
        var targetCycleYear: Int?
        for offset in 0..<45 {
            guard let cand = gregorian.date(byAdding: .day, value: offset, to: jan1) else { continue }
            let lc = chinese.dateComponents([.era, .year, .month, .day, .isLeapMonth], from: cand)
            if lc.month == 1 && lc.day == 1 && (lc.isLeapMonth ?? false) == false {
                lunarYearStart = gregorian.startOfDay(for: cand)
                targetCycleYear = (lc.era ?? 0) * 100 + (lc.year ?? 0)
                break
            }
        }
        guard let windowStart = lunarYearStart, let target = targetCycleYear else { return nil }

        // Exact pass across one lunar year
        for offset in 0..<400 {
            guard let cand = gregorian.date(byAdding: .day, value: offset, to: windowStart) else { continue }
            let lc = chinese.dateComponents([.era, .year, .month, .day, .isLeapMonth], from: cand)
            let cycleYear = (lc.era ?? 0) * 100 + (lc.year ?? 0)
            if cycleYear == target && lc.month == clampedMonth && lc.day == clampedDay && (lc.isLeapMonth ?? false) == isLeapMonth {
                return gregorian.startOfDay(for: cand)
            }
        }
        // Fallback pass for non-existent leap month or 30th of a short month
        for offset in 0..<400 {
            guard let cand = gregorian.date(byAdding: .day, value: offset, to: windowStart) else { continue }
            let lc = chinese.dateComponents([.era, .year, .month, .day, .isLeapMonth], from: cand)
            let cycleYear = (lc.era ?? 0) * 100 + (lc.year ?? 0)
            let dayMatch = (lc.day == clampedDay) || (clampedDay == 30 && lc.day == 29)
            if cycleYear == target && lc.month == clampedMonth && dayMatch {
                return gregorian.startOfDay(for: cand)
            }
        }
        return nil
    }

    private static func clampedSolarDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date {
        let clampedMonth = max(1, min(12, month))
        var comps = DateComponents()
        comps.year = year
        comps.month = clampedMonth
        comps.day = 1
        let firstOfMonth = calendar.date(from: comps) ?? Date()
        let maxDay = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 28
        comps.day = max(1, min(maxDay, day))
        return calendar.startOfDay(for: calendar.date(from: comps) ?? firstOfMonth)
    }

    private static func formatSolarDate(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 2026)年\(c.month ?? 1)月\(c.day ?? 1)日"
    }

    private static func makeGregorian(from calendar: Calendar) -> Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        return g
    }
}
