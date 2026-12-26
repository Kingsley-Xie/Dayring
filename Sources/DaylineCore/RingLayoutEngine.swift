import Foundation
import CoreGraphics

public struct RingTrackAssignment: Equatable, Hashable, Sendable {
    public let item: TaskItem
    public let trackIndex: Int

    public init(item: TaskItem, trackIndex: Int) {
        self.item = item
        self.trackIndex = trackIndex
    }
}

public enum RingTarget: Equatable, Hashable, Sendable {
    case routine(RoutineBlock)
    case event(TaskItem, track: Int)
}

public enum RingCenterSource: Equatable, Sendable {
    case hoveredEvent(TaskItem)
    case hoveredRoutine(RoutineBlock)
    case activeEvent(TaskItem)
    case currentRoutine(RoutineBlock)
    case idle
}

public struct RingCenterState: Equatable, Sendable {
    public let source: RingCenterSource
    public let badgeText: String
    public let title: String
    public let subtitle: String
    public let colorKey: String
    public let icon: String
    public let isEvent: Bool
    public let isHovered: Bool
    public let isCompleted: Bool

    public init(
        source: RingCenterSource,
        badgeText: String,
        title: String,
        subtitle: String,
        colorKey: String,
        icon: String,
        isEvent: Bool,
        isHovered: Bool,
        isCompleted: Bool = false
    ) {
        self.source = source
        self.badgeText = badgeText
        self.title = title
        self.subtitle = subtitle
        self.colorKey = colorKey
        self.icon = icon
        self.isEvent = isEvent
        self.isHovered = isHovered
        self.isCompleted = isCompleted
    }
}

public enum RingLayoutEngine {
    public static let minutesPerDay: Double = 1440.0

    /// Natural 24-hour clock angle:
    /// 00:00 at bottom (+90°), 06:00 at left (180°), 12:00 (noon) at top (270°), 18:00 at right (360°).
    /// 00:00–08:00 spans +90° to +210° (120°, exact 1/3 circle).
    public static func angleDegrees(forMinute minute: Double) -> Double {
        (minute / minutesPerDay) * 360.0 + 90.0
    }

    public static func angleRadians(forMinute minute: Double) -> Double {
        angleDegrees(forMinute: minute) * .pi / 180.0
    }

    /// Converts a vector relative to circle center into clockwise minute in `[0, 1440)`.
    public static func minute(forPoint point: CGPoint, center: CGPoint) -> Double {
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let rad = atan2(dy, dx)
        var deg = rad * 180.0 / .pi - 90.0
        while deg < 0 { deg += 360.0 }
        while deg >= 360.0 { deg -= 360.0 }
        return (deg / 360.0) * minutesPerDay
    }

    /// Packs scheduled items (both time-range arcs and point-in-time dots) onto outward concentric tracks.
    public static func assignTracks(
        events: [TaskItem],
        minGapMinutes: Int = 10,
        pointHalfFootprintMinutes: Int = 16
    ) -> [RingTrackAssignment] {
        let scheduled = events
            .filter { $0.hasScheduledTime }
            .sorted { a, b in
                let aStart = a.startMinute ?? 0
                let bStart = b.startMinute ?? 0
                if aStart != bStart { return aStart < bStart }
                let aDur = a.durationMinutes ?? 0
                let bDur = b.durationMinutes ?? 0
                if aDur != bDur { return aDur > bDur }
                return a.title < b.title
            }

        var trackIntervals: [[(start: Int, end: Int)]] = []
        var result: [RingTrackAssignment] = []

        for event in scheduled {
            guard let s = event.startMinute else { continue }
            let occSegments: [(start: Int, end: Int)]
            if event.isPointEvent {
                occSegments = [(max(0, s - pointHalfFootprintMinutes), min(1440, s + pointHalfFootprintMinutes))]
            } else {
                let e = event.endMinute ?? s
                if e < s {
                    occSegments = e > 0 ? [(s, 1440), (0, e)] : [(s, 1440)]
                } else {
                    occSegments = [(s, e)]
                }
            }

            var assignedTrack: Int?
            for (idx, intervals) in trackIntervals.enumerated() {
                let overlaps = occSegments.contains { occ in
                    intervals.contains { existing in
                        !(occ.end + minGapMinutes <= existing.start || occ.start >= existing.end + minGapMinutes)
                    }
                }
                if !overlaps {
                    assignedTrack = idx
                    trackIntervals[idx].append(contentsOf: occSegments)
                    break
                }
            }

            if let track = assignedTrack {
                result.append(RingTrackAssignment(item: event, trackIndex: track))
            } else {
                let newTrack = trackIntervals.count
                trackIntervals.append(occSegments)
                result.append(RingTrackAssignment(item: event, trackIndex: newTrack))
            }
        }
        return result
    }

    public static func maxTrackCount(for assignments: [RingTrackAssignment]) -> Int {
        guard let maxIdx = assignments.map(\.trackIndex).max() else { return 0 }
        return maxIdx + 1
    }

    public static func eventTrackRadius(
        trackIndex: Int,
        baseRadius: CGFloat,
        baseThickness: CGFloat,
        eventThickness: CGFloat,
        baseToEventGap: CGFloat = 10,
        trackGap: CGFloat = 6
    ) -> CGFloat {
        let firstCenter = baseRadius + baseThickness / 2.0 + baseToEventGap + eventThickness / 2.0
        return firstCenter + CGFloat(trackIndex) * (eventThickness + trackGap)
    }

    /// Polar hit-testing against outer event tracks (both arcs & point dots) first, then base routine ring.
    public static func hitTest(
        point: CGPoint,
        center: CGPoint,
        baseRadius: CGFloat,
        baseThickness: CGFloat,
        eventThickness: CGFloat,
        baseToEventGap: CGFloat = 10,
        trackGap: CGFloat = 6,
        tolerance: CGFloat = 4,
        routines: [RoutineBlock],
        tracks: [RingTrackAssignment]
    ) -> RingTarget? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let radius = hypot(dx, dy)
        let m = minute(forPoint: point, center: center)

        let maxTrack = maxTrackCount(for: tracks)
        if maxTrack > 0 {
            for trackIdx in stride(from: maxTrack - 1, through: 0, by: -1) {
                let trackRadius = eventTrackRadius(
                    trackIndex: trackIdx,
                    baseRadius: baseRadius,
                    baseThickness: baseThickness,
                    eventThickness: eventThickness,
                    baseToEventGap: baseToEventGap,
                    trackGap: trackGap
                )
                // Check point-in-time dots by Euclidean distance
                for assignment in tracks where assignment.trackIndex == trackIdx && assignment.item.isPointEvent {
                    guard let s = assignment.item.startMinute else { continue }
                    let rad = angleRadians(forMinute: Double(s))
                    let dotCenter = CGPoint(
                        x: center.x + cos(rad) * trackRadius,
                        y: center.y + sin(rad) * trackRadius
                    )
                    let dist = hypot(point.x - dotCenter.x, point.y - dotCenter.y)
                    if dist <= eventThickness / 2.0 + tolerance + 2.5 {
                        return .event(assignment.item, track: trackIdx)
                    }
                }
                // Check range arcs
                let half = eventThickness / 2.0 + tolerance
                if abs(radius - trackRadius) <= half {
                    for assignment in tracks where assignment.trackIndex == trackIdx && assignment.item.hasTimeRange {
                        if let s = assignment.item.startMinute, let e = assignment.item.endMinute {
                            let hit = (e > s)
                                ? (m >= Double(s) && m <= Double(e))
                                : (m >= Double(s) || m <= Double(e))
                            if hit {
                                return .event(assignment.item, track: trackIdx)
                            }
                        }
                    }
                }
            }
        }

        // Check base routine ring
        let baseHalf = baseThickness / 2.0 + tolerance
        if abs(radius - baseRadius) <= baseHalf {
            for block in routines {
                if block.containsInclusive(minute: m) {
                    return .routine(block)
                }
            }
        }

        return nil
    }

    public static func resolveCenterState(
        nowMinute: Int,
        hovered: RingTarget?,
        routines: [RoutineBlock],
        timedEvents: [TaskItem]
    ) -> RingCenterState {
        if let hovered {
            switch hovered {
            case .event(let item, _):
                return RingCenterState(
                    source: .hoveredEvent(item),
                    badgeText: item.isCompleted ? "已完成" : (isActive(item, at: nowMinute) ? "进行中" : "日程"),
                    title: item.title,
                    subtitle: item.timeDisplayLabel ?? "",
                    colorKey: item.colorKey,
                    icon: item.icon,
                    isEvent: true,
                    isHovered: true,
                    isCompleted: item.isCompleted
                )
            case .routine(let block):
                return RingCenterState(
                    source: .hoveredRoutine(block),
                    badgeText: block.title,
                    title: block.title,
                    subtitle: block.timeRangeLabel,
                    colorKey: block.colorKey,
                    icon: block.icon,
                    isEvent: false,
                    isHovered: true
                )
            }
        }

        let activeEvents = timedEvents.filter { isActive($0, at: nowMinute) }
        if let active = activeEvents.first(where: { !$0.isCompleted }) {
            return RingCenterState(
                source: .activeEvent(active),
                badgeText: active.isCompleted ? "已完成" : "当前进行",
                title: active.title,
                subtitle: active.timeDisplayLabel ?? "",
                colorKey: active.colorKey,
                icon: active.icon,
                isEvent: true,
                isHovered: false,
                isCompleted: active.isCompleted
            )
        }

        if let routine = routines.first(where: { $0.contains(minute: nowMinute) }) {
            return RingCenterState(
                source: .currentRoutine(routine),
                badgeText: routine.title,
                title: routine.title,
                subtitle: routine.timeRangeLabel,
                colorKey: routine.colorKey,
                icon: routine.icon,
                isEvent: false,
                isHovered: false
            )
        }

        return RingCenterState(
            source: .idle,
            badgeText: "",
            title: "",
            subtitle: "",
            colorKey: "rest",
            icon: "clock",
            isEvent: false,
            isHovered: false
        )
    }

    public static func isActive(_ item: TaskItem, at minute: Int) -> Bool {
        if item.hasTimeRange, let s = item.startMinute, let e = item.endMinute {
            return (e > s) ? (minute >= s && minute < e) : (minute >= s || minute < e)
        }
        if item.isPointEvent, let s = item.startMinute, !item.isCompleted {
            return minute >= s && minute < min(1440, s + 15)
        }
        return false
    }

    /// Earliest uncompleted scheduled event whose target minute (end time for ranges, point time for points) is still ahead.
    public static func nextUpcomingEvent(after nowMinute: Int, in timedEvents: [TaskItem]) -> TaskItem? {
        timedEvents
            .filter { !$0.isCompleted && $0.hasScheduledTime && ($0.countdownTargetMinute ?? -1) > nowMinute }
            .sorted { a, b in
                let aStart = a.startMinute ?? 0
                let bStart = b.startMinute ?? 0
                if aStart != bStart { return aStart < bStart }
                return (a.countdownTargetMinute ?? 0) < (b.countdownTargetMinute ?? 0)
            }
            .first
    }
}
