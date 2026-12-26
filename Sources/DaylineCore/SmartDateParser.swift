import Foundation

public struct SmartDateMatch: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case relativeDuration
        case date
        case timeRange
        case timePoint
        case recurrence
    }

    public let range: NSRange // UTF-16 range inside original text
    public let matchedText: String
    public let kind: Kind

    public init(range: NSRange, matchedText: String, kind: Kind) {
        self.range = range
        self.matchedText = matchedText
        self.kind = kind
    }
}

public struct SmartDateParseResult: Equatable, Sendable {
    public let originalText: String
    public let cleanedTitle: String
    public let resolvedDate: String?
    public let startMinute: Int?
    public let endMinute: Int?
    public let recurrence: RecurrenceRule?
    public let matches: [SmartDateMatch]

    public var hasMatch: Bool {
        !matches.isEmpty
    }

    /// Adjacent matches separated by at most 1 space are merged for seamless green highlighting.
    public var highlightRanges: [NSRange] {
        guard !matches.isEmpty else { return [] }
        let sorted = matches.map(\.range).sorted { $0.location < $1.location }
        let ns = originalText as NSString
        var merged: [NSRange] = [sorted[0]]
        for r in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            let lastEnd = last.location + last.length
            if r.location <= lastEnd {
                let newEnd = max(lastEnd, r.location + r.length)
                merged[merged.count - 1] = NSRange(location: last.location, length: newEnd - last.location)
            } else if r.location - lastEnd == 1 {
                let between = ns.substring(with: NSRange(location: lastEnd, length: 1))
                if between == " " || between == "\t" {
                    merged[merged.count - 1] = NSRange(location: last.location, length: r.location + r.length - last.location)
                } else {
                    merged.append(r)
                }
            } else {
                merged.append(r)
            }
        }
        return merged
    }

    public func previewLabel(relativeTo todayString: String) -> String {
        var parts: [String] = []
        if let d = resolvedDate {
            if let diff = DateFormatting.daysBetween(todayString, d) {
                switch diff {
                case 0: parts.append("今天")
                case 1: parts.append("明天")
                case 2: parts.append("后天")
                case -1: parts.append("昨天")
                default: parts.append(DateFormatting.shortDateLabel(from: d))
                }
            } else {
                parts.append(DateFormatting.shortDateLabel(from: d))
            }
        }
        if let s = startMinute {
            if let e = endMinute {
                if e < s {
                    parts.append("\(DateFormatting.formatMinute(s))–次日\(DateFormatting.formatMinute(e))")
                } else {
                    parts.append("\(DateFormatting.formatMinute(s))–\(DateFormatting.formatMinute(e))")
                }
            } else {
                parts.append(DateFormatting.formatMinute(s))
            }
        }
        if let rec = recurrence, rec != .none {
            parts.append(rec.displayName)
        }
        return parts.joined(separator: " ")
    }
}

public enum SmartDateParser {
    private enum PeriodHint {
        case earlyMorning // 凌晨
        case morning      // 早上 / 上午 / 明早 / 今早
        case noon         // 中午
        case afternoon    // 下午
        case evening      // 傍晚 / 晚上 / 今晚 / 明晚
    }

    public static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> SmartDateParseResult {
        let ns = raw as NSString
        let fullLen = ns.length
        guard fullLen > 0 else {
            return SmartDateParseResult(
                originalText: raw,
                cleanedTitle: "",
                resolvedDate: nil,
                startMinute: nil,
                endMinute: nil,
                recurrence: nil,
                matches: []
            )
        }

        let todayStr = DateFormatting.dateString(from: now, calendar: calendar)
        var occupied: [NSRange] = []
        var matches: [SmartDateMatch] = []

        var resolvedDate: String? = nil
        var startMinute: Int? = nil
        var endMinute: Int? = nil
        var recurrence: RecurrenceRule? = nil
        var periodHint: PeriodHint? = nil

        func isFree(_ range: NSRange) -> Bool {
            guard range.location >= 0, range.length > 0, range.location + range.length <= fullLen else { return false }
            let end = range.location + range.length
            for occ in occupied {
                let occEnd = occ.location + occ.length
                if range.location < occEnd && end > occ.location {
                    return false
                }
            }
            return true
        }

        func claim(_ range: NSRange, kind: SmartDateMatch.Kind) {
            occupied.append(range)
            matches.append(SmartDateMatch(range: range, matchedText: ns.substring(with: range), kind: kind))
        }

        func firstMatch(pattern: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> NSTextCheckingResult? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
            let results = regex.matches(in: raw, options: [], range: NSRange(location: 0, length: fullLen))
            return results.first { isFree($0.range) }
        }

        func groupString(_ match: NSTextCheckingResult, _ idx: Int) -> String? {
            guard idx < match.numberOfRanges else { return nil }
            let r = match.range(at: idx)
            guard r.location != NSNotFound, r.length > 0 else { return nil }
            return ns.substring(with: r)
        }

        let numClass = "[零一二两三四五六七八九十百\\d]{1,3}"

        // 1. Relative durations (minutes/hours -> exact date + startMinute with midnight rollover)
        // e.g. `1小时30分钟后`, `1小时30分后`
        if let m = firstMatch(pattern: "(\(numClass))\\s*个?小时\\s*(\(numClass))\\s*分钟?后"),
           let hStr = groupString(m, 1), let h = parseNumber(hStr), h >= 0, h <= 72,
           let minStr = groupString(m, 2), let mins = parseNumber(minStr), mins >= 0, mins < 60 {
            let totalMins = h * 60 + mins
            if let future = calendar.date(byAdding: .minute, value: totalMins, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        }
        // e.g. `一个半小时后`, `1个半小时后`, `半小时后`, `1.5小时后`
        else if let m = firstMatch(pattern: "(\(numClass))\\s*个半小时后"),
                let hStr = groupString(m, 1), let h = parseNumber(hStr), h >= 0, h <= 72 {
            let totalMins = h * 60 + 30
            if let future = calendar.date(byAdding: .minute, value: totalMins, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        } else if let m = firstMatch(pattern: "半个?小时后") {
            if let future = calendar.date(byAdding: .minute, value: 30, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        } else if let m = firstMatch(pattern: "(\\d+(?:\\.\\d+)?)\\s*(?:个?小时|hrs?|hours?|h)后"),
                  let valStr = groupString(m, 1), let hours = Double(valStr), hours > 0, hours <= 168 {
            let totalMins = Int((hours * 60.0).rounded())
            if let future = calendar.date(byAdding: .minute, value: totalMins, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        } else if let m = firstMatch(pattern: "(\(numClass))\\s*个?小时后"),
                  let hStr = groupString(m, 1), let h = parseNumber(hStr), h > 0, h <= 168 {
            if let future = calendar.date(byAdding: .minute, value: h * 60, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        } else if let m = firstMatch(pattern: "(\(numClass))\\s*(?:分钟|分|mins?|minutes?)后"),
                  let mStr = groupString(m, 1), let mins = parseNumber(mStr), mins > 0, mins <= 10080 {
            if let future = calendar.date(byAdding: .minute, value: mins, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        } else if let m = firstMatch(pattern: "\\bin\\s+(\\d+)\\s*(?:mins?|minutes?)\\b"),
                  let mStr = groupString(m, 1), let mins = Int(mStr), mins > 0, mins <= 10080 {
            if let future = calendar.date(byAdding: .minute, value: mins, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        } else if let m = firstMatch(pattern: "\\bin\\s+(\\d+)\\s*(?:hrs?|hours?)\\b"),
                  let hStr = groupString(m, 1), let hrs = Int(hStr), hrs > 0, hrs <= 168 {
            if let future = calendar.date(byAdding: .minute, value: hrs * 60, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                startMinute = DateFormatting.currentMinuteOfDay(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        }

        // Relative days / weeks / months (`27天后`, `三天后`, `两周后`, `in 3 days`)
        if resolvedDate == nil {
            if let m = firstMatch(pattern: "(\(numClass))\\s*(?:天|日)后"),
               let dStr = groupString(m, 1), let days = parseNumber(dStr), days >= 0, days <= 3650 {
                resolvedDate = DateFormatting.addingDays(days, to: todayStr, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            } else if let m = firstMatch(pattern: "(\(numClass))\\s*个?(?:周|星期|礼拜)后"),
                      let wStr = groupString(m, 1), let weeks = parseNumber(wStr), weeks > 0, weeks <= 520 {
                resolvedDate = DateFormatting.addingDays(weeks * 7, to: todayStr, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            } else if let m = firstMatch(pattern: "(\(numClass))\\s*个月后"),
                      let moStr = groupString(m, 1), let months = parseNumber(moStr), months > 0, months <= 120,
                      let future = calendar.date(byAdding: .month, value: months, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            } else if let m = firstMatch(pattern: "(\(numClass))\\s*年后"),
                      let yStr = groupString(m, 1), let years = parseNumber(yStr), years > 0, years <= 100,
                      let future = calendar.date(byAdding: .year, value: years, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            } else if let m = firstMatch(pattern: "\\bin\\s+(\\d+)\\s*days?\\b"),
                      let dStr = groupString(m, 1), let days = Int(dStr), days >= 0, days <= 3650 {
                resolvedDate = DateFormatting.addingDays(days, to: todayStr, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            } else if let m = firstMatch(pattern: "\\bin\\s+(\\d+)\\s*years?\\b"),
                      let yStr = groupString(m, 1), let years = Int(yStr), years > 0, years <= 100,
                      let future = calendar.date(byAdding: .year, value: years, to: now) {
                resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                claim(m.range, kind: .relativeDuration)
            }
        }

        // 2. Explicit dates (`2026-12-30`, `2028年1月12日`, `28年1月12日`, `28年3月`, `明年1月12日`, `12月30日`)
        if resolvedDate == nil {
            let currentYear = calendar.component(.year, from: now)
            if let m = firstMatch(pattern: "\\b(\\d{4})[-/.](\\d{1,2})[-/.](\\d{1,2})\\b"),
               let y = groupString(m, 1).flatMap(Int.init),
               let mo = groupString(m, 2).flatMap(Int.init),
               let d = groupString(m, 3).flatMap(Int.init),
               isValidDate(year: y, month: mo, day: d, calendar: calendar) {
                resolvedDate = String(format: "%04d-%02d-%02d", y, mo, d)
                claim(m.range, kind: .date)
            } else if let m = firstMatch(pattern: "(\\d{2,4})\\s*年\\s*(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*[日号]?"),
                      let rawY = groupString(m, 1).flatMap(Int.init),
                      let y = normalizeYear(rawY),
                      let mo = groupString(m, 2).flatMap(Int.init),
                      let d = groupString(m, 3).flatMap(Int.init),
                      isValidDate(year: y, month: mo, day: d, calendar: calendar) {
                resolvedDate = String(format: "%04d-%02d-%02d", y, mo, d)
                claim(m.range, kind: .date)
            } else if let m = firstMatch(pattern: "(\\d{2,4})\\s*年\\s*(\\d{1,2})\\s*月"),
                      let rawY = groupString(m, 1).flatMap(Int.init),
                      let y = normalizeYear(rawY),
                      let mo = groupString(m, 2).flatMap(Int.init),
                      isValidDate(year: y, month: mo, day: 1, calendar: calendar) {
                resolvedDate = String(format: "%04d-%02d-01", y, mo)
                claim(m.range, kind: .date)
            } else if let m = firstMatch(pattern: "(大后年|后年|明年|今年|去年)\\s*(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*[日号]?"),
                      let yKw = groupString(m, 1),
                      let mo = groupString(m, 2).flatMap(Int.init),
                      let d = groupString(m, 3).flatMap(Int.init) {
                let offset: Int = {
                    switch yKw {
                    case "大后年": return 3
                    case "后年": return 2
                    case "明年": return 1
                    case "去年": return -1
                    default: return 0
                    }
                }()
                let y = currentYear + offset
                if isValidDate(year: y, month: mo, day: d, calendar: calendar) {
                    resolvedDate = String(format: "%04d-%02d-%02d", y, mo, d)
                    claim(m.range, kind: .date)
                }
            } else if let m = firstMatch(pattern: "(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*[日号]?"),
                      let mo = groupString(m, 1).flatMap(Int.init),
                      let d = groupString(m, 2).flatMap(Int.init),
                      mo >= 1, mo <= 12, d >= 1, d <= 31 {
                if isValidDate(year: currentYear, month: mo, day: d, calendar: calendar) {
                    var candidate = String(format: "%04d-%02d-%02d", currentYear, mo, d)
                    if let diff = DateFormatting.daysBetween(todayStr, candidate, calendar: calendar), diff < -60,
                       isValidDate(year: currentYear + 1, month: mo, day: d, calendar: calendar) {
                        candidate = String(format: "%04d-%02d-%02d", currentYear + 1, mo, d)
                    }
                    resolvedDate = candidate
                    claim(m.range, kind: .date)
                }
            } else if let m = firstMatch(pattern: "(大后年|后年|明年)"),
                      let yKw = groupString(m, 1) {
                let offset = (yKw == "大后年") ? 3 : ((yKw == "后年") ? 2 : 1)
                if let future = calendar.date(byAdding: .year, value: offset, to: now) {
                    resolvedDate = DateFormatting.dateString(from: future, calendar: calendar)
                    claim(m.range, kind: .date)
                }
            }
        }

        // 3. Relative day keywords (Chinese & English)
        if resolvedDate == nil {
            let zhDays: [(String, Int, PeriodHint?)] = [
                ("大后天", 3, nil),
                ("后天", 2, nil),
                ("明早", 1, .morning),
                ("明晚", 1, .evening),
                ("明天", 1, nil),
                ("明日", 1, nil),
                ("今早", 0, .morning),
                ("今晚", 0, .evening),
                ("今天", 0, nil),
                ("今日", 0, nil),
                ("昨天", -1, nil)
            ]
            for (kw, offset, hint) in zhDays {
                let r = ns.range(of: kw)
                if r.location != NSNotFound && isFree(r) {
                    resolvedDate = DateFormatting.addingDays(offset, to: todayStr, calendar: calendar)
                    if let hint { periodHint = hint }
                    claim(r, kind: .date)
                    break
                }
            }
        }

        if resolvedDate == nil {
            let enDays: [(String, Int)] = [
                ("\\btomorrow\\b", 1),
                ("\\btmr\\b", 1),
                ("\\btoday\\b", 0),
                ("\\byesterday\\b", -1)
            ]
            for (pat, offset) in enDays {
                if let m = firstMatch(pattern: pat) {
                    resolvedDate = DateFormatting.addingDays(offset, to: todayStr, calendar: calendar)
                    claim(m.range, kind: .date)
                    break
                }
            }
        }

        // 4. Weekdays (Chinese & English)
        if resolvedDate == nil {
            if let m = firstMatch(pattern: "(这|本|下)?(?:周|星期|礼拜)([一二三四五六日天1-7])"),
               let wdStr = groupString(m, 2),
               let targetWeekday = parseChineseWeekday(wdStr) {
                let prefix = groupString(m, 1)
                resolvedDate = resolveWeekday(targetWeekday, prefix: prefix, now: now, calendar: calendar)
                claim(m.range, kind: .date)
            } else if let m = firstMatch(pattern: "\\b(next\\s+)?(monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thur|thu|friday|fri|saturday|sat|sunday|sun)\\b"),
                      let wdStr = groupString(m, 2),
                      let targetWeekday = parseEnglishWeekday(wdStr) {
                let isNext = (groupString(m, 1) != nil)
                resolvedDate = resolveWeekday(targetWeekday, prefix: isNext ? "下" : nil, now: now, calendar: calendar)
                claim(m.range, kind: .date)
            }
        }

        // 5. Recurrence keywords
        let recKeywords: [(String, RecurrenceRule)] = [
            ("工作日", .weekdays),
            ("每天", .daily),
            ("每周", .weekly),
            ("每月", .monthly)
        ]
        for (kw, rule) in recKeywords {
            let r = ns.range(of: kw)
            if r.location != NSNotFound && isFree(r) {
                recurrence = rule
                claim(r, kind: .recurrence)
                break
            }
        }

        // 6. Time ranges & time points (only if not already assigned by relative duration)
        if startMinute == nil {
            let periodPat = "(凌晨|早上|早晨|上午|中午|下午|傍晚|晚上|今晚|明早|明晚)"

            // 6a. 24h numeric range: `14:00-15:30`, `18:30到20:00`
            if let m = firstMatch(pattern: "\\b(\\d{1,2}:\\d{2})\\s*(?:[-–~到至])\\s*(\\d{1,2}:\\d{2})\\b"),
               let sStr = groupString(m, 1), let s = DateFormatting.parseMinute(sStr), s < 1440,
               let eStr = groupString(m, 2), let e = DateFormatting.parseMinute(eStr), e >= 0, e <= 1440, e != s {
                startMinute = s
                endMinute = e
                claim(m.range, kind: .timeRange)
            }
            // 6b. English am/pm range: `2pm-4pm`, `2:15pm to 3:30pm`
            else if let m = firstMatch(pattern: "\\b(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)\\s*(?:[-–~]|to)\\s*(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)\\b"),
                    let h1 = groupString(m, 1).flatMap(Int.init),
                    let ap1 = groupString(m, 3),
                    let s = amPmMinute(hour: h1, minute: groupString(m, 2).flatMap(Int.init) ?? 0, amPm: ap1),
                    let h2 = groupString(m, 4).flatMap(Int.init),
                    let ap2 = groupString(m, 6),
                    let e = amPmMinute(hour: h2, minute: groupString(m, 5).flatMap(Int.init) ?? 0, amPm: ap2),
                    e != s {
                startMinute = s
                endMinute = e
                claim(m.range, kind: .timeRange)
            }
            // 6c. Chinese range: `上午9点到11点`, `下午两点半-四点`
            else if let m = firstMatch(pattern: "\(periodPat)?\\s*(\(numClass))[点时](半|一刻|三刻|\(numClass)分?)?\\s*(?:到|至|[-–~])\\s*\(periodPat)?\\s*(\(numClass))[点时](半|一刻|三刻|\(numClass)分?)?"),
                    let h1Str = groupString(m, 2), let h1Raw = parseNumber(h1Str),
                    let h2Str = groupString(m, 5), let h2Raw = parseNumber(h2Str) {
                let p1 = parsePeriod(groupString(m, 1)) ?? periodHint
                let p2 = parsePeriod(groupString(m, 4)) ?? p1
                let m1 = parseChineseMinutePart(groupString(m, 3))
                let m2 = parseChineseMinutePart(groupString(m, 6))
                if let s = resolveHourMinute(hour: h1Raw, minute: m1, period: p1),
                   let e = resolveHourMinute(hour: h2Raw, minute: m2, period: p2),
                   e != s {
                    startMinute = s
                    endMinute = e
                    claim(m.range, kind: .timeRange)
                    if resolvedDate == nil {
                        if let p1Str = groupString(m, 1), p1Str == "明早" || p1Str == "明晚" {
                            resolvedDate = DateFormatting.addingDays(1, to: todayStr, calendar: calendar)
                        }
                    }
                }
            }
            // 6d. English am/pm point: `2pm`, `2:11pm`, `11:30am`
            else if let m = firstMatch(pattern: "\\b(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)\\b"),
                    let h = groupString(m, 1).flatMap(Int.init),
                    let ap = groupString(m, 3),
                    let s = amPmMinute(hour: h, minute: groupString(m, 2).flatMap(Int.init) ?? 0, amPm: ap) {
                startMinute = s
                endMinute = nil
                claim(m.range, kind: .timePoint)
            }
            // 6e. 24h numeric point: `18:30`, `9:05`
            else if let m = firstMatch(pattern: "\\b(\\d{1,2}):(\\d{2})\\b"),
                    let h = groupString(m, 1).flatMap(Int.init), h >= 0, h < 24,
                    let minVal = groupString(m, 2).flatMap(Int.init), minVal >= 0, minVal < 60 {
                startMinute = h * 60 + minVal
                endMinute = nil
                claim(m.range, kind: .timePoint)
            }
            // 6f. Chinese time point: `下午两点半`, `晚上九点一刻`, `下午2点11分`
            else if let m = firstMatch(pattern: "\(periodPat)?\\s*(\(numClass))[点时](半|一刻|三刻|\(numClass)分?)?"),
                    let hStr = groupString(m, 2), let hRaw = parseNumber(hStr) {
                let pStr = groupString(m, 1)
                let p = parsePeriod(pStr) ?? periodHint
                let minVal = parseChineseMinutePart(groupString(m, 3))
                if let s = resolveHourMinute(hour: hRaw, minute: minVal, period: p) {
                    startMinute = s
                    endMinute = nil
                    claim(m.range, kind: .timePoint)
                    if resolvedDate == nil, let pStr, pStr == "明早" || pStr == "明晚" {
                        resolvedDate = DateFormatting.addingDays(1, to: todayStr, calendar: calendar)
                    }
                }
            }
        }

        // Build cleaned title by stripping matched ranges in reverse UTF-16 order
        let mutable = NSMutableString(string: raw)
        for r in matches.map(\.range).sorted(by: { $0.location > $1.location }) {
            if r.location >= 0 && r.location + r.length <= mutable.length {
                mutable.deleteCharacters(in: r)
            }
        }
        let cleaned = (mutable as String)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")

        return SmartDateParseResult(
            originalText: raw,
            cleanedTitle: cleaned,
            resolvedDate: resolvedDate,
            startMinute: startMinute,
            endMinute: endMinute,
            recurrence: recurrence,
            matches: matches.sorted { $0.range.location < $1.range.location }
        )
    }

    // MARK: - Helpers

    private static func normalizeYear(_ raw: Int) -> Int? {
        if raw >= 1900 && raw <= 2199 {
            return raw
        }
        if raw >= 0 && raw <= 99 {
            return 2000 + raw
        }
        return nil
    }

    private static func isValidDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Bool {
        guard month >= 1 && month <= 12 && day >= 1 && day <= 31 else { return false }
        var c = DateComponents()
        c.year = year
        c.month = month
        c.day = day
        guard let date = calendar.date(from: c) else { return false }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        return back.year == year && back.month == month && back.day == day
    }

    private static func parsePeriod(_ text: String?) -> PeriodHint? {
        guard let text else { return nil }
        switch text {
        case "凌晨": return .earlyMorning
        case "早上", "早晨", "上午", "明早", "今早": return .morning
        case "中午": return .noon
        case "下午": return .afternoon
        case "傍晚", "晚上", "今晚", "明晚": return .evening
        default: return nil
        }
    }

    private static func amPmMinute(hour: Int, minute: Int, amPm: String) -> Int? {
        guard hour >= 1 && hour <= 12 && minute >= 0 && minute < 60 else { return nil }
        let lower = amPm.lowercased()
        let h24: Int
        if lower == "am" {
            h24 = (hour == 12) ? 0 : hour
        } else {
            h24 = (hour == 12) ? 12 : (hour + 12)
        }
        return h24 * 60 + minute
    }

    private static func resolveHourMinute(hour: Int, minute: Int, period: PeriodHint?) -> Int? {
        guard hour >= 0 && hour <= 24 && minute >= 0 && minute < 60 else { return nil }
        var h = hour
        if let period {
            switch period {
            case .earlyMorning:
                if h == 12 { h = 0 }
            case .morning:
                if h == 12 { h = 0 }
            case .noon:
                if h >= 1 && h <= 6 { h += 12 }
            case .afternoon:
                if h >= 1 && h < 12 { h += 12 }
            case .evening:
                if h >= 1 && h < 12 { h += 12 }
            }
        }
        guard h >= 0 && h < 24 else { return nil }
        return h * 60 + minute
    }

    private static func parseChineseMinutePart(_ text: String?) -> Int {
        guard let text, !text.isEmpty else { return 0 }
        if text == "半" { return 30 }
        if text == "一刻" { return 15 }
        if text == "三刻" { return 45 }
        let stripped = text.replacingOccurrences(of: "分", with: "")
        return parseNumber(stripped) ?? 0
    }

    /// Parses Arabic or Chinese numerals (`0...999`), e.g. `"十五"` -> 15, `"二十七"` -> 27, `"两"` -> 2.
    public static func parseNumber(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let direct = Int(trimmed) { return direct }

        let digitMap: [Character: Int] = [
            "零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
        ]
        var total = 0
        var current = 0
        var sawAny = false
        for ch in trimmed {
            if let d = digitMap[ch] {
                current = d
                sawAny = true
            } else if ch == "十" {
                let mult = current == 0 ? 1 : current
                total += mult * 10
                current = 0
                sawAny = true
            } else if ch == "百" {
                let mult = current == 0 ? 1 : current
                total += mult * 100
                current = 0
                sawAny = true
            } else {
                return nil
            }
        }
        guard sawAny else { return nil }
        return total + current
    }

    /// Returns ISO weekday (Monday = 1 ... Sunday = 7).
    private static func parseChineseWeekday(_ text: String) -> Int? {
        switch text {
        case "一", "1": return 1
        case "二", "2": return 2
        case "三", "3": return 3
        case "四", "4": return 4
        case "五", "5": return 5
        case "六", "6": return 6
        case "日", "天", "7": return 7
        default: return nil
        }
    }

    private static func parseEnglishWeekday(_ text: String) -> Int? {
        switch text.lowercased() {
        case "monday", "mon": return 1
        case "tuesday", "tues", "tue": return 2
        case "wednesday", "wed": return 3
        case "thursday", "thur", "thu": return 4
        case "friday", "fri": return 5
        case "saturday", "sat": return 6
        case "sunday", "sun": return 7
        default: return nil
        }
    }

    private static func resolveWeekday(_ targetISO: Int, prefix: String?, now: Date, calendar: Calendar) -> String {
        let calWeekday = calendar.component(.weekday, from: now) // Sun=1, Mon=2 ... Sat=7
        let currentISO = (calWeekday == 1) ? 7 : (calWeekday - 1) // Mon=1 ... Sun=7
        let todayStr = DateFormatting.dateString(from: now, calendar: calendar)

        let delta: Int
        if prefix == "下" {
            delta = (7 - currentISO) + targetISO
        } else if prefix == "本" || prefix == "这" {
            delta = targetISO - currentISO
        } else {
            let diff = targetISO - currentISO
            delta = diff >= 0 ? diff : (diff + 7)
        }
        return DateFormatting.addingDays(delta, to: todayStr, calendar: calendar)
    }
}
