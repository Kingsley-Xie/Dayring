import Foundation
import CoreGraphics
import Testing
@testable import DaylineCore

struct DaylineCoreTests {
    @Test func standard24HourClockAngles() {
        // 00:00 at bottom (90°), 06:00 at left (180°), 12:00 at top (270°), 18:00 at right (360°)
        #expect(abs(RingLayoutEngine.angleDegrees(forMinute: 0) - 90) < 0.001)
        #expect(abs(RingLayoutEngine.angleDegrees(forMinute: 360) - 180) < 0.001)
        #expect(abs(RingLayoutEngine.angleDegrees(forMinute: 720) - 270) < 0.001)
        #expect(abs(RingLayoutEngine.angleDegrees(forMinute: 1080) - 360) < 0.001)
        let sleepSpan = RingLayoutEngine.angleDegrees(forMinute: 480) - RingLayoutEngine.angleDegrees(forMinute: 0)
        #expect(abs(sleepSpan - 120) < 0.001)
    }

    @Test func pointEventsAndCalmCountdownRules() {
        let range = TaskItem(title: "评审", date: "2026-12-25", startMinute: 600, endMinute: 660, kind: .event)
        let point = TaskItem(title: "提交周报", date: "2026-12-25", startMinute: 990, endMinute: nil, kind: .event)

        #expect(range.hasTimeRange)
        #expect(!range.isPointEvent)
        #expect(range.hasScheduledTime)
        // Rule: range 10:00–11:00 counts down to end time (11:00 = 660)
        #expect(range.countdownTargetMinute == 660)

        #expect(!point.hasTimeRange)
        #expect(point.isPointEvent)
        #expect(point.hasScheduledTime)
        #expect(point.countdownTargetMinute == 990)
        #expect(point.timeDisplayLabel == "16:30")

        // Calm countdown format uses Chinese units and NO seconds
        #expect(DateFormatting.formatCalmCountdown(remainingMinutes: 0) == "已结束")
        #expect(DateFormatting.formatCalmCountdown(remainingMinutes: 42) == "42分")
        #expect(DateFormatting.formatCalmCountdown(remainingMinutes: 60) == "1时")
        #expect(DateFormatting.formatCalmCountdown(remainingMinutes: 135) == "2时 15分")
        #expect(DateFormatting.formatCalmCountdown(remainingMinutes: 1500) == "1天 1时")

        // Quadrant day-only countdown format
        let qToday = DateFormatting.quadrantDayCountdown(from: "2026-12-25", to: "2026-12-25")
        #expect(qToday?.text == "今天" && qToday?.isToday == true)
        let qFuture = DateFormatting.quadrantDayCountdown(from: "2026-12-25", to: "2027-01-06")
        #expect(qFuture?.text == "12天" && qFuture?.isOverdue == false)
        let qPast = DateFormatting.quadrantDayCountdown(from: "2026-12-25", to: "2026-12-22")
        #expect(qPast?.text == "已过3天" && qPast?.isOverdue == true)
    }

    @Test func overlappingEventsAndPointDotsStackOutward() {
        let e1 = TaskItem(title: "A", date: "2026-12-25", startMinute: 600, endMinute: 690, kind: .event)
        let e2 = TaskItem(title: "B", date: "2026-12-25", startMinute: 630, endMinute: 720, kind: .event)
        let p1 = TaskItem(title: "P", date: "2026-12-25", startMinute: 645, endMinute: nil, kind: .event)
        let e3 = TaskItem(title: "C", date: "2026-12-25", startMinute: 870, endMinute: 960, kind: .event)

        let tracks = RingLayoutEngine.assignTracks(events: [e1, e2, p1, e3], minGapMinutes: 10)
        #expect(tracks.count == 4)
        #expect(tracks.first { $0.item.title == "A" }?.trackIndex == 0)
        #expect(tracks.first { $0.item.title == "B" }?.trackIndex == 1)
        #expect(tracks.first { $0.item.title == "P" }?.trackIndex == 2)
        #expect(tracks.first { $0.item.title == "C" }?.trackIndex == 0)
        #expect(RingLayoutEngine.maxTrackCount(for: tracks) == 3)
    }

    @Test func polarHitTestingSupportsPointDotsAndPrioritizesOuterEvents() {
        let routine = RoutineBlock(title: "下午推进", startMinute: 840, endMinute: 1110, colorKey: "work", icon: "square.grid.2x2", sortOrder: 0)
        let point = TaskItem(title: "周报", date: "2026-12-25", startMinute: 990, endMinute: nil, colorKey: "berry", icon: "paperplane", kind: .event)
        let tracks = RingLayoutEngine.assignTracks(events: [point])

        let center = CGPoint(x: 200, y: 200)
        let baseR: CGFloat = 110
        let baseT: CGFloat = 24
        let eventT: CGFloat = 14
        let track0R = RingLayoutEngine.eventTrackRadius(trackIndex: 0, baseRadius: baseR, baseThickness: baseT, eventThickness: eventT)

        let angle = RingLayoutEngine.angleRadians(forMinute: 990)
        let dotPoint = CGPoint(x: center.x + cos(angle) * track0R, y: center.y + sin(angle) * track0R)
        let dotHit = RingLayoutEngine.hitTest(
            point: dotPoint,
            center: center,
            baseRadius: baseR,
            baseThickness: baseT,
            eventThickness: eventT,
            routines: [routine],
            tracks: tracks
        )
        #expect(dotHit == .event(point, track: 0))

        let basePoint = CGPoint(x: center.x + cos(angle) * baseR, y: center.y + sin(angle) * baseR)
        let baseHit = RingLayoutEngine.hitTest(
            point: basePoint,
            center: center,
            baseRadius: baseR,
            baseThickness: baseT,
            eventThickness: eventT,
            routines: [routine],
            tracks: tracks
        )
        #expect(baseHit == .routine(routine))
    }

    @Test func centerDisplayPriorityRules() {
        let sleep = RoutineBlock(title: "睡眠", startMinute: 0, endMinute: 480, colorKey: "sleep", icon: "moon.stars", sortOrder: 0)
        let focus = RoutineBlock(title: "上午专注", startMinute: 540, endMinute: 720, colorKey: "focus", icon: "laptopcomputer", sortOrder: 1)
        let activeEvent = TaskItem(title: "原型评审", date: "2026-12-25", startMinute: 600, endMinute: 690, colorKey: "terracotta", icon: "sparkles", kind: .event)
        let doneEvent = TaskItem(title: "已完成评审", date: "2026-12-25", startMinute: 600, endMinute: 690, isCompleted: true, colorKey: "emerald", icon: "checkmark", kind: .event)

        let rState = RingLayoutEngine.resolveCenterState(nowMinute: 120, hovered: nil, routines: [sleep, focus], timedEvents: [activeEvent])
        #expect(rState.source == .currentRoutine(sleep))

        let eState = RingLayoutEngine.resolveCenterState(nowMinute: 620, hovered: nil, routines: [sleep, focus], timedEvents: [doneEvent, activeEvent])
        #expect(eState.source == .activeEvent(activeEvent))

        let fallbackState = RingLayoutEngine.resolveCenterState(nowMinute: 620, hovered: nil, routines: [sleep, focus], timedEvents: [doneEvent])
        #expect(fallbackState.source == .currentRoutine(focus))

        let hState = RingLayoutEngine.resolveCenterState(nowMinute: 620, hovered: .routine(sleep), routines: [sleep, focus], timedEvents: [activeEvent])
        #expect(hState.source == .hoveredRoutine(sleep))
    }

    @Test func sqlitePersistenceAndMetaQuadrantTitles() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dayline-test-\(UUID().uuidString)")
        let dbPath = tmpDir.appendingPathComponent("test.sqlite").path
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = try DatabaseStore(path: dbPath)
        #expect(store.currentChangeSeq() == 0)

        try store.seedDefaultsIfEmpty(today: "2026-12-25")
        let seqAfterSeed = store.currentChangeSeq()
        #expect(seqAfterSeed > 0)
        #expect(try store.fetchRoutineBlocks().count == 7)

        try store.setMeta(key: "quadrant_title_q1", value: "紧急任务")
        #expect(store.getMeta(key: "quadrant_title_q1") == "紧急任务")

        let point = TaskItem(title: "交报告", date: "2026-12-25", startMinute: 990, endMinute: nil, colorKey: "berry", kind: .event)
        try store.addItem(point)
        let fetched = try store.fetchItems(forDate: "2026-12-25")
        #expect(fetched.contains { $0.id == point.id && $0.isPointEvent })

        try store.toggleCompleted(id: point.id)
        #expect(try store.resolveItem(idOrPrefix: String(point.id.uuidString.prefix(8))).isCompleted)

        try store.deleteItem(id: point.id)
        #expect(!(try store.fetchItems(forDate: "2026-12-25").contains { $0.id == point.id }))
    }

    @Test func multiDaySpansAndMigrationQuery() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dayline-multiday-\(UUID().uuidString)")
        let dbPath = tmpDir.appendingPathComponent("test.sqlite").path
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = try DatabaseStore(path: dbPath)
        #expect(store.getMeta(key: "schema_version") == "4")

        let trip = TaskItem(
            title: "设计评审周",
            date: "2026-12-25",
            endDate: "2026-12-28",
            colorKey: "cobalt",
            kind: .event
        )
        #expect(trip.isMultiDay)
        #expect(trip.spans(date: "2026-12-25"))
        #expect(trip.spans(date: "2026-12-26"))
        #expect(trip.spans(date: "2026-12-28"))
        #expect(!trip.spans(date: "2026-12-29"))
        #expect(trip.spanDayCount() == 4)
        #expect(DateFormatting.daysBetween("2026-12-25", "2026-12-28") == 3)

        try store.addItem(trip)
        #expect(try store.fetchItems(forDate: "2026-12-25").contains { $0.id == trip.id })
        #expect(try store.fetchItems(forDate: "2026-12-27").contains { $0.id == trip.id })
        #expect(try store.fetchItems(forDate: "2026-12-28").contains { $0.id == trip.id })
        #expect(!(try store.fetchItems(forDate: "2026-12-29").contains { $0.id == trip.id }))
    }

    @Test func anniversarySolarLunarAndCRUD() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let refNow = cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!

        // Solar countdown: 2027-01-01 from 2026-12-25 = 7 days
        let newYear = AnniversaryItem(title: "元旦", calendarKind: .solar, mode: .countdown, year: 2027, month: 1, day: 1, repeatsYearly: true)
        let evalSolar = AnniversaryEngine.evaluate(newYear, relativeTo: refNow, calendar: cal)
        #expect(evalSolar.resolvedGregorianDate == "2027-01-01")
        #expect(evalSolar.dayCount == 7)

        // Solar countup: 2026-12-20 from 2026-12-25 = 5 days elapsed
        let started = AnniversaryItem(title: "Dayline 起航", calendarKind: .solar, mode: .countup, year: 2026, month: 12, day: 20)
        let evalUp = AnniversaryEngine.evaluate(started, relativeTo: refNow, calendar: cal)
        #expect(evalUp.dayCount == 5)
        #expect(evalUp.isPast)

        // Lunar countdown: 正月初一 from 2026-12-25 = 2027-02-06 (43 days)
        let cny = AnniversaryItem(title: "农历新年", calendarKind: .lunar, mode: .countdown, year: 2027, month: 1, day: 1, repeatsYearly: true)
        let evalLunar = AnniversaryEngine.evaluate(cny, relativeTo: refNow, calendar: cal)
        #expect(evalLunar.resolvedGregorianDate == "2027-02-06")
        #expect(evalLunar.dayCount == 43)
        #expect(evalLunar.lunarBadgeText == "农历正月初一")
        #expect(AnniversaryEngine.formatLunarDate(month: 6, day: 15, isLeapMonth: true) == "闰六月十五")

        // Lunar countup resolves by lunar year (1975 年十一月廿四 = 公历 1975-12-26, not 1975-01-06)
        let mom = AnniversaryItem(title: "妈", calendarKind: .lunar, mode: .countup, year: 1975, month: 11, day: 24, repeatsYearly: true)
        let evalMom = AnniversaryEngine.evaluate(mom, relativeTo: refNow, calendar: cal)
        #expect(evalMom.resolvedGregorianDate == "1975-12-26")
        let momStart = cal.date(from: DateComponents(year: 1975, month: 12, day: 26))!
        let expectedDiff = cal.dateComponents([.day], from: cal.startOfDay(for: refNow), to: cal.startOfDay(for: momStart)).day ?? 0
        #expect(evalMom.dayCount == -expectedDiff)

        // Calendar date occurrence matching (solar yearly + lunar yearly)
        let jan1 = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
        let jan2 = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 12))!
        #expect(AnniversaryEngine.occurs(newYear, on: jan1, calendar: cal))
        #expect(!AnniversaryEngine.occurs(newYear, on: jan2, calendar: cal))
        let cnyDate = cal.date(from: DateComponents(year: 2027, month: 2, day: 6, hour: 12))!
        #expect(AnniversaryEngine.occurs(cny, on: cnyDate, calendar: cal))
        #expect(!AnniversaryEngine.occurs(cny, on: jan1, calendar: cal))

        // SQLite CRUD
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dayline-anniv-\(UUID().uuidString)")
        let dbPath = tmpDir.appendingPathComponent("test.sqlite").path
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = try DatabaseStore(path: dbPath)
        try store.seedDefaultAnniversariesIfEmpty()
        #expect(try store.fetchAnniversaries().count == 2)

        try store.addAnniversary(started)
        #expect(try store.fetchAnniversaries().contains { $0.id == started.id })
        try store.deleteAnniversary(id: started.id)
        #expect(!(try store.fetchAnniversaries().contains { $0.id == started.id }))
    }

    @Test func overnightEventsAndCyclicRoutines() {
        let overnight = TaskItem(title: "深夜写作", date: "2026-12-25", startMinute: 1380, endMinute: 60, kind: .event)
        #expect(overnight.isOvernight)
        #expect(overnight.hasTimeRange)
        #expect(overnight.durationMinutes == 120)
        #expect(overnight.countdownTargetMinute == 1500)
        #expect(overnight.timeDisplayLabel == "23:00–次日01:00")

        #expect(RingLayoutEngine.isActive(overnight, at: 1410)) // 23:30
        #expect(RingLayoutEngine.isActive(overnight, at: 30))   // 00:30
        #expect(!RingLayoutEngine.isActive(overnight, at: 120)) // 02:00

        let overlapMorning = TaskItem(title: "收尾", date: "2026-12-25", startMinute: 30, endMinute: 90, kind: .event)
        let tracks = RingLayoutEngine.assignTracks(events: [overnight, overlapMorning])
        #expect(tracks.count == 2)
        #expect(RingLayoutEngine.maxTrackCount(for: tracks) == 2)

        // Cyclic overnight routine block: 23:00–01:00
        let nightRoutine = RoutineBlock(title: "跨零点放松", startMinute: 1380, endMinute: 60, colorKey: "night", icon: "moon", sortOrder: 0)
        #expect(nightRoutine.isOvernight)
        #expect(nightRoutine.durationMinutes == 120)
        #expect(nightRoutine.contains(minute: 1410))
        #expect(nightRoutine.contains(minute: 30))
        #expect(!nightRoutine.contains(minute: 120))
        #expect(nightRoutine.timeRangeLabel == "23:00 – 次日01:00")

        let center = CGPoint(x: 200, y: 200)
        let baseR: CGFloat = 110
        let baseT: CGFloat = 24
        let eventT: CGFloat = 14
        let overnightTrack = tracks.first(where: { $0.item.id == overnight.id })!.trackIndex
        let overnightTrackR = RingLayoutEngine.eventTrackRadius(trackIndex: overnightTrack, baseRadius: baseR, baseThickness: baseT, eventThickness: eventT)
        let rad2330 = RingLayoutEngine.angleRadians(forMinute: 1410)
        let rad0030 = RingLayoutEngine.angleRadians(forMinute: 30)

        let hitEvent2330 = RingLayoutEngine.hitTest(
            point: CGPoint(x: center.x + cos(rad2330) * overnightTrackR, y: center.y + sin(rad2330) * overnightTrackR),
            center: center, baseRadius: baseR, baseThickness: baseT, eventThickness: eventT,
            routines: [nightRoutine], tracks: tracks
        )
        let hitEvent0030 = RingLayoutEngine.hitTest(
            point: CGPoint(x: center.x + cos(rad0030) * overnightTrackR, y: center.y + sin(rad0030) * overnightTrackR),
            center: center, baseRadius: baseR, baseThickness: baseT, eventThickness: eventT,
            routines: [nightRoutine], tracks: tracks
        )
        #expect(hitEvent2330 == .event(overnight, track: overnightTrack))
        #expect(hitEvent0030 == .event(overnight, track: overnightTrack))

        let hitRoutine0030 = RingLayoutEngine.hitTest(
            point: CGPoint(x: center.x + cos(rad0030) * baseR, y: center.y + sin(rad0030) * baseR),
            center: center, baseRadius: baseR, baseThickness: baseT, eventThickness: eventT,
            routines: [nightRoutine], tracks: tracks
        )
        #expect(hitRoutine0030 == .routine(nightRoutine))

        let cs = RingLayoutEngine.resolveCenterState(nowMinute: 30, hovered: nil, routines: [nightRoutine], timedEvents: [])
        #expect(cs.source == .currentRoutine(nightRoutine))
    }

    @Test func recurrenceEngineAndPersistence() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

        #expect(RecurrenceEngine.nextDate(after: "2026-12-25", rule: .none, calendar: cal) == nil)
        #expect(RecurrenceEngine.nextDate(after: "2026-12-25", rule: .daily, calendar: cal) == "2026-12-26")
        // 2026-12-25 is Friday -> next weekday is Monday 2026-12-28
        #expect(RecurrenceEngine.nextDate(after: "2026-12-25", rule: .weekdays, calendar: cal) == "2026-12-28")
        #expect(RecurrenceEngine.nextDate(after: "2026-12-25", rule: .weekly, calendar: cal) == "2027-01-01")
        #expect(RecurrenceEngine.nextDate(after: "2026-12-25", rule: .monthly, calendar: cal) == "2027-01-25")

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dayline-recur-\(UUID().uuidString)")
        let dbPath = tmpDir.appendingPathComponent("test.sqlite").path
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = try DatabaseStore(path: dbPath)

        let item = TaskItem(title: "站会", date: "2026-12-25", startMinute: 600, endMinute: 615, kind: .event, recurrence: .weekdays)
        try store.addItem(item)
        let fetched = try store.fetchItems(forDate: "2026-12-25")
        #expect(fetched.first?.recurrence == .weekdays)
    }

    @Test func smartDateParserMultilingualAndRelativeTime() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        // Reference: Friday 2026-12-25 14:00
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 14, minute: 0))!

        let p1 = SmartDateParser.parse("后天下午两点半 体检", now: ref, calendar: cal)
        #expect(p1.hasMatch)
        #expect(p1.resolvedDate == "2026-12-27")
        #expect(p1.startMinute == 14 * 60 + 30)
        #expect(p1.endMinute == nil)
        #expect(p1.cleanedTitle == "体检")

        let p2 = SmartDateParser.parse("十五分钟后 喝水", now: ref, calendar: cal)
        #expect(p2.hasMatch)
        #expect(p2.resolvedDate == "2026-12-25")
        #expect(p2.startMinute == 14 * 60 + 15)
        #expect(p2.cleanedTitle == "喝水")

        // Midnight rollover check: 23:50 + 15m -> next day 00:05
        let lateRef = cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 23, minute: 50))!
        let pRoll = SmartDateParser.parse("十五分钟后 关灯", now: lateRef, calendar: cal)
        #expect(pRoll.resolvedDate == "2026-12-26")
        #expect(pRoll.startMinute == 5)
        #expect(pRoll.cleanedTitle == "关灯")

        let p3 = SmartDateParser.parse("27天后 交报告", now: ref, calendar: cal)
        #expect(p3.hasMatch)
        #expect(p3.resolvedDate == "2027-01-21")
        #expect(p3.cleanedTitle == "交报告")

        let p4 = SmartDateParser.parse("mon 2pm standup", now: ref, calendar: cal)
        #expect(p4.hasMatch)
        #expect(p4.resolvedDate == "2026-12-28")
        #expect(p4.startMinute == 14 * 60)
        #expect(p4.cleanedTitle == "standup")

        let p5 = SmartDateParser.parse("tue 2:11pm call", now: ref, calendar: cal)
        #expect(p5.hasMatch)
        #expect(p5.resolvedDate == "2026-12-29")
        #expect(p5.startMinute == 14 * 60 + 11)
        #expect(p5.cleanedTitle == "call")

        let p6 = SmartDateParser.parse("周二 18:30 健身", now: ref, calendar: cal)
        #expect(p6.hasMatch)
        #expect(p6.resolvedDate == "2026-12-29")
        #expect(p6.startMinute == 18 * 60 + 30)
        #expect(p6.cleanedTitle == "健身")

        let p7 = SmartDateParser.parse("明天 14:00-15:30 评审", now: ref, calendar: cal)
        #expect(p7.hasMatch)
        #expect(p7.resolvedDate == "2026-12-26")
        #expect(p7.startMinute == 840)
        #expect(p7.endMinute == 930)
        #expect(p7.cleanedTitle == "评审")

        // Year expressions (2-digit, 4-digit, year+month, relative years)
        let py1 = SmartDateParser.parse("28年1月12日 续签护照", now: ref, calendar: cal)
        #expect(py1.hasMatch)
        #expect(py1.resolvedDate == "2028-01-12")
        #expect(py1.cleanedTitle == "续签护照")
        #expect(py1.highlightRanges.count == 1)
        #expect(("28年1月12日 续签护照" as NSString).substring(with: py1.highlightRanges[0]) == "28年1月12日")

        let py2 = SmartDateParser.parse("2028年1月12日 下午两点 签约", now: ref, calendar: cal)
        #expect(py2.hasMatch)
        #expect(py2.resolvedDate == "2028-01-12")
        #expect(py2.startMinute == 840)
        #expect(py2.cleanedTitle == "签约")

        let py3 = SmartDateParser.parse("28年3月 搬家", now: ref, calendar: cal)
        #expect(py3.hasMatch)
        #expect(py3.resolvedDate == "2028-03-01")
        #expect(py3.cleanedTitle == "搬家")

        let py4 = SmartDateParser.parse("明年1月12日 复查", now: ref, calendar: cal)
        #expect(py4.hasMatch)
        #expect(py4.resolvedDate == "2027-01-12")
        #expect(py4.cleanedTitle == "复查")

        let py5 = SmartDateParser.parse("后年 买车", now: ref, calendar: cal)
        #expect(py5.hasMatch)
        #expect(py5.resolvedDate == "2028-12-25")
        #expect(py5.cleanedTitle == "买车")

        let py6 = SmartDateParser.parse("两年后 体检", now: ref, calendar: cal)
        #expect(py6.hasMatch)
        #expect(py6.resolvedDate == "2028-12-25")
        #expect(py6.cleanedTitle == "体检")

        let py7 = SmartDateParser.parse("in 2 years renewal", now: ref, calendar: cal)
        #expect(py7.hasMatch)
        #expect(py7.resolvedDate == "2028-12-25")
        #expect(py7.cleanedTitle == "renewal")

        // Ensure zero false positives on ordinary titles
        for plain in ["88", "monitor", "买3个苹果", "今年目标", "2026年总结", "28岁生日"] {
            let p = SmartDateParser.parse(plain, now: ref, calendar: cal)
            #expect(!p.hasMatch)
            #expect(p.cleanedTitle == plain)
        }
    }

    @Test func routinePresetPersistenceAndMaxLimit() throws {
        #expect(RoutinePreset.maxPresets == 4)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dayline-presets-\(UUID().uuidString)")
        let dbPath = tmpDir.appendingPathComponent("test.sqlite").path
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = try DatabaseStore(path: dbPath)
        let blocks = DatabaseStore.defaultRoutineTemplates()
        let p1 = RoutinePreset(name: "工作日", blocks: blocks)
        let p2 = RoutinePreset(name: "周末", blocks: Array(blocks.prefix(2)))

        let data = try JSONEncoder().encode([p1, p2])
        let json = String(data: data, encoding: .utf8)!
        try store.setMeta(key: "routine_presets_v1", value: json)

        let loaded = store.getMeta(key: "routine_presets_v1")!.data(using: .utf8)!
        let decoded = try JSONDecoder().decode([RoutinePreset].self, from: loaded)
        #expect(decoded.count == 2)
        #expect(decoded[0].name == "工作日")
        #expect(decoded[0].blocks.count == blocks.count)
        #expect(decoded[1].name == "周末")
    }
}
