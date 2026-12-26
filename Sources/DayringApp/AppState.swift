import SwiftUI
import AppKit
import Combine
import UserNotifications
import ServiceManagement
@preconcurrency import DayringCore

enum NavTab: String, CaseIterable, Identifiable {
    case today
    case calendar
    case quadrant
    case anniversary
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今日"
        case .calendar: return "日历"
        case .quadrant: return "四象限"
        case .anniversary: return "纪念日"
        case .settings: return "设置"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "clock"
        case .calendar: return "calendar"
        case .quadrant: return "square.grid.2x2"
        case .anniversary: return "star"
        case .settings: return "gearshape"
        }
    }

    static let primaryTabs: [NavTab] = [.today, .calendar, .quadrant, .anniversary]
}

enum ClockDisplayMode: String, CaseIterable {
    case clock = "时间"
    case countdown = "倒计时"
}

enum TodayScope: String, CaseIterable {
    case today = "今日"
    case week = "七日"
}

enum QuadrantDateMode: String, CaseIterable {
    case date = "日期"
    case countdown = "倒计时"
}

enum QuadrantKind: String, CaseIterable, Identifiable {
    case q1
    case q2
    case q3
    case q4

    var id: String { rawValue }

    var roman: String {
        switch self {
        case .q1: return "I"
        case .q2: return "II"
        case .q3: return "III"
        case .q4: return "IV"
        }
    }

    var defaultTitle: String {
        switch self {
        case .q1: return "重要且紧急"
        case .q2: return "重要不紧急"
        case .q3: return "不重要但紧急"
        case .q4: return "不重要不紧急"
        }
    }

    var isImportant: Bool {
        self == .q1 || self == .q2
    }

    var isUrgent: Bool {
        self == .q1 || self == .q3
    }

    var accentColor: Color {
        switch self {
        case .q1: return Palette.accentWarm
        case .q2: return Color(hex: 0xD88C2C)
        case .q3: return Color(hex: 0x3B6FBE)
        case .q4: return Color(hex: 0x338867)
        }
    }

    var metaKey: String {
        "quadrant_title_\(rawValue)"
    }

    static func classify(_ item: TaskItem) -> QuadrantKind {
        switch (item.isImportant, item.isUrgent) {
        case (true, true): return .q1
        case (true, false): return .q2
        case (false, true): return .q3
        case (false, false): return .q4
        }
    }
}

@MainActor
final class NotificationService {
    static var isBundleAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static func authorizationSummary() async -> String {
        guard isBundleAvailable else {
            return "当前为裸可执行文件，请在 Dayring.app 包内测试系统通知。"
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized: return "已授权"
        case .provisional: return "临时授权"
        case .denied: return "已拒绝（可在系统设置中开启）"
        case .notDetermined: return "尚未请求权限"
        @unknown default: return "未知状态"
        }
    }

    static func requestAuthorization() async -> Bool {
        guard isBundleAvailable else { return false }
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func syncUpcomingReminders(
        items: [TaskItem],
        enabled: Bool,
        leadMinutes: Int,
        now: Date = Date()
    ) async -> Int {
        guard isBundleAvailable else { return 0 }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let oldIDs = pending.map(\.identifier).filter { $0.hasPrefix("dayring.item.") || $0.hasPrefix("dayline.item.") }
        if !oldIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIDs)
        }
        guard enabled else { return 0 }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return 0
        }

        let cal = Calendar.current
        let minFire = now.addingTimeInterval(2)
        let maxFire = now.addingTimeInterval(14 * 86400)

        let candidates: [(item: TaskItem, fireDate: Date)] = items.compactMap { item in
            guard !item.isCompleted, !item.isAllDay,
                  let dateStr = item.date,
                  let startMin = item.startMinute,
                  let day = DateFormatting.date(from: dateStr, calendar: cal) else {
                return nil
            }
            let dayStart = cal.startOfDay(for: day)
            guard let eventStart = cal.date(byAdding: .minute, value: startMin, to: dayStart) else { return nil }
            let fireDate = eventStart.addingTimeInterval(-Double(max(0, leadMinutes)) * 60.0)
            guard fireDate > minFire && fireDate <= maxFire else { return nil }
            return (item, fireDate)
        }
        .sorted { $0.fireDate < $1.fireDate }
        .prefix(48)
        .map { $0 }

        var scheduled = 0
        for (item, fireDate) in candidates {
            let content = UNMutableNotificationContent()
            content.title = item.title
            if let timeLabel = item.timeDisplayLabel {
                content.subtitle = timeLabel
            }
            content.body = leadMinutes > 0 ? "还有 \(leadMinutes) 分钟开始" : "现在开始"
            content.sound = .default

            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(
                identifier: "dayring.item.\(item.id.uuidString)",
                content: content,
                trigger: trigger
            )
            do {
                try await center.add(req)
                scheduled += 1
            } catch {
                // Ignore individual notification scheduling failures
            }
        }
        return scheduled
    }

    static func requestAndScheduleTest(delaySeconds: TimeInterval = 10) async -> String {
        guard isBundleAvailable else {
            return "当前不在 .app 包内，已跳过 UNUserNotificationCenter 调用。"
        }
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            guard granted else {
                return "通知权限未授予，请前往「系统设置 → 通知 → Dayring」开启。"
            }
            let content = UNMutableNotificationContent()
            content.title = "Dayring 通知验证"
            content.body = "这是提前 \(Int(delaySeconds)) 秒排程的本地通知（退出应用后也应正常送达）。"
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delaySeconds, repeats: false)
            let req = UNNotificationRequest(identifier: "dayring.m1.probe.\(Int(Date().timeIntervalSince1970))", content: content, trigger: trigger)
            try await center.add(req)
            return "已排程 \(Int(delaySeconds)) 秒后的测试通知，可按 ⌘Q 退出验证。"
        } catch {
            return "通知排程失败：\(error.localizedDescription)"
        }
    }
}

@MainActor
final class SpaceMotionState: ObservableObject {
    @Published var angleRadians: Double = 0.0
    @Published var angularVelocity: Double = 0.0
}

@MainActor
final class EarthTransitionState: ObservableObject {
    /// Continuous linear master timeline: `0.0` = Clock mode, `1.0` = Earth mode.
    @Published private(set) var progress: Double = 0.0
    @Published private(set) var isTransitioning: Bool = false
    @Published var ringCenterInRoot: CGPoint? = nil

    private var startTime: TimeInterval = 0
    private var duration: TimeInterval = 1.32
    private var startProgress: Double = 0.0
    private var targetProgress: Double = 0.0
    private nonisolated(unsafe) var frameTimer: Timer? = nil

    private static func norm(_ start: Double, _ end: Double, _ p: Double) -> Double {
        guard end > start else { return p >= end ? 1.0 : 0.0 }
        return max(0.0, min(1.0, (p - start) / (end - start)))
    }

    private static func easeInOutCubic(_ t: Double) -> Double {
        t < 0.5 ? (4.0 * t * t * t) : (1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0)
    }

    private static func easeInCubic(_ t: Double) -> Double {
        t * t * t
    }

    private static func easeOutCubic(_ t: Double) -> Double {
        1.0 - pow(1.0 - t, 3.0)
    }

    private static func easeOutQuint(_ t: Double) -> Double {
        1.0 - pow(1.0 - t, 5.0)
    }

    // MARK: - Act 1: Clock Exit (`0.00 -> 0.41`, light background unchanged)
    var clockTicksExit: Double { Self.easeInOutCubic(Self.norm(0.00, 0.27, progress)) }
    var clockRoutinesExit: Double { Self.easeInOutCubic(Self.norm(0.03, 0.36, progress)) }
    var clockCenterExit: Double { Self.easeInCubic(Self.norm(0.02, 0.33, progress)) }
    var clockEventsExit: Double { Self.easeInOutCubic(Self.norm(0.17, 0.41, progress)) }
    var clockEventLabelsAlpha: Double { 1.0 - Self.easeOutCubic(Self.norm(0.17, 0.28, progress)) }
    var clockPointerAlpha: Double { 1.0 - Self.easeOutCubic(Self.norm(0.05, 0.21, progress)) }

    // MARK: - Act 2: Overlap Into Earth Pinpoint 3D Spin-Zoom + Starfield Fade (`0.35 -> 0.73`)
    var starfieldOpacity: Double { Self.easeInOutCubic(Self.norm(0.37, 0.71, progress)) }
    var earthReveal: Double { Self.easeOutQuint(Self.norm(0.35, 0.73, progress)) }
    var earthScale: Double { 0.018 + 0.982 * earthReveal }
    var earthOpacity: Double { wipeSmoothstep(0.35, 0.40, progress) }
    var earthSpinLonOffsetRad: Double { -(1.0 - earthReveal) * 1.15 * 2.0 * .pi }
    var isSpaceChromeActive: Bool { progress > 0.49 }

    // MARK: - Act 3: Earth Mode UI Swirls In (`earthCenterEnter` closely tracks Earth emergence!)
    var earthRoutinesEnter: Double { Self.easeOutCubic(Self.norm(0.58, 0.88, progress)) }
    var earthEventsEnter: Double { Self.easeOutCubic(Self.norm(0.66, 0.95, progress)) }
    var earthEventLabelsAlpha: Double { Self.easeOutCubic(Self.norm(0.82, 1.00, progress)) }
    var earthCenterEnter: Double { Self.easeOutCubic(Self.norm(0.41, 0.75, progress)) }
    var earthPointerAlpha: Double { Self.easeOutCubic(Self.norm(0.72, 0.94, progress)) }

    func animate(toEarth target: Bool, duration fullDuration: TimeInterval = 1.32) {
        let targetVal = target ? 1.0 : 0.0
        if abs(targetVal - progress) < 0.001 && !isTransitioning {
            progress = targetVal
            return
        }
        startProgress = progress
        targetProgress = targetVal
        let remainingFraction = max(0.25, abs(targetVal - progress))
        duration = fullDuration * remainingFraction
        startTime = ProcessInfo.processInfo.systemUptime
        isTransitioning = true
        startTimerIfNeeded()
    }

    func syncImmediate(toEarth target: Bool) {
        stopTimer()
        let val = target ? 1.0 : 0.0
        progress = val
        startProgress = val
        targetProgress = val
        isTransitioning = false
    }

    private func startTimerIfNeeded() {
        guard frameTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func stopTimer() {
        frameTimer?.invalidate()
        frameTimer = nil
    }

    private func tick() {
        guard isTransitioning else {
            stopTimer()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let t = min(1.0, max(0.0, (now - startTime) / max(0.001, duration)))
        // Master progress advances linearly; each act applies its own tailored easing curve
        progress = startProgress + (targetProgress - startProgress) * t
        if t >= 1.0 {
            stopTimer()
            progress = targetProgress
            isTransitioning = false
        }
    }

    deinit {
        frameTimer?.invalidate()
    }
}

@MainActor
final class AppState: ObservableObject {
    let spaceMotion = SpaceMotionState()
    let earthTransition = EarthTransitionState()
    @Published var selectedTab: NavTab = .today
    @Published var todayScope: TodayScope = .today
    @Published var selectedDate: String
    @Published var clockMode: ClockDisplayMode = .clock
    @Published var quadrantDateMode: QuadrantDateMode = .date
    @Published var showCornerQuadrants: Bool = false
    @Published var now: Date = Date()

    @Published var routineBlocks: [RoutineBlock] = []
    @Published var routinePresets: [RoutinePreset] = []
    @Published var activeRoutinePresetID: UUID? = nil
    @Published var allItems: [TaskItem] = []
    @Published var anniversaries: [AnniversaryItem] = []
    @Published var quadrantTitles: [QuadrantKind: String] = [:]

    @Published var hoveredRingTarget: RingTarget? = nil
    @Published var hoveredTaskID: UUID? = nil
    @Published var inspectedRingTarget: RingTarget? = nil
    @Published var inspectedRingMinute: Double? = nil
    @Published var isEditingRoutine: Bool = false
    @Published var selectedRoutineID: UUID? = nil
    @Published var soundEnabled: Bool = true
    @Published var showTodayRightPanel: Bool = true
    @Published var sevenDayVisibleStartHour: Int = 5
    @Published var sevenDayVisibleEndHour: Int = 24
    @Published var hideCompletedItems: Bool = false
    @Published var earthModeEnabled: Bool = false
    @Published var earthLocationName: String = "上海"
    @Published var earthLatitude: Double = 31.23
    @Published var earthLongitude: Double = 121.47
    @Published var earthShowBeacon: Bool = true
    @Published var earthLocationFeedback: String? = nil
    @Published var isLocatingEarth: Bool = false
    @Published var isAppActive: Bool = true
    @Published var autoRemindersEnabled: Bool = true
    @Published var reminderLeadMinutes: Int = 10
    @Published var scheduledReminderCount: Int = 0
    @Published var desktopWidgetEnabled: Bool = true
    @Published var desktopWidgetPinnedTop: Bool = false
    @Published var desktopWidgetSize: String = "small"
    @Published var desktopWidgetShowCountdown: Bool = false
    @Published var launchAtLoginEnabled: Bool = false

    @Published var dbPath: String
    @Published var changeSeq: Int = 0
    @Published var lastSyncMessage: String? = nil
    @Published var toastMessage: String? = nil
    @Published var notificationStatus: String = "检查中…"
    @Published var notificationFeedback: String? = nil

    private struct UndoEntry {
        let label: String
        let restore: () -> Void
    }

    let store: DatabaseStore
    private let dbWriteQueue = DispatchQueue(label: "com.dayring.dbwrite", qos: .userInitiated)
    private var watcher: DatabaseWatcher?
    private var clockCancellable: AnyCancellable?
    private var observers: [NSObjectProtocol] = []
    private var lastTodayString: String
    // Interaction lease coordinator: defer external reloads during drag/resize/create
    private var activeInteractionLeases: Set<UUID> = []
    private var pendingExternalSeq: Int? = nil
    private var toastClearWorkItem: DispatchWorkItem? = nil
    private var undoStack: [UndoEntry] = []
    private var isPerformingUndo: Bool = false
    private var lastPersistedRoutines: [RoutineBlock] = []
    private var reminderSyncTask: Task<Void, Never>? = nil
    private lazy var locationRequester = CoreLocationRequester()

    init() {
        let today = DateFormatting.dateString(from: Date())
        self.selectedDate = today
        self.lastTodayString = today

        let resolvedPath = DatabaseStore.defaultDatabasePath()
        self.dbPath = resolvedPath

        do {
            let db = try DatabaseStore(path: resolvedPath)
            try db.seedDefaultsIfEmpty(today: today)
            try db.seedDefaultAnniversariesIfEmpty()
            self.store = db
        } catch {
            let fallback = NSTemporaryDirectory() + "dayring-fallback.sqlite"
            self.dbPath = fallback
            let db = try! DatabaseStore(path: fallback)
            try? db.seedDefaultsIfEmpty(today: today)
            try? db.seedDefaultAnniversariesIfEmpty()
            self.store = db
        }

        // One-time safe migration: unpin the seeded "农历新年" default so the hero auto-tracks the nearest anniversary.
        if store.getMeta(key: "anniv_seed_unpin_v1") == nil {
            if let existing = try? store.fetchAnniversaries() {
                for var item in existing where item.title == "农历新年" && item.notes == "正月初一" && item.isPinned {
                    item.isPinned = false
                    item.updatedAt = Date()
                    try? store.updateAnniversary(item)
                }
            }
            try? store.setMeta(key: "anniv_seed_unpin_v1", value: "1")
        }

        reloadData(animated: false)
        SoundFeedback.warmUp()
        startClock()
        startWatcher()
        registerSystemObservers()

        Task {
            self.notificationStatus = await NotificationService.authorizationSummary()
        }
        refreshLaunchAtLoginStatus()
    }

    deinit {
        clockCancellable?.cancel()
        watcher?.stop()
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    var todayString: String {
        DateFormatting.dateString(from: now)
    }

    var isViewingToday: Bool {
        selectedDate == todayString
    }

    var isStarfieldCanvasActive: Bool {
        selectedTab == .today && earthModeEnabled && todayScope == .today
    }

    var allDayItemsForSelectedDate: [TaskItem] {
        allItems.filter { $0.spans(date: selectedDate) }
    }

    var dayItems: [TaskItem] {
        allDayItemsForSelectedDate.filter { !hideCompletedItems || !$0.isCompleted }
    }

    var unscheduledForArrange: (undated: [TaskItem], overdue: [TaskItem]) {
        let today = todayString
        let uncompleted = allItems.filter { !$0.isCompleted }
        let undated = uncompleted
            .filter { $0.date == nil }
            .sorted { $0.createdAt < $1.createdAt }
        let overdue = uncompleted
            .filter { item in
                guard let d = item.date else { return false }
                let endD = item.endDate ?? d
                return endD < today
            }
            .sorted { ($0.date ?? "") < ($1.date ?? "") }
        return (undated, overdue)
    }

    var scheduledItemsForSelectedDay: [TaskItem] {
        dayItems
            .filter { $0.hasScheduledTime }
            .sorted { ($0.startMinute ?? 0) < ($1.startMinute ?? 0) }
    }

    var untimedTasksForSelectedDay: [TaskItem] {
        dayItems
            .filter { !$0.hasScheduledTime }
            .sorted { a, b in
                if a.isCompleted != b.isCompleted { return !a.isCompleted && b.isCompleted }
                if a.isImportant != b.isImportant { return a.isImportant && !b.isImportant }
                return a.createdAt < b.createdAt
            }
    }

    var trackAssignments: [RingTrackAssignment] {
        RingLayoutEngine.assignTracks(events: scheduledItemsForSelectedDay)
    }

    func trackAssignments(forDate dateStr: String) -> [RingTrackAssignment] {
        let timed = allItems
            .filter { $0.spans(date: dateStr) && $0.hasScheduledTime && (!hideCompletedItems || !$0.isCompleted) }
            .sorted { ($0.startMinute ?? 0) < ($1.startMinute ?? 0) }
        return RingLayoutEngine.assignTracks(events: timed)
    }

    var completedCount: Int {
        allDayItemsForSelectedDate.filter(\.isCompleted).count
    }

    var totalCount: Int {
        allDayItemsForSelectedDate.count
    }

    var completionRatio: Double {
        guard totalCount > 0 else { return 0 }
        return Double(completedCount) / Double(totalCount)
    }

    var currentMinute: Int {
        DateFormatting.currentMinuteOfDay(from: now)
    }

    var currentFractionalMinute: Double {
        DateFormatting.currentFractionalMinute(from: now)
    }

    var nextUpcomingEvent: TaskItem? {
        guard isViewingToday else {
            return scheduledItemsForSelectedDay.first(where: { !$0.isCompleted })
        }
        return RingLayoutEngine.nextUpcomingEvent(after: currentMinute, in: scheduledItemsForSelectedDay)
    }

    /// Minute-only calm countdown to the next upcoming event's target minute (end time for ranges, point time for points).
    var remainingMinutesUntilNextEvent: Int? {
        guard let next = nextUpcomingEvent,
              let dateStr = next.date,
              let targetMin = next.countdownTargetMinute else { return nil }
        return DateFormatting.remainingMinutes(from: now, toDate: dateStr, targetMinute: targetMin)
    }

    func calmCountdownLabel(for item: TaskItem) -> String? {
        guard let dateStr = item.date,
              let targetMin = item.countdownTargetMinute,
              let rem = DateFormatting.remainingMinutes(from: now, toDate: dateStr, targetMinute: targetMin) else {
            return nil
        }
        return DateFormatting.formatCalmCountdown(remainingMinutes: rem)
    }

    var effectiveHoveredTarget: RingTarget? {
        if let hoveredRingTarget { return hoveredRingTarget }
        if let hoveredTaskID, let assignment = trackAssignments.first(where: { $0.item.id == hoveredTaskID }) {
            return .event(assignment.item, track: assignment.trackIndex)
        }
        return nil
    }

    var effectiveInspectedTarget: RingTarget? {
        guard let inspectedRingTarget else { return nil }
        switch inspectedRingTarget {
        case .event(let item, _):
            guard let assignment = trackAssignments.first(where: { $0.item.id == item.id }) else {
                return nil
            }
            return .event(assignment.item, track: assignment.trackIndex)
        case .routine(let block):
            guard let live = routineBlocks.first(where: { $0.id == block.id }) else {
                return nil
            }
            return .routine(live)
        }
    }

    var effectiveRingFocusTarget: RingTarget? {
        effectiveHoveredTarget ?? effectiveInspectedTarget
    }

    func clearInspectedRingTarget() {
        guard inspectedRingTarget != nil || inspectedRingMinute != nil else { return }
        withAnimation(Motion.ringHover) {
            inspectedRingTarget = nil
            inspectedRingMinute = nil
        }
    }

    func toggleInspectEvent(_ item: TaskItem, track: Int) {
        withAnimation(Motion.ringHover) {
            if case .event(let existing, _) = effectiveInspectedTarget, existing.id == item.id {
                inspectedRingTarget = nil
                inspectedRingMinute = nil
            } else {
                inspectedRingTarget = .event(item, track: track)
                inspectedRingMinute = nil
            }
        }
    }

    func inspectRoutine(_ block: RoutineBlock, atMinute clickedMinute: Double) {
        let normClicked = ((clickedMinute.truncatingRemainder(dividingBy: 1440.0)) + 1440.0).truncatingRemainder(dividingBy: 1440.0)
        withAnimation(Motion.ringHover) {
            if case .routine(let existing) = effectiveInspectedTarget,
               existing.id == block.id,
               let prevMin = inspectedRingMinute {
                var diff = abs(normClicked - prevMin)
                if diff > 720.0 { diff = 1440.0 - diff }
                if diff <= 25.0 {
                    inspectedRingTarget = nil
                    inspectedRingMinute = nil
                    return
                }
            }
            inspectedRingTarget = .routine(block)
            inspectedRingMinute = normClicked
        }
    }

    var todayScheduledItems: [TaskItem] {
        let today = todayString
        return allItems
            .filter { $0.spans(date: today) && $0.hasScheduledTime && (!hideCompletedItems || !$0.isCompleted) }
            .sorted { ($0.startMinute ?? 0) < ($1.startMinute ?? 0) }
    }

    var todayTrackAssignments: [RingTrackAssignment] {
        RingLayoutEngine.assignTracks(events: todayScheduledItems)
    }

    func todayCenterState(hovered: RingTarget? = nil) -> RingCenterState {
        RingLayoutEngine.resolveCenterState(
            nowMinute: currentMinute,
            hovered: hovered,
            routines: routineBlocks,
            timedEvents: todayScheduledItems
        )
    }

    func todayCenterRemainingLabel(for centerState: RingCenterState) -> String? {
        switch centerState.source {
        case .activeEvent(let item), .hoveredEvent(let item):
            return calmCountdownLabel(for: item)
        case .currentRoutine(let block), .hoveredRoutine(let block):
            let endM: Int
            if block.endMinute > block.startMinute {
                endM = block.endMinute
            } else {
                endM = (currentMinute >= block.startMinute) ? (1440 + block.endMinute) : block.endMinute
            }
            let rem = max(0, endM - currentMinute)
            return DateFormatting.formatCalmCountdown(remainingMinutes: rem)
        case .idle:
            return nil
        }
    }

    var centerState: RingCenterState {
        RingLayoutEngine.resolveCenterState(
            nowMinute: currentMinute,
            hovered: effectiveRingFocusTarget,
            routines: routineBlocks,
            timedEvents: isViewingToday ? scheduledItemsForSelectedDay : []
        )
    }

    func title(for quadrant: QuadrantKind) -> String {
        let custom = quadrantTitles[quadrant]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? quadrant.defaultTitle : custom
    }

    func renameQuadrant(_ quadrant: QuadrantKind, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalValue = trimmed.isEmpty ? quadrant.defaultTitle : trimmed
        try? store.setMeta(key: quadrant.metaKey, value: finalValue)
        reloadData(animated: true)
    }

    func item(byUUIDString idString: String) -> TaskItem? {
        guard let uuid = UUID(uuidString: idString) else { return nil }
        return allItems.first { $0.id == uuid }
    }

    func reloadData(animated: Bool = true, sourceLabel: String? = nil) {
        let fetchedRoutines = (try? store.fetchRoutineBlocks()) ?? []
        let savedPresetsJSON = store.getMeta(key: "routine_presets_v1")
        let fetchedPresets: [RoutinePreset] = {
            guard let json = savedPresetsJSON, let data = json.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([RoutinePreset].self, from: data) else {
                return []
            }
            return Array(decoded.prefix(RoutinePreset.maxPresets))
        }()
        let fetchedActivePresetID = store.getMeta(key: "active_routine_preset_id").flatMap(UUID.init)
        let fetchedItems = (try? store.fetchAllItems()) ?? []
        let fetchedAnniversaries = (try? store.fetchAnniversaries()) ?? []
        let savedSound = store.getMeta(key: "completion_sound_enabled")
        let soundOn = (savedSound == nil) ? true : (savedSound != "0")
        let savedRightPanel = store.getMeta(key: "today_right_panel_visible")
        let rightPanelOn = (savedRightPanel == nil) ? true : (savedRightPanel != "0")
        let savedSevenStart = store.getMeta(key: "seven_day_start_hour").flatMap(Int.init) ?? 5
        let savedSevenEnd = store.getMeta(key: "seven_day_end_hour").flatMap(Int.init) ?? 24
        let clampedSevenStart = max(0, min(12, savedSevenStart))
        let clampedSevenEnd = max(max(13, clampedSevenStart + 6), min(24, savedSevenEnd))
        let savedHideCompleted = store.getMeta(key: "hide_completed_items")
        let hideDone = (savedHideCompleted == "1")
        let savedEarthMode = store.getMeta(key: "earth_mode_enabled")
        let earthOn = (savedEarthMode == "1")
        let tzFallback = EarthCityCatalog.defaultForCurrentTimeZone()
        let savedEarthLat = store.getMeta(key: "earth_loc_lat").flatMap { $0.isEmpty ? nil : Double($0) }
        let savedEarthLon = store.getMeta(key: "earth_loc_lon").flatMap { $0.isEmpty ? nil : Double($0) }
        let savedEarthName = store.getMeta(key: "earth_loc_name").flatMap { $0.isEmpty ? nil : $0 }
        let resolvedEarthLat = savedEarthLat.map { max(-80.0, min(80.0, $0)) } ?? tzFallback.latitude
        let resolvedEarthLon = savedEarthLon.map { max(-180.0, min(180.0, $0)) } ?? tzFallback.longitude
        let resolvedEarthName = (savedEarthLat != nil && savedEarthLon != nil) ? (savedEarthName ?? EarthCityCatalog.nearestCityName(latitude: resolvedEarthLat, longitude: resolvedEarthLon) ?? "自定义坐标") : tzFallback.name
        let savedShowBeacon = store.getMeta(key: "earth_show_beacon")
        let showBeaconOn = (savedShowBeacon == nil) ? true : (savedShowBeacon != "0")
        let savedAutoReminders = store.getMeta(key: "auto_reminders_enabled")
        let autoRemOn = (savedAutoReminders == nil) ? true : (savedAutoReminders != "0")
        let savedLead = store.getMeta(key: "reminder_lead_minutes").flatMap(Int.init) ?? 10
        let savedWidgetEnabled = store.getMeta(key: "desktop_widget_enabled")
        let widgetOn = (savedWidgetEnabled == nil) ? true : (savedWidgetEnabled != "0")
        let savedWidgetPinned = store.getMeta(key: "desktop_widget_pinned_top")
        let widgetPinned = (savedWidgetPinned == "1")
        let savedWidgetSize = store.getMeta(key: "desktop_widget_size") ?? "small"
        let savedWidgetCountdown = store.getMeta(key: "desktop_widget_show_countdown")
        let widgetShowCountdown = (savedWidgetCountdown == "1")
        var fetchedTitles: [QuadrantKind: String] = [:]
        for q in QuadrantKind.allCases {
            fetchedTitles[q] = store.getMeta(key: q.metaKey) ?? q.defaultTitle
        }
        let seq = store.currentChangeSeq()
        watcher?.syncKnownSeq(seq)

        let apply = {
            let previousEarth = self.earthModeEnabled
            self.routineBlocks = fetchedRoutines
            self.lastPersistedRoutines = fetchedRoutines
            self.routinePresets = fetchedPresets
            self.activeRoutinePresetID = fetchedPresets.contains(where: { $0.id == fetchedActivePresetID }) ? fetchedActivePresetID : nil
            self.allItems = fetchedItems
            self.anniversaries = fetchedAnniversaries
            self.soundEnabled = soundOn
            SoundFeedback.isEnabled = soundOn
            self.showTodayRightPanel = rightPanelOn
            self.sevenDayVisibleStartHour = clampedSevenStart
            self.sevenDayVisibleEndHour = clampedSevenEnd
            self.hideCompletedItems = hideDone
            self.earthModeEnabled = earthOn
            self.earthLatitude = resolvedEarthLat
            self.earthLongitude = resolvedEarthLon
            self.earthLocationName = resolvedEarthName
            self.earthShowBeacon = showBeaconOn
            if !animated || (!self.earthTransition.isTransitioning && earthOn != previousEarth) {
                self.earthTransition.syncImmediate(toEarth: earthOn)
            }
            self.autoRemindersEnabled = autoRemOn
            self.reminderLeadMinutes = savedLead
            self.desktopWidgetEnabled = widgetOn
            self.desktopWidgetPinnedTop = widgetPinned
            self.desktopWidgetSize = savedWidgetSize
            self.desktopWidgetShowCountdown = widgetShowCountdown
            self.quadrantTitles = fetchedTitles
            self.changeSeq = seq
            if let sourceLabel {
                self.lastSyncMessage = sourceLabel
            }
        }
        if animated {
            withAnimation(Motion.cardSpring) {
                apply()
            }
        } else {
            apply()
        }
        syncAutoReminders()
    }

    func addItem(
        title: String,
        startMinute: Int?,
        endMinute: Int?,
        colorKey: String,
        isImportant: Bool,
        icon: String? = nil
    ) {
        addFullItem(
            title: title,
            date: selectedDate,
            startMinute: startMinute,
            endMinute: endMinute,
            colorKey: colorKey,
            isImportant: isImportant,
            isUrgent: false,
            icon: icon
        )
    }

    func beginInteractionLease() -> UUID {
        let token = UUID()
        activeInteractionLeases.insert(token)
        return token
    }

    func endInteractionLease(_ token: UUID) {
        activeInteractionLeases.remove(token)
        if activeInteractionLeases.isEmpty, let seq = pendingExternalSeq {
            pendingExternalSeq = nil
            reloadData(animated: true, sourceLabel: "已同步外部变更 (#\(seq))")
        }
    }

    func showToast(_ message: String) {
        toastClearWorkItem?.cancel()
        withAnimation(Motion.snappy) {
            toastMessage = message
        }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(Motion.snappy) {
                self?.toastMessage = nil
            }
        }
        toastClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9, execute: work)
    }

    private func pushUndo(label: String, restore: @escaping () -> Void) {
        guard !isPerformingUndo else { return }
        undoStack.append(UndoEntry(label: label, restore: restore))
        if undoStack.count > 30 {
            undoStack.removeFirst(undoStack.count - 30)
        }
    }

    func undo() {
        guard let entry = undoStack.popLast() else {
            showToast("无可撤销操作")
            return
        }
        isPerformingUndo = true
        entry.restore()
        isPerformingUndo = false
        syncAutoReminders()
        showToast("已撤销：\(entry.label)")
    }

    func syncAutoReminders() {
        reminderSyncTask?.cancel()
        let snapshotItems = allItems
        let enabled = autoRemindersEnabled
        let lead = reminderLeadMinutes
        reminderSyncTask = Task {
            let count = await NotificationService.syncUpcomingReminders(
                items: snapshotItems,
                enabled: enabled,
                leadMinutes: lead
            )
            if !Task.isCancelled {
                self.scheduledReminderCount = count
            }
        }
    }

    func setAutoRemindersEnabled(_ enabled: Bool) {
        autoRemindersEnabled = enabled
        try? store.setMeta(key: "auto_reminders_enabled", value: enabled ? "1" : "0")
        Task {
            if enabled {
                let status = await NotificationService.authorizationSummary()
                if status == "尚未请求权限" {
                    _ = await NotificationService.requestAuthorization()
                }
                self.notificationStatus = await NotificationService.authorizationSummary()
            }
            self.syncAutoReminders()
        }
    }

    func setReminderLeadMinutes(_ minutes: Int) {
        reminderLeadMinutes = minutes
        try? store.setMeta(key: "reminder_lead_minutes", value: String(minutes))
        syncAutoReminders()
    }

    func addFullItem(
        title: String,
        notes: String = "",
        date: String?,
        endDate: String? = nil,
        startMinute: Int?,
        endMinute: Int?,
        colorKey: String,
        isImportant: Bool,
        isUrgent: Bool,
        icon: String? = nil,
        recurrence: RecurrenceRule = .none
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let isEvent = (startMinute != nil)
        let validEnd: Int? = {
            guard let s = startMinute, let e = endMinute, e >= 0, e <= 1440, e != s else { return nil }
            return e
        }()
        let validEndDate: String? = {
            guard let d = date, let ed = endDate, ed > d else { return nil }
            return ed
        }()
        let item = TaskItem(
            title: trimmed,
            notes: notes,
            date: date,
            endDate: validEndDate,
            startMinute: startMinute,
            endMinute: validEnd,
            isImportant: isImportant,
            isUrgent: isUrgent,
            colorKey: colorKey,
            icon: icon ?? (isEvent ? (validEnd == nil ? "circle.fill" : "calendar") : "checkmark.circle"),
            kind: isEvent ? .event : .task,
            recurrence: recurrence
        )
        try? store.addItem(item)
        pushUndo(label: "添加「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.deleteItem(id: item.id)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    func updateItem(_ item: TaskItem) {
        let previous = allItems.first(where: { $0.id == item.id })
        var copy = item
        copy.updatedAt = Date()
        if copy.hasScheduledTime {
            copy.kind = .event
        }
        if let d = copy.date, let ed = copy.endDate, ed <= d {
            copy.endDate = nil
        }
        try? store.updateItem(copy)
        if let previous {
            pushUndo(label: "编辑「\(previous.title)」") { [weak self] in
                guard let self else { return }
                try? self.store.updateItem(previous)
                self.reloadData(animated: true)
            }
        }
        reloadData(animated: true)
    }

    func setSoundEnabled(_ enabled: Bool) {
        soundEnabled = enabled
        SoundFeedback.isEnabled = enabled
        try? store.setMeta(key: "completion_sound_enabled", value: enabled ? "1" : "0")
        if enabled {
            SoundFeedback.playCompletion()
        }
    }

    func setTodayRightPanelVisible(_ visible: Bool) {
        showTodayRightPanel = visible
        try? store.setMeta(key: "today_right_panel_visible", value: visible ? "1" : "0")
    }

    func toggleTodayRightPanel() {
        setTodayRightPanelVisible(!showTodayRightPanel)
    }

    func setSevenDayVisibleHours(start: Int, end: Int) {
        let clampedStart = max(0, min(12, start))
        let clampedEnd = max(max(13, clampedStart + 6), min(24, end))
        withAnimation(Motion.snappy) {
            sevenDayVisibleStartHour = clampedStart
            sevenDayVisibleEndHour = clampedEnd
        }
        try? store.setMeta(key: "seven_day_start_hour", value: String(clampedStart))
        try? store.setMeta(key: "seven_day_end_hour", value: String(clampedEnd))
    }

    func setHideCompletedItems(_ hide: Bool) {
        withAnimation(Motion.cardSpring) {
            hideCompletedItems = hide
        }
        try? store.setMeta(key: "hide_completed_items", value: hide ? "1" : "0")
    }

    func setEarthModeEnabled(_ enabled: Bool) {
        earthModeEnabled = enabled
        if selectedTab == .today && todayScope == .today {
            earthTransition.animate(toEarth: enabled, duration: enabled ? 1.32 : 1.18)
        } else {
            earthTransition.syncImmediate(toEarth: enabled)
        }
        try? store.setMeta(key: "earth_mode_enabled", value: enabled ? "1" : "0")
    }

    func setEarthLocation(name: String, latitude: Double, longitude: Double) {
        let clampedLat = max(-80.0, min(80.0, latitude))
        let clampedLon = max(-180.0, min(180.0, longitude))
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (EarthCityCatalog.nearestCityName(latitude: clampedLat, longitude: clampedLon) ?? "自定义坐标")
            : name.trimmingCharacters(in: .whitespacesAndNewlines)

        earthLocationName = resolvedName
        earthLatitude = clampedLat
        earthLongitude = clampedLon
        earthLocationFeedback = nil
        try? store.setMeta(key: "earth_loc_name", value: resolvedName)
        try? store.setMeta(key: "earth_loc_lat", value: String(format: "%.4f", clampedLat))
        try? store.setMeta(key: "earth_loc_lon", value: String(format: "%.4f", clampedLon))
    }

    func resetEarthLocationToTimeZone() {
        let tz = EarthCityCatalog.defaultForCurrentTimeZone()
        earthLocationName = tz.name
        earthLatitude = tz.latitude
        earthLongitude = tz.longitude
        earthLocationFeedback = "已按系统时区重置为 \(tz.name)"
        try? store.setMeta(key: "earth_loc_name", value: "")
        try? store.setMeta(key: "earth_loc_lat", value: "")
        try? store.setMeta(key: "earth_loc_lon", value: "")
    }

    func setEarthShowBeacon(_ show: Bool) {
        earthShowBeacon = show
        try? store.setMeta(key: "earth_show_beacon", value: show ? "1" : "0")
    }

    func requestSystemEarthLocation() {
        guard !isLocatingEarth else { return }
        isLocatingEarth = true
        earthLocationFeedback = "正在向系统请求当前位置…"
        locationRequester.requestOnce { [weak self] result in
            guard let self else { return }
            self.isLocatingEarth = false
            switch result {
            case .success(let coord):
                let cityName = EarthCityCatalog.nearestCityName(latitude: coord.latitude, longitude: coord.longitude) ?? "当前位置"
                self.setEarthLocation(name: cityName, latitude: coord.latitude, longitude: coord.longitude)
                self.earthLocationFeedback = "已更新为 \(cityName)（\(EarthCityCatalog.formattedCoordinates(latitude: coord.latitude, longitude: coord.longitude))）"
            case .failure(let error):
                self.earthLocationFeedback = error.localizedDescription
            }
        }
    }

    func setDesktopWidgetEnabled(_ enabled: Bool) {
        desktopWidgetEnabled = enabled
        try? store.setMeta(key: "desktop_widget_enabled", value: enabled ? "1" : "0")
        DesktopWidgetController.shared.syncVisibility()
    }

    func setDesktopWidgetPinnedTop(_ pinned: Bool) {
        desktopWidgetPinnedTop = pinned
        try? store.setMeta(key: "desktop_widget_pinned_top", value: pinned ? "1" : "0")
        DesktopWidgetController.shared.syncWindowLevel()
    }

    func savedWidgetOrigin() -> CGPoint? {
        guard let raw = store.getMeta(key: "desktop_widget_origin") else { return nil }
        let parts = raw.split(separator: ",")
        guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
        return CGPoint(x: x, y: y)
    }

    func saveWidgetOrigin(_ origin: CGPoint) {
        try? store.setMeta(key: "desktop_widget_origin", value: String(format: "%.1f,%.1f", origin.x, origin.y))
    }

    func resetWidgetOrigin() {
        try? store.setMeta(key: "desktop_widget_origin", value: "")
        DesktopWidgetController.shared.repositionToDefault()
    }

    func setDesktopWidgetSize(_ size: String) {
        let normalized = (size == "medium") ? "medium" : "small"
        desktopWidgetSize = normalized
        try? store.setMeta(key: "desktop_widget_size", value: normalized)
        DesktopWidgetController.shared.syncSize()
    }

    func setDesktopWidgetShowCountdown(_ show: Bool) {
        desktopWidgetShowCountdown = show
        try? store.setMeta(key: "desktop_widget_show_countdown", value: show ? "1" : "0")
    }

    func refreshLaunchAtLoginStatus() {
        guard NotificationService.isBundleAvailable else {
            launchAtLoginEnabled = false
            return
        }
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard NotificationService.isBundleAvailable else {
            showToast("请在 Dayring.app 包内设置开机自启动")
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            if enabled && SMAppService.mainApp.status == .requiresApproval {
                showToast("请在「系统设置 → 登录项」中允许 Dayring")
            }
        } catch {
            refreshLaunchAtLoginStatus()
            showToast("设置失败：\(error.localizedDescription)")
        }
    }

    func cyclePrimaryTab(forward: Bool) {
        let tabs = NavTab.primaryTabs
        guard let idx = tabs.firstIndex(of: selectedTab) else {
            selectedTab = forward ? tabs[0] : tabs[tabs.count - 1]
            return
        }
        let next = forward ? (idx + 1) % tabs.count : (idx - 1 + tabs.count) % tabs.count
        selectedTab = tabs[next]
    }

    func toggleCompleted(_ item: TaskItem) {
        let becomingCompleted = !item.isCompleted
        // 1. Instant audio on exact click frame
        if becomingCompleted && soundEnabled {
            SoundFeedback.playCompletion()
        }
        // 2. Optimistic in-memory UI update (zero SQLite main-thread lag)
        guard let idx = allItems.firstIndex(where: { $0.id == item.id }) else { return }
        let original = allItems[idx]
        var updated = original
        updated.isCompleted = becomingCompleted
        updated.updatedAt = Date()

        var spawnedItem: TaskItem? = nil
        if becomingCompleted && updated.recurrence != .none {
            let baseDate = updated.date ?? todayString
            if let nextDate = RecurrenceEngine.nextDate(after: baseDate, rule: updated.recurrence) {
                let nextEndDate: String? = {
                    guard let oldEnd = updated.endDate, oldEnd > baseDate,
                          let spanDelta = DateFormatting.daysBetween(baseDate, oldEnd), spanDelta > 0 else {
                        return nil
                    }
                    return DateFormatting.addingDays(spanDelta, to: nextDate)
                }()
                let next = TaskItem(
                    title: updated.title,
                    notes: updated.notes,
                    date: nextDate,
                    endDate: nextEndDate,
                    startMinute: updated.startMinute,
                    endMinute: updated.endMinute,
                    isAllDay: updated.isAllDay,
                    isCompleted: false,
                    isImportant: updated.isImportant,
                    isUrgent: updated.isUrgent,
                    colorKey: updated.colorKey,
                    icon: updated.icon,
                    kind: updated.kind,
                    recurrence: updated.recurrence,
                    createdAt: Date(),
                    updatedAt: Date()
                )
                spawnedItem = next
                updated.recurrence = .none
            }
        }

        withAnimation(Motion.snappy) {
            allItems[idx] = updated
            if let spawnedItem {
                allItems.append(spawnedItem)
            }
        }

        let spawnedCopy = spawnedItem
        pushUndo(label: becomingCompleted ? "完成「\(original.title)」" : "恢复「\(original.title)」") { [weak self] in
            guard let self else { return }
            if let spawnedCopy {
                try? self.store.deleteItem(id: spawnedCopy.id)
            }
            try? self.store.updateItem(original)
            self.reloadData(animated: true)
        }

        if let spawnedItem, let nextDate = spawnedItem.date {
            showToast("已完成 · 下次 \(DateFormatting.shortDateLabel(from: nextDate))")
        }

        // 3. Persist asynchronously off the main thread
        let db = store
        let watcherRef = watcher
        let itemToSave = updated
        let spawnedToSave = spawnedItem
        dbWriteQueue.async { [weak self] in
            try? db.updateItem(itemToSave)
            if let spawnedToSave {
                try? db.addItem(spawnedToSave)
            }
            let newSeq = db.currentChangeSeq()
            watcherRef?.syncKnownSeq(newSeq)
            DispatchQueue.main.async {
                self?.changeSeq = newSeq
            }
        }
        syncAutoReminders()
    }

    func finishRoutineEditing() {
        saveRoutines(routineBlocks)
        withAnimation(Motion.cardSpring) {
            isEditingRoutine = false
            selectedRoutineID = nil
        }
    }

    func deleteSelectedRoutineBlock() {
        guard isEditingRoutine, let id = selectedRoutineID,
              let idx = routineBlocks.firstIndex(where: { $0.id == id }),
              routineBlocks.count > 1 else { return }
        var copy = routineBlocks
        copy.remove(at: idx)
        let nextSel = copy.indices.contains(idx) ? copy[idx].id : copy.last?.id
        withAnimation(Motion.snappy) {
            routineBlocks = copy
            selectedRoutineID = nextSel
        }
        saveRoutines(copy)
        showToast("已删除时段")
    }

    func shiftSelectedDate(by days: Int) {
        let next = DateFormatting.addingDays(days, to: selectedDate)
        selectDate(next)
    }

    func weekStrip() -> [Date] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday first (`一` to `日`)
        cal.timeZone = .current
        let anchor = DateFormatting.date(from: selectedDate, calendar: cal) ?? now
        guard let interval = cal.dateInterval(of: .weekOfYear, for: anchor) else {
            return sevenDayStrip()
        }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: interval.start) }
    }

    func toggleImportant(_ item: TaskItem) {
        let previous = item
        var updated = item
        updated.isImportant.toggle()
        updated.updatedAt = Date()
        try? store.updateItem(updated)
        pushUndo(label: "修改重要度") { [weak self] in
            guard let self else { return }
            try? self.store.updateItem(previous)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    func moveItem(_ item: TaskItem, to quadrant: QuadrantKind) {
        let previousItem = item
        let previous = QuadrantKind.classify(item)
        var updated = item
        updated.isImportant = quadrant.isImportant
        updated.isUrgent = quadrant.isUrgent
        updated.updatedAt = Date()
        try? store.updateItem(updated)
        if previous != quadrant {
            pushUndo(label: "移动「\(item.title)」") { [weak self] in
                guard let self else { return }
                try? self.store.updateItem(previousItem)
                self.reloadData(animated: true)
            }
        }
        reloadData(animated: true)
        if previous != quadrant {
            showToast("已移至「\(title(for: quadrant))」")
        }
    }

    func updateItemSpan(_ item: TaskItem, startDate: String, endDate: String?) {
        let previous = item
        var updated = item
        updated.date = startDate
        if let ed = endDate, ed > startDate {
            updated.endDate = ed
        } else {
            updated.endDate = nil
        }
        updated.updatedAt = Date()
        try? store.updateItem(updated)
        pushUndo(label: "调整跨度「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.updateItem(previous)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    func rescheduleItem(_ item: TaskItem, toDate dateStr: String?, startMinute: Int? = nil, endMinute: Int? = nil, preserveTime: Bool = true) {
        let previous = item
        var updated = item
        if let newStartDate = dateStr, let oldStartDate = item.date, let oldEndDate = item.endDate,
           oldEndDate > oldStartDate,
           let spanDelta = DateFormatting.daysBetween(oldStartDate, oldEndDate), spanDelta > 0 {
            updated.date = newStartDate
            updated.endDate = DateFormatting.addingDays(spanDelta, to: newStartDate)
        } else {
            updated.date = dateStr
            if dateStr == nil { updated.endDate = nil }
        }
        if !preserveTime {
            updated.startMinute = startMinute
            updated.endMinute = endMinute
            updated.kind = (startMinute != nil) ? .event : .task
        }
        updated.updatedAt = Date()
        try? store.updateItem(updated)
        pushUndo(label: "调整「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.updateItem(previous)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    func rescheduleWithDrop(_ item: TaskItem, toDate dateStr: String, startMinute: Int?, defaultDuration: Int = 60) {
        let previous = item
        var updated = item
        let wasUndated = (item.date == nil)
        if let oldStartDate = item.date, let oldEndDate = item.endDate, oldEndDate > oldStartDate,
           let spanDelta = DateFormatting.daysBetween(oldStartDate, oldEndDate), spanDelta > 0 {
            updated.date = dateStr
            updated.endDate = DateFormatting.addingDays(spanDelta, to: dateStr)
        } else {
            updated.date = dateStr
        }
        if let dropStart = startMinute {
            let clampedStart = max(0, min(1425, dropStart))
            if item.hasTimeRange, let dur = item.durationMinutes {
                let s = min(1440 - max(15, dur), clampedStart)
                updated.startMinute = s
                updated.endMinute = s + max(15, dur)
            } else if item.isPointEvent {
                updated.startMinute = clampedStart
                updated.endMinute = nil
            } else {
                let s = min(1440 - min(defaultDuration, 60), clampedStart)
                updated.startMinute = s
                updated.endMinute = min(1440, s + defaultDuration)
            }
            updated.kind = .event
        }
        updated.updatedAt = Date()
        try? store.updateItem(updated)
        pushUndo(label: "安排「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.updateItem(previous)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
        if wasUndated {
            let timePart = updated.timeDisplayLabel.map { " \($0)" } ?? ""
            showToast("已安排至 \(DateFormatting.shortDateLabel(from: dateStr))\(timePart)")
        }
    }

    func deleteItem(_ item: TaskItem) {
        if hoveredTaskID == item.id {
            hoveredTaskID = nil
        }
        if case .event(let hovered, _) = hoveredRingTarget, hovered.id == item.id {
            hoveredRingTarget = nil
        }
        try? store.deleteItem(id: item.id)
        pushUndo(label: "删除「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.addItem(item)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    // MARK: - Anniversaries

    private func clearOtherPins(except keepID: UUID) {
        for var other in anniversaries where other.id != keepID && other.isPinned {
            other.isPinned = false
            other.updatedAt = Date()
            try? store.updateAnniversary(other)
        }
    }

    func addAnniversary(_ item: AnniversaryItem) {
        if item.isPinned {
            clearOtherPins(except: item.id)
        }
        try? store.addAnniversary(item)
        pushUndo(label: "添加「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.deleteAnniversary(id: item.id)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    func updateAnniversary(_ item: AnniversaryItem) {
        let previous = anniversaries.first(where: { $0.id == item.id })
        if item.isPinned {
            clearOtherPins(except: item.id)
        }
        var copy = item
        copy.updatedAt = Date()
        try? store.updateAnniversary(copy)
        if let previous {
            pushUndo(label: "编辑「\(previous.title)」") { [weak self] in
                guard let self else { return }
                try? self.store.updateAnniversary(previous)
                self.reloadData(animated: true)
            }
        }
        reloadData(animated: true)
    }

    func toggleAnniversaryPinned(_ item: AnniversaryItem) {
        var copy = item
        copy.isPinned.toggle()
        copy.updatedAt = Date()
        if copy.isPinned {
            clearOtherPins(except: copy.id)
        }
        try? store.updateAnniversary(copy)
        reloadData(animated: true)
    }

    func deleteAnniversary(_ item: AnniversaryItem) {
        try? store.deleteAnniversary(id: item.id)
        pushUndo(label: "删除「\(item.title)」") { [weak self] in
            guard let self else { return }
            try? self.store.addAnniversary(item)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    func saveRoutines(_ blocks: [RoutineBlock]) {
        let sorted = blocks.sorted { $0.startMinute < $1.startMinute }
        let previous = lastPersistedRoutines
        if !previous.isEmpty && previous != sorted {
            pushUndo(label: "调整作息环") { [weak self] in
                guard let self else { return }
                self.saveRoutines(previous)
            }
        }
        routineBlocks = sorted
        lastPersistedRoutines = sorted
        let db = store
        let watcherRef = watcher
        dbWriteQueue.async { [weak self] in
            try? db.replaceRoutineBlocks(sorted)
            let newSeq = db.currentChangeSeq()
            watcherRef?.syncKnownSeq(newSeq)
            DispatchQueue.main.async {
                self?.changeSeq = newSeq
            }
        }
    }

    func resetDefaultRoutines() {
        let previous = routineBlocks
        try? store.replaceRoutineBlocks(DatabaseStore.defaultRoutineTemplates())
        pushUndo(label: "重置作息环") { [weak self] in
            guard let self else { return }
            try? self.store.replaceRoutineBlocks(previous)
            self.reloadData(animated: true)
        }
        reloadData(animated: true)
    }

    // MARK: - Routine Presets (up to 4 schemes)

    private func persistRoutinePresets() {
        let capped = Array(routinePresets.prefix(RoutinePreset.maxPresets))
        if let data = try? JSONEncoder().encode(capped),
           let json = String(data: data, encoding: .utf8) {
            try? store.setMeta(key: "routine_presets_v1", value: json)
        }
        try? store.setMeta(key: "active_routine_preset_id", value: activeRoutinePresetID?.uuidString ?? "")
    }

    func doesCurrentRingMatch(_ preset: RoutinePreset) -> Bool {
        let current = routineBlocks
            .sorted { $0.startMinute < $1.startMinute }
            .map { "\($0.title)|\($0.startMinute)|\($0.endMinute)|\($0.colorKey)|\($0.icon)" }
        let saved = preset.blocks
            .sorted { $0.startMinute < $1.startMinute }
            .map { "\($0.title)|\($0.startMinute)|\($0.endMinute)|\($0.colorKey)|\($0.icon)" }
        return current == saved
    }

    @discardableResult
    func saveCurrentAsNewRoutinePreset(name: String) -> Bool {
        guard routinePresets.count < RoutinePreset.maxPresets else {
            showToast("最多可保存 \(RoutinePreset.maxPresets) 个作息方案")
            return false
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "方案 \(routinePresets.count + 1)" : trimmed
        let snapshot = routineBlocks
            .sorted { $0.startMinute < $1.startMinute }
            .enumerated()
            .map { idx, b in
                RoutineBlock(
                    id: UUID(),
                    title: b.title,
                    startMinute: b.startMinute,
                    endMinute: b.endMinute,
                    colorKey: b.colorKey,
                    icon: b.icon,
                    sortOrder: idx
                )
            }
        let preset = RoutinePreset(name: finalName, blocks: snapshot, updatedAt: Date())
        routinePresets.append(preset)
        activeRoutinePresetID = preset.id
        persistRoutinePresets()
        showToast("已保存方案「\(finalName)」")
        return true
    }

    func applyRoutinePreset(_ preset: RoutinePreset) {
        let applied = preset.blocks
            .sorted { $0.startMinute < $1.startMinute }
            .enumerated()
            .map { idx, b in
                RoutineBlock(
                    id: UUID(),
                    title: b.title,
                    startMinute: b.startMinute,
                    endMinute: b.endMinute,
                    colorKey: b.colorKey,
                    icon: b.icon,
                    sortOrder: idx
                )
            }
        activeRoutinePresetID = preset.id
        selectedRoutineID = applied.first?.id
        persistRoutinePresets()
        saveRoutines(applied)
        showToast("已切换方案「\(preset.name)」")
    }

    func updateRoutinePreset(_ preset: RoutinePreset) {
        guard let idx = routinePresets.firstIndex(where: { $0.id == preset.id }) else { return }
        let snapshot = routineBlocks
            .sorted { $0.startMinute < $1.startMinute }
            .enumerated()
            .map { i, b in
                RoutineBlock(
                    id: UUID(),
                    title: b.title,
                    startMinute: b.startMinute,
                    endMinute: b.endMinute,
                    colorKey: b.colorKey,
                    icon: b.icon,
                    sortOrder: i
                )
            }
        routinePresets[idx].blocks = snapshot
        routinePresets[idx].updatedAt = Date()
        activeRoutinePresetID = preset.id
        persistRoutinePresets()
        showToast("已更新方案「\(routinePresets[idx].name)」")
    }

    func renameRoutinePreset(_ preset: RoutinePreset, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = routinePresets.firstIndex(where: { $0.id == preset.id }) else { return }
        routinePresets[idx].name = trimmed
        routinePresets[idx].updatedAt = Date()
        persistRoutinePresets()
        showToast("已重命名为「\(trimmed)」")
    }

    func deleteRoutinePreset(_ preset: RoutinePreset) {
        routinePresets.removeAll { $0.id == preset.id }
        if activeRoutinePresetID == preset.id {
            activeRoutinePresetID = nil
        }
        persistRoutinePresets()
        showToast("已删除方案「\(preset.name)」")
    }

    func selectDate(_ dateString: String) {
        withAnimation(Motion.snappy) {
            selectedDate = dateString
            hoveredRingTarget = nil
            hoveredTaskID = nil
            inspectedRingTarget = nil
            inspectedRingMinute = nil
        }
    }

    func sevenDayStrip() -> [Date] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        return (0..<7).compactMap { offset in
            cal.date(byAdding: .day, value: offset, to: todayStart)
        }
    }

    func requestAndTriggerTestNotification() {
        Task {
            let feedback = await NotificationService.requestAndScheduleTest(delaySeconds: 10)
            self.notificationFeedback = feedback
            self.notificationStatus = await NotificationService.authorizationSummary()
        }
    }

    func refreshNotificationStatus() {
        Task {
            self.notificationStatus = await NotificationService.authorizationSummary()
        }
        refreshLaunchAtLoginStatus()
    }

    private func startClock() {
        clockCancellable = Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] date in
                guard let self else { return }
                self.handleClockTick(date)
            }
    }

    private func handleClockTick(_ date: Date) {
        now = date
        let currentToday = DateFormatting.dateString(from: date)
        if currentToday != lastTodayString {
            let wasViewingOldToday = (selectedDate == lastTodayString)
            lastTodayString = currentToday
            if wasViewingOldToday {
                withAnimation(Motion.cardSpring) {
                    selectedDate = currentToday
                }
            }
        }
    }

    private func startWatcher() {
        let w = DatabaseWatcher(store: store) { [weak self] newSeq in
            guard let self else { return }
            if !self.activeInteractionLeases.isEmpty {
                self.pendingExternalSeq = newSeq
                return
            }
            self.reloadData(animated: true, sourceLabel: "已同步外部变更 (#\(newSeq))")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                guard let self, self.changeSeq == newSeq else { return }
                withAnimation(Motion.snappy) {
                    self.lastSyncMessage = nil
                }
            }
        }
        w.start()
        self.watcher = w
    }

    private func registerSystemObservers() {
        let wake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleClockTick(Date())
                self?.reloadData(animated: true)
            }
        }
        let tz = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleClockTick(Date())
                self?.reloadData(animated: true)
            }
        }
        let becameActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isAppActive = true
            }
        }
        let resignedActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isAppActive = false
                self?.store.checkpointWAL()
            }
        }
        let willTerminate = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.store.checkpointWAL()
            }
        }
        observers = [wake, tz, becameActive, resignedActive, willTerminate]
    }

    func revealDatabaseInFinder() {
        store.checkpointWAL()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dbPath)])
    }

    func exportDatabaseBackup() {
        store.checkpointWAL()
        let panel = NSSavePanel()
        panel.title = "备份 Dayring 数据库"
        panel.nameFieldStringValue = "Dayring-backup-\(todayString).sqlite"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let dstURL = panel.url else { return }
        let srcURL = URL(fileURLWithPath: dbPath)
        do {
            if FileManager.default.fileExists(atPath: dstURL.path) {
                try FileManager.default.removeItem(at: dstURL)
            }
            try FileManager.default.copyItem(at: srcURL, to: dstURL)
            showToast("已导出数据库备份")
        } catch {
            showToast("备份失败：\(error.localizedDescription)")
        }
    }
}
