import SwiftUI
import AppKit
import DayringCore

/// True filled annular sector with four crisp, subtle rounded corners (replacing puffy semicircle stroke caps).
struct RoundedAnnularSectorShape: Shape {
    var startDegrees: Double
    var endDegrees: Double
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var cornerRadius: CGFloat = 5.5

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(startDegrees, endDegrees) }
        set {
            startDegrees = newValue.first
            endDegrees = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let spanDeg = endDegrees - startDegrees
        guard spanDeg > 0.25, outerRadius > innerRadius + 1 else { return path }

        let center = CGPoint(x: rect.midX, y: rect.midY)
        let rIn = Double(innerRadius)
        let rOut = Double(outerRadius)
        let thickness = rOut - rIn
        let spanRad = spanDeg * .pi / 180.0
        let arcLenIn = rIn * spanRad

        let cr = max(0.0, min(Double(cornerRadius), thickness * 0.42, arcLenIn * 0.42))

        let dStart = startDegrees * .pi / 180.0
        let dEnd = endDegrees * .pi / 180.0

        let angOffOut = cr / rOut
        let angOffIn = cr / rIn

        func pt(_ r: Double, _ rad: Double) -> CGPoint {
            CGPoint(x: center.x + cos(rad) * r, y: center.y + sin(rad) * r)
        }

        let startOutSide = pt(rOut - cr, dStart)
        let startOutCorner = pt(rOut, dStart)
        let startOutArc = pt(rOut, dStart + angOffOut)

        let endOutCorner = pt(rOut, dEnd)
        let endOutSide = pt(rOut - cr, dEnd)

        let endInSide = pt(rIn + cr, dEnd)
        let endInCorner = pt(rIn, dEnd)
        let endInArc = pt(rIn, dEnd - angOffIn)

        let startInCorner = pt(rIn, dStart)
        let startInSide = pt(rIn + cr, dStart)

        path.move(to: startOutSide)
        path.addQuadCurve(to: startOutArc, control: startOutCorner)
        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .radians(dStart + angOffOut),
            endAngle: .radians(dEnd - angOffOut),
            clockwise: false
        )
        path.addQuadCurve(to: endOutSide, control: endOutCorner)
        path.addLine(to: endInSide)
        path.addQuadCurve(to: endInArc, control: endInCorner)
        path.addArc(
            center: center,
            radius: innerRadius,
            startAngle: .radians(dEnd - angOffIn),
            endAngle: .radians(dStart + angOffIn),
            clockwise: true
        )
        path.addQuadCurve(to: startInSide, control: startInCorner)
        path.closeSubpath()
        return path
    }
}

/// Crisp equilateral triangle pointing radially outward toward the current moment segment.
private struct TimeTrianglePointer: View {
    let minute: Double
    let innerRadius: CGFloat
    let scale: CGFloat

    var body: some View {
        let angleRad = RingLayoutEngine.angleRadians(forMinute: minute)
        GeometryReader { geo in
            let cx = geo.size.width / 2.0
            let cy = geo.size.height / 2.0

            let tipR = innerRadius + 1.5
            let baseR = innerRadius - 7.5 * scale
            let halfBase = Double(4.6 * scale)
            let perpX = -sin(angleRad)
            let perpY = cos(angleRad)

            let tip = CGPoint(x: cx + cos(angleRad) * tipR, y: cy + sin(angleRad) * tipR)
            let baseCenter = CGPoint(x: cx + cos(angleRad) * baseR, y: cy + sin(angleRad) * baseR)
            let left = CGPoint(x: baseCenter.x + perpX * halfBase, y: baseCenter.y + perpY * halfBase)
            let right = CGPoint(x: baseCenter.x - perpX * halfBase, y: baseCenter.y - perpY * halfBase)

            Path { p in
                p.move(to: tip)
                p.addLine(to: left)
                p.addLine(to: right)
                p.closeSubpath()
            }
            .fill(Palette.accentWarm)
        }
        .allowsHitTesting(false)
    }
}

private enum RoutineHandleSide {
    case start
    case end
}

private struct RoutineBodyDragState {
    let blockID: UUID
    let duration: Int
    let origStart: Int
    let origEnd: Int
    var lastPointerMinute: Double
    var accumulatedDelta: Double
    let freeBefore: Int
    let freeAfter: Int
    var currentStart: Int
    var currentEnd: Int
    let lease: UUID
}

private struct RoutineHandleDragState {
    let blockID: UUID
    let side: RoutineHandleSide
    let origBlockStart: Int
    let origBlockDur: Int
    let coupledNeighborID: UUID?
    let origNeighborStart: Int
    let origNeighborDur: Int
    var lastPointerMinute: Double
    var accumulatedDelta: Double
    let minDelta: Int
    let maxDelta: Int
    let lease: UUID
}

private struct EventDragState {
    let item: TaskItem
    let grabOffsetMinute: Double
    let duration: Int
    let origStart: Int
    let origEnd: Int?
    var currentStart: Int
    var currentEnd: Int?
    let lease: UUID
}

private struct RingMiddleDragMonitorView: NSViewRepresentable {
    let isEnabled: Bool
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: () -> Void

    final class FlippedPassthroughView: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isEnabled: isEnabled, onScrubChanged: onScrubChanged, onScrubEnded: onScrubEnded)
    }

    func makeNSView(context: Context) -> FlippedPassthroughView {
        let v = FlippedPassthroughView(frame: .zero)
        context.coordinator.hostView = v
        context.coordinator.installMonitor()
        return v
    }

    func updateNSView(_ nsView: FlippedPassthroughView, context: Context) {
        context.coordinator.hostView = nsView
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onScrubChanged = onScrubChanged
        context.coordinator.onScrubEnded = onScrubEnded
        if !isEnabled && context.coordinator.isDragging {
            context.coordinator.isDragging = false
            onScrubEnded()
        }
    }

    final class Coordinator {
        weak var hostView: NSView?
        var isEnabled: Bool
        var onScrubChanged: (Double) -> Void
        var onScrubEnded: () -> Void
        var isDragging: Bool = false
        private var monitor: Any?

        init(isEnabled: Bool, onScrubChanged: @escaping (Double) -> Void, onScrubEnded: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.onScrubChanged = onScrubChanged
            self.onScrubEnded = onScrubEnded
        }

        func installMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseDragged, .otherMouseUp]) { [weak self] event in
                guard let self else { return event }
                guard self.isEnabled, let view = self.hostView else {
                    if self.isDragging {
                        self.isDragging = false
                        DispatchQueue.main.async { self.onScrubEnded() }
                    }
                    return event
                }

                switch event.type {
                case .otherMouseDown:
                    guard event.buttonNumber == 2, event.window === view.window else { return event }
                    let pt = view.convert(event.locationInWindow, from: nil)
                    let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                    let m = RingLayoutEngine.minute(forPoint: pt, center: center)
                    self.isDragging = true
                    DispatchQueue.main.async { self.onScrubChanged(m) }
                    return nil

                case .otherMouseDragged:
                    guard self.isDragging else { return event }
                    if (NSEvent.pressedMouseButtons & (1 << 2)) == 0 {
                        self.isDragging = false
                        DispatchQueue.main.async { self.onScrubEnded() }
                        return event
                    }
                    let pt = view.convert(event.locationInWindow, from: nil)
                    let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                    let m = RingLayoutEngine.minute(forPoint: pt, center: center)
                    DispatchQueue.main.async { self.onScrubChanged(m) }
                    return nil

                case .otherMouseUp:
                    guard self.isDragging, event.buttonNumber == 2 else { return event }
                    self.isDragging = false
                    DispatchQueue.main.async { self.onScrubEnded() }
                    return nil

                default:
                    return event
                }
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

struct SpinDayTrackSnapshot: Identifiable {
    enum Role {
        case departing
        case intermediate
        case arriving
    }
    let id: String
    let dayOffsetFromToday: Int
    let role: Role
    let assignments: [RingTrackAssignment]
}

@MainActor
final class EarthDateSpinController: ObservableObject {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var liveMinute: Double = 0
    @Published private(set) var liveDayOffsetFromToday: Int? = nil
    @Published private(set) var continuousDayOffset: Double = 0
    @Published private(set) var spinDirection: Double = 1.0
    @Published private(set) var daySnapshots: [SpinDayTrackSnapshot] = []
    @Published private(set) var liveTitle: String = ""
    @Published private(set) var liveTitleIsEvent: Bool = false
    @Published private(set) var liveTitleColorKey: String = "rest"

    var maxTrackCount: Int {
        daySnapshots.map { RingLayoutEngine.maxTrackCount(for: $0.assignments) }.max() ?? 1
    }

    weak var spaceMotion: SpaceMotionState? = nil

    private var routinesSnapshot: [RoutineBlock] = []
    private var lastTitleChangeTime: TimeInterval = 0
    private var soundEnabled: Bool = true
    private var activeSpinLaps: Double = 1.0
    private var isSpinning: Bool = false
    private var startTime: TimeInterval = 0
    private var duration: TimeInterval = 1.6
    private var baseMinute: Double = 0
    private var startOffset: Double = 0
    private var targetOffset: Double = 0
    private var startVelocity: Double = 0
    private var currentOffset: Double = 0
    private var currentVelocity: Double = 0
    private var startDayOffsetFromToday: Double = 0
    private var targetDayOffsetFromToday: Int = 0
    private var starAngleOrigin: Double = 0
    private nonisolated(unsafe) var frameTimer: Timer? = nil

    private let starRatio: Double = 0.42
    private var radPerMinute: Double { (2.0 * .pi / 1440.0) * starRatio }

    func handleDateChange(
        from oldDate: String,
        to newDate: String,
        todayString: String,
        currentMinute: Double,
        routines: [RoutineBlock],
        soundEnabled: Bool,
        assignmentsForDate: (String) -> [RingTrackAssignment]
    ) {
        guard oldDate != newDate else { return }
        let stepDays = DateFormatting.daysBetween(oldDate, newDate) ?? 0
        guard stepDays != 0 else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let oldTodayOffset = DateFormatting.daysBetween(todayString, oldDate) ?? 0
        let newTodayOffset = DateFormatting.daysBetween(todayString, newDate) ?? 0
        routinesSnapshot = routines
        self.soundEnabled = soundEnabled
        if !soundEnabled {
            SoundFeedback.stopTimeJumpLoop()
        }

        if !isSpinning {
            baseMinute = currentMinute
            currentOffset = 0
            currentVelocity = 0
            startDayOffsetFromToday = Double(oldTodayOffset)
            starAngleOrigin = spaceMotion?.angleRadians ?? 0
        } else {
            startDayOffsetFromToday = continuousDayOffset
            starAngleOrigin = (spaceMotion?.angleRadians ?? 0) - currentOffset * radPerMinute
        }

        let startDayInt = Int(startDayOffsetFromToday.rounded())
        let direction: Double = (newTodayOffset >= startDayInt) ? 1.0 : -1.0
        spinDirection = direction
        continuousDayOffset = startDayOffsetFromToday

        // Snapshot departing / intermediate / arriving days (omitting empty blank days!)
        var snapshots: [SpinDayTrackSnapshot] = []
        let departingDate = DateFormatting.addingDays(startDayInt, to: todayString)
        let departingItems = assignmentsForDate(departingDate)
        if !departingItems.isEmpty {
            snapshots.append(
                SpinDayTrackSnapshot(
                    id: "dep-\(startDayInt)",
                    dayOffsetFromToday: startDayInt,
                    role: .departing,
                    assignments: departingItems
                )
            )
        }

        let span = newTodayOffset - startDayInt
        if abs(span) > 1 {
            let stepSign = span > 0 ? 1 : -1
            let allIntermediate: [Int] = Array(stride(from: startDayInt + stepSign, to: newTodayOffset, by: stepSign))
            let sampledIntermediate: [Int]
            if allIntermediate.count > 12 {
                sampledIntermediate = (0..<12).map { idx in
                    let pos = Int((Double(idx) / 11.0 * Double(allIntermediate.count - 1)).rounded())
                    return allIntermediate[pos]
                }
            } else {
                sampledIntermediate = allIntermediate
            }
            var seen = Set<Int>()
            for dOff in sampledIntermediate where seen.insert(dOff).inserted {
                let dStr = DateFormatting.addingDays(dOff, to: todayString)
                let items = assignmentsForDate(dStr)
                if !items.isEmpty {
                    snapshots.append(
                        SpinDayTrackSnapshot(
                            id: "mid-\(dOff)",
                            dayOffsetFromToday: dOff,
                            role: .intermediate,
                            assignments: items
                        )
                    )
                }
            }
        }

        if newTodayOffset != startDayInt {
            let arrivingItems = assignmentsForDate(newDate)
            if !arrivingItems.isEmpty {
                snapshots.append(
                    SpinDayTrackSnapshot(
                        id: "arr-\(newTodayOffset)",
                        dayOffsetFromToday: newTodayOffset,
                        role: .arriving,
                        assignments: arrivingItems
                    )
                )
            }
        }
        daySnapshots = snapshots

        let rawTarget = isSpinning ? (targetOffset + Double(stepDays) * 1440.0) : (Double(stepDays) * 1440.0)
        let desiredLaps = max(-5, min(5, Int(((rawTarget - currentOffset) / 1440.0).rounded())))
        let nearestLap = (currentOffset / 1440.0).rounded() * 1440.0
        let cappedTarget = nearestLap + Double(desiredLaps) * 1440.0

        let laps = max(0.35, abs(cappedTarget - currentOffset) / 1440.0)
        activeSpinLaps = laps
        startTime = now
        duration = 1.15 + 0.46 * laps // Monumental planetary inertia: 1d≈1.61s, 2d≈2.07s, 3d≈2.53s, 5d≈3.45s
        if soundEnabled {
            let shortBlend = max(0.0, min(1.0, (laps - 1.0) / 2.0))
            let baseRate = 1.0 - 0.18 * shortBlend
            SoundFeedback.startTimeJumpLoop(initialRate: baseRate)
        }
        startOffset = currentOffset
        targetOffset = cappedTarget
        startVelocity = currentVelocity
        targetDayOffsetFromToday = newTodayOffset
        isSpinning = true
        isActive = true
        liveMinute = baseMinute + currentOffset
        liveDayOffsetFromToday = Int(startDayOffsetFromToday.rounded())

        let initialMinuteInt = ((Int(liveMinute.rounded()) % 1440) + 1440) % 1440
        let initialDayInt = Int(startDayOffsetFromToday.rounded())
        let initialEvents = daySnapshots.first(where: { $0.dayOffsetFromToday == initialDayInt })?.assignments.map(\.item) ?? []
        let initialCenter = RingLayoutEngine.resolveCenterState(
            nowMinute: initialMinuteInt,
            hovered: nil,
            routines: routinesSnapshot,
            timedEvents: initialEvents
        )
        liveTitle = initialCenter.title.isEmpty ? "今日" : initialCenter.title
        liveTitleIsEvent = initialCenter.isEvent
        liveTitleColorKey = initialCenter.colorKey
        lastTitleChangeTime = now

        startTimerIfNeeded()
    }

    func cancel() {
        stopTimer()
        isSpinning = false
        isActive = false
        currentOffset = 0
        targetOffset = 0
        currentVelocity = 0
        startVelocity = 0
        liveDayOffsetFromToday = nil
        daySnapshots = []
        liveTitle = ""
        liveTitleIsEvent = false
        liveTitleColorKey = "rest"
        spaceMotion?.angularVelocity = 0
        SoundFeedback.stopTimeJumpLoop()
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
        guard isSpinning else {
            stopTimer()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let t = min(1.0, max(0.0, (now - startTime) / max(0.001, duration)))
        let delta = targetOffset - startOffset
        let t2 = t * t
        let t3 = t2 * t
        let t4 = t3 * t
        let t5 = t4 * t

        // Quintic Hermite: zero initial/final acceleration & C¹ velocity continuity across rapid clicks
        let hPos = 10.0 * t3 - 15.0 * t4 + 6.0 * t5
        let hVel = t - 6.0 * t3 + 8.0 * t4 - 3.0 * t5
        currentOffset = startOffset + delta * hPos + (startVelocity * duration) * hVel

        let dhPos = 30.0 * t2 - 60.0 * t3 + 30.0 * t4
        let dhVel = 1.0 - 18.0 * t2 + 32.0 * t3 - 15.0 * t4
        currentVelocity = (delta / duration) * dhPos + startVelocity * dhVel

        liveMinute = baseMinute + currentOffset
        let interpDay = startDayOffsetFromToday + (Double(targetDayOffsetFromToday) - startDayOffsetFromToday) * hPos
        continuousDayOffset = interpDay
        let dayInt = Int(interpDay.rounded())
        liveDayOffsetFromToday = dayInt

        let minuteInt = ((Int(liveMinute.rounded()) % 1440) + 1440) % 1440
        let dayEvents = daySnapshots.first(where: { $0.dayOffsetFromToday == dayInt })?.assignments.map(\.item) ?? []
        let resolved = RingLayoutEngine.resolveCenterState(
            nowMinute: minuteInt,
            hovered: nil,
            routines: routinesSnapshot,
            timedEvents: dayEvents
        )
        let candidateTitle = resolved.title.isEmpty ? "今日" : resolved.title
        let minHold: TimeInterval = {
            if t >= 0.90 { return 0.0 }
            if resolved.isEvent { return 0.11 }
            if abs(currentVelocity) >= 1800 { return 0.19 }
            return 0.09
        }()
        if candidateTitle != liveTitle && (now - lastTitleChangeTime) >= minHold {
            liveTitle = candidateTitle
            liveTitleIsEvent = resolved.isEvent
            liveTitleColorKey = resolved.colorKey
            lastTitleChangeTime = now
        }

        spaceMotion?.angleRadians = starAngleOrigin + currentOffset * radPerMinute
        spaceMotion?.angularVelocity = currentVelocity * radPerMinute

        if soundEnabled && t < 1.0 {
            let shortBlend = max(0.0, min(1.0, (activeSpinLaps - 1.0) / 2.0))
            let baseRate = 1.0 - 0.18 * shortBlend
            let maxRate = 1.0 + 0.18 * shortBlend
            let refVel = 1550.0 + 550.0 * shortBlend
            let speedNorm = min(1.0, abs(currentVelocity) / refVel)
            let pitchRampSpan = 0.25 + 0.75 * shortBlend
            let pitchNorm = wipeSmoothstep(0.0, pitchRampSpan, speedNorm)
            let rate = baseRate + (maxRate - baseRate) * pitchNorm
            SoundFeedback.updateTimeJump(progress: t, speedNorm: speedNorm, rate: rate)
        }

        if t >= 1.0 {
            stopTimer()
            isSpinning = false
            isActive = false
            currentOffset = 0
            targetOffset = 0
            currentVelocity = 0
            startVelocity = 0
            liveDayOffsetFromToday = nil
            daySnapshots = []
            liveTitle = ""
            liveTitleIsEvent = false
            liveTitleColorKey = "rest"
            spaceMotion?.angularVelocity = 0
            if soundEnabled {
                SoundFeedback.finishTimeJumpGracefully()
            } else {
                SoundFeedback.stopTimeJumpLoop()
            }
        }
    }

    deinit {
        frameTimer?.invalidate()
    }
}

struct DayRingChart: View {
    @ObservedObject var state: AppState
    @ObservedObject var transition: EarthTransitionState
    @StateObject private var spinController = EarthDateSpinController()
    @State private var introProgress: Double = 0.0
    @State private var draggingHandle: RoutineHandleSide? = nil
    @State private var handleDragState: RoutineHandleDragState? = nil
    @State private var routineBodyDrag: RoutineBodyDragState? = nil
    @State private var eventDrag: EventDragState? = nil
    @State private var middleDragMinute: Double? = nil
    @State private var lastMiddleDragMinute: Double? = nil
    @State private var hoverPointerMinute: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2.0, y: geo.size.height / 2.0)
            let scaleFactor = max(0.85, min(1.55, side / 420.0))

            let assignments = state.trackAssignments
            let maxTracks = max(1, RingLayoutEngine.maxTrackCount(for: assignments))
            let onEarth = state.earthModeEnabled
            let effectiveMaxTracks = (onEarth && spinController.isActive) ? max(maxTracks, spinController.maxTrackCount) : maxTracks

            let baseThickness = max(24, min(42, side * 0.068))
            let eventThickness = max(13, min(22, side * 0.036))
            let baseToEventGap = max(8, side * 0.024)
            let trackGap = max(5, side * 0.014)

            let outerAllowance = baseThickness / 2.0 + baseToEventGap + CGFloat(max(effectiveMaxTracks, 2)) * (eventThickness + trackGap) + 22 * scaleFactor
            let baseRadius = max(88, side / 2.0 - outerAllowance)
            let cardinalOuterRadius = baseRadius - baseThickness / 2.0 - 15 * scaleFactor

            let visualGapDeg = atan2(3.6 * scaleFactor, Double(baseRadius)) * 180.0 / .pi
            let routineHalfGapDeg = visualGapDeg / 2.0

            let isEditing = state.isEditingRoutine
            let earthSphereRadius = cardinalOuterRadius + 3.0 * scaleFactor
            let activeHover = (isEditing || eventDrag != nil) ? nil : state.effectiveRingFocusTarget
            let hasHover = activeHover != nil
            let centerState = state.centerState

            let isWiping = transition.isTransitioning

            ZStack {
                // Background tap catcher to clear clicked ring inspection
                if !isEditing && state.inspectedRingTarget != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            state.clearInspectedRingTarget()
                        }
                }

                // Global middle-mouse drag monitor (works even outside the ring & canvas in Earth Mode!)
                RingMiddleDragMonitorView(
                    isEnabled: onEarth && !isEditing && !isWiping,
                    onScrubChanged: { m in
                        if spinController.isActive {
                            spinController.cancel()
                        }
                        if let prev = lastMiddleDragMinute {
                            let d = shortestCircularDelta(from: prev, to: m)
                            state.spaceMotion.angleRadians += d * (2.0 * .pi / 1440.0) * 0.35
                        }
                        lastMiddleDragMinute = m
                        middleDragMinute = m
                    },
                    onScrubEnded: {
                        lastMiddleDragMinute = nil
                        middleDragMinute = nil
                        state.spaceMotion.angularVelocity = 0
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)

                // Act 2: 3D Earth Day-Night Terminator globe spinning & zooming up from a pinpoint dot
                if isWiping {
                    if transition.earthOpacity > 0.001 {
                        let earthCanvasDiameter = (earthSphereRadius / 0.80) * 2.0
                        let earthTargetMinute = resolveEarthTargetMinute(activeHover: activeHover)
                        EarthGlobeView(
                            targetMinute: earthTargetMinute,
                            lightSpeed: .idleReturn,
                            isDirectDriven: false,
                            viewLonOffsetRad: transition.earthSpinLonOffsetRad,
                            latitudeDeg: state.earthLatitude,
                            longitudeDeg: state.earthLongitude,
                            showBeacon: state.earthShowBeacon,
                            isAppActive: state.isAppActive,
                            isTransitioning: true
                        )
                        .frame(width: earthCanvasDiameter, height: earthCanvasDiameter)
                        .scaleEffect(transition.earthScale)
                        .opacity(transition.earthOpacity)
                        .allowsHitTesting(false)
                    }
                } else if onEarth {
                    let earthCanvasDiameter = (earthSphereRadius / 0.80) * 2.0
                    let earthTargetMinute = resolveEarthTargetMinute(activeHover: activeHover)
                    let earthLightSpeed: EarthLightSpeed = {
                        if middleDragMinute != nil || eventDrag != nil || routineBodyDrag != nil {
                            return .directScrub
                        }
                        if state.hoveredRingTarget != nil || state.effectiveInspectedTarget != nil {
                            return .gentleGlide
                        }
                        return .idleReturn
                    }()

                    EarthGlobeView(
                        targetMinute: spinController.isActive ? spinController.liveMinute : earthTargetMinute,
                        lightSpeed: earthLightSpeed,
                        isDirectDriven: spinController.isActive,
                        viewLonOffsetRad: 0.0,
                        latitudeDeg: state.earthLatitude,
                        longitudeDeg: state.earthLongitude,
                        showBeacon: state.earthShowBeacon,
                        isAppActive: state.isAppActive,
                        isTransitioning: false
                    )
                    .frame(width: earthCanvasDiameter, height: earthCanvasDiameter)
                    .allowsHitTesting(false)
                }

                // Full-circle whisper track visible only during direct-manipulation routine edit mode
                if isEditing && !isWiping {
                    Circle()
                        .stroke(onEarth ? Color.white.opacity(0.11) : Palette.recessed, lineWidth: baseThickness)
                        .frame(width: baseRadius * 2, height: baseRadius * 2)
                        .contentShape(Circle())
                        .onTapGesture { location in
                            insertRoutineInGapIfEmpty(at: location, center: center, baseRadius: baseRadius, baseThickness: baseThickness)
                        }
                        .transition(.opacity)
                }

                // Act 1 (faster clockwise exit): Cardinal markers with atomic per-tick, per-numeral & Sun/Moon fade
                if isWiping {
                    if transition.clockTicksExit < 0.999 {
                        cardinalMarks(
                            outerRadius: cardinalOuterRadius,
                            center: center,
                            scale: scaleFactor,
                            forEarth: false,
                            wipeExit: transition.clockTicksExit
                        )
                    }
                } else if !onEarth {
                    cardinalMarks(outerRadius: cardinalOuterRadius, center: center, scale: scaleFactor, forEarth: false)
                }

                // Inner Default 24h Routine Ring (true vector per-block sweep from nearest natural seam to 12:00 — zero slicing!)
                if isWiping {
                    let originMin = naturalRoutineSweepOriginMinute
                    if transition.clockRoutinesExit < 0.999 {
                        routineBlocksLayer(
                            forEarth: false,
                            isEditing: false,
                            eventDragActive: false,
                            activeHover: nil,
                            hasHover: false,
                            centerState: centerState,
                            center: center,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            routineHalfGapDeg: routineHalfGapDeg,
                            scaleFactor: scaleFactor,
                            wipeExit: transition.clockRoutinesExit,
                            wipeEnter: 1.0,
                            sweepOriginMinute: originMin
                        )
                        .allowsHitTesting(false)
                    }

                    if transition.earthRoutinesEnter > 0.001 {
                        routineBlocksLayer(
                            forEarth: true,
                            isEditing: false,
                            eventDragActive: false,
                            activeHover: nil,
                            hasHover: false,
                            centerState: centerState,
                            center: center,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            routineHalfGapDeg: routineHalfGapDeg,
                            scaleFactor: scaleFactor,
                            wipeExit: 0.0,
                            wipeEnter: transition.earthRoutinesEnter,
                            sweepOriginMinute: originMin
                        )
                        .allowsHitTesting(false)
                    }
                } else {
                    routineBlocksLayer(
                        forEarth: onEarth,
                        isEditing: isEditing,
                        eventDragActive: eventDrag != nil,
                        activeHover: activeHover,
                        hasHover: hasHover,
                        centerState: centerState,
                        center: center,
                        baseRadius: baseRadius,
                        baseThickness: baseThickness,
                        routineHalfGapDeg: routineHalfGapDeg,
                        scaleFactor: scaleFactor
                    )
                }

                // Direct-manipulation radial drag handles on selected routine block
                if isEditing, let selectedID = state.selectedRoutineID,
                   let selectedBlock = state.routineBlocks.first(where: { $0.id == selectedID }) {
                    let sMin = (routineBodyDrag?.blockID == selectedID ? routineBodyDrag?.currentStart : nil) ?? selectedBlock.startMinute
                    let eMin = (routineBodyDrag?.blockID == selectedID ? routineBodyDrag?.currentEnd : nil) ?? selectedBlock.endMinute

                    routineDragHandle(
                        for: selectedBlock,
                        side: .start,
                        minute: sMin,
                        center: center,
                        baseRadius: baseRadius,
                        scale: scaleFactor
                    )
                    routineDragHandle(
                        for: selectedBlock,
                        side: .end,
                        minute: eMin,
                        center: center,
                        baseRadius: baseRadius,
                        scale: scaleFactor
                    )
                }

                // Outer Concentric Active Event Rings (time-lapse orbital stream during Earth date spins & 3-act transitions!)
                if isWiping {
                    if transition.clockEventsExit < 0.999 {
                        orbitalTransitionEvents(
                            assignments: assignments,
                            enterU: 1.0,
                            exitV: transition.clockEventsExit,
                            dir: 1.0,
                            center: center,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            eventThickness: eventThickness,
                            baseToEventGap: baseToEventGap,
                            trackGap: trackGap,
                            scaleFactor: scaleFactor
                        )
                    }
                    if transition.earthEventsEnter > 0.001 {
                        orbitalTransitionEvents(
                            assignments: assignments,
                            enterU: transition.earthEventsEnter,
                            exitV: 0.0,
                            dir: 1.0,
                            center: center,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            eventThickness: eventThickness,
                            baseToEventGap: baseToEventGap,
                            trackGap: trackGap,
                            scaleFactor: scaleFactor
                        )
                    }
                } else if onEarth && spinController.isActive {
                    timeLapseOrbitalEvents(
                        center: center,
                        baseRadius: baseRadius,
                        baseThickness: baseThickness,
                        eventThickness: eventThickness,
                        baseToEventGap: baseToEventGap,
                        trackGap: trackGap,
                        scaleFactor: scaleFactor
                    )
                } else {
                    ForEach(Array(assignments.enumerated()), id: \.element.item.id) { idx, assignment in
                        let item = assignment.item
                        let track = assignment.trackIndex
                        let radius = RingLayoutEngine.eventTrackRadius(
                            trackIndex: track,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            eventThickness: eventThickness,
                            baseToEventGap: baseToEventGap,
                            trackGap: trackGap
                        )
                        let isDraggingThis = (eventDrag?.item.id == item.id)
                        let effStart = isDraggingThis ? (eventDrag?.currentStart ?? (item.startMinute ?? 0)) : (item.startMinute ?? 0)
                        let effEnd = isDraggingThis ? eventDrag?.currentEnd : item.endMinute

                        let isHovered = !isEditing && (isDraggingThis || activeHover == .event(item, track: track))
                        let isInspected: Bool = {
                            guard !isEditing, !isDraggingThis,
                                  case .event(let insp, _) = state.effectiveInspectedTarget else { return false }
                            return insp.id == item.id
                        }()
                        let isActiveNow = !isEditing && !isDraggingThis && state.isViewingToday && RingLayoutEngine.isActive(item, at: state.currentMinute)
                        let vivid = Palette.eventColor(for: item.colorKey)
                        let baseAlpha: Double = item.isCompleted ? 0.36 : 0.96
                        let effectiveOpacity: Double = isEditing
                            ? 0.1
                            : (eventDrag != nil
                                ? (isDraggingThis ? 1.0 : 0.25)
                                : (hasHover ? ((isHovered || isInspected) ? 1.0 : 0.25) : baseAlpha))

                        if item.isPointEvent {
                            let rad = RingLayoutEngine.angleRadians(forMinute: Double(effStart))
                            let dx = center.x + cos(rad) * radius
                            let dy = center.y + sin(rad) * radius
                            let dotSize = eventThickness + (isInspected ? 5.5 : (isHovered ? 4.5 : (isActiveNow ? 1.5 : 0)))

                            ZStack {
                                if isInspected {
                                    Circle()
                                        .stroke(onEarth ? Color.white.opacity(0.92) : vivid.opacity(0.50), lineWidth: 1.8)
                                        .frame(width: dotSize + 7, height: dotSize + 7)
                                        .allowsHitTesting(false)
                                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                                }
                                Circle()
                                    .fill(vivid)
                                    .overlay(
                                        Circle()
                                            .fill(Color.white.opacity(isInspected ? (onEarth ? 0.20 : 0.14) : 0))
                                    )
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white.opacity(isInspected ? 0.90 : 0), lineWidth: 1.2)
                                    )
                                    .frame(width: dotSize, height: dotSize)
                                    .contentShape(Circle())
                                    .onTapGesture {
                                        if !isEditing {
                                            state.toggleInspectEvent(item, track: track)
                                        }
                                    }
                                    .gesture(isEditing ? nil : eventRingDragGesture(for: item, center: center))
                            }
                            .shadow(
                                color: vivid.opacity(isInspected ? (onEarth ? 0.72 : 0.50) : (isHovered ? 0.44 : 0.20)),
                                radius: isInspected ? 14 : (isHovered ? 10 : 4),
                                x: 0,
                                y: 2
                            )
                            .scaleEffect(max(0.01, introProgress))
                            .position(x: dx, y: dy)
                            .opacity(effectiveOpacity)
                            .allowsHitTesting(!isEditing)
                            .animation(Motion.ringHover, value: isHovered)
                            .animation(Motion.ringHover, value: isInspected)
                            .animation(Motion.ringHover, value: hasHover)
                            .animation(Motion.ringIntro.delay(0.08 + Double(idx) * 0.03), value: introProgress)
                        } else {
                            let eVal = effEnd ?? ((effStart + 60) % 1440)
                            let effDur = (eVal > effStart) ? (eVal - effStart) : (1440 - effStart + eVal)
                            let rawStart = RingLayoutEngine.angleDegrees(forMinute: Double(effStart))
                            let rawEnd = rawStart + (Double(effDur) / 1440.0) * 360.0
                            let span = rawEnd - rawStart
                            let inset = min(0.8, max(0, (span - 1.5) / 2.0))
                            let startDeg = rawStart + inset
                            let endDeg = max(startDeg + 0.6, rawEnd - inset)
                            let animatedEnd = startDeg + max(0.3, (endDeg - startDeg) * introProgress)
                            let expand: CGFloat = isInspected ? 3.2 : (isHovered ? 2.4 : (isActiveNow ? 0.6 : 0))
                            let sector = RoundedAnnularSectorShape(
                                startDegrees: startDeg,
                                endDegrees: animatedEnd,
                                innerRadius: radius - eventThickness / 2.0 - expand,
                                outerRadius: radius + eventThickness / 2.0 + expand,
                                cornerRadius: 3.5 * scaleFactor
                            )

                            ZStack {
                                if isInspected {
                                    RoundedAnnularSectorShape(
                                        startDegrees: startDeg - 0.5,
                                        endDegrees: animatedEnd + 0.5,
                                        innerRadius: radius - eventThickness / 2.0 - expand - 2.6,
                                        outerRadius: radius + eventThickness / 2.0 + expand + 2.6,
                                        cornerRadius: 4.8 * scaleFactor
                                    )
                                    .stroke(onEarth ? Color.white.opacity(0.45) : vivid.opacity(0.36), lineWidth: 1.4)
                                    .allowsHitTesting(false)
                                    .transition(.opacity)
                                }
                                sector
                                    .fill(vivid)
                                    .overlay(
                                        sector
                                            .fill(Color.white.opacity(isInspected ? (onEarth ? 0.18 : 0.12) : 0))
                                            .allowsHitTesting(false)
                                    )
                                    .overlay(
                                        sector
                                            .stroke(
                                                onEarth ? Color.white.opacity(isInspected ? 0.92 : 0) : Color.white.opacity(isInspected ? 0.85 : 0),
                                                lineWidth: 1.5
                                            )
                                            .allowsHitTesting(false)
                                    )
                                    .contentShape(sector)
                                    .onTapGesture {
                                        if !isEditing {
                                            state.toggleInspectEvent(item, track: track)
                                        }
                                    }
                                    .gesture(isEditing ? nil : eventRingDragGesture(for: item, center: center))
                            }
                            .shadow(
                                color: vivid.opacity(isInspected ? (onEarth ? 0.68 : 0.46) : (isHovered ? 0.36 : (isActiveNow && !item.isCompleted ? 0.20 : 0.08))),
                                radius: isInspected ? 14 : (isHovered ? 10 : 3),
                                x: 0,
                                y: 1.5
                            )
                            .opacity(effectiveOpacity)
                            .allowsHitTesting(!isEditing)
                            .animation(Motion.ringHover, value: isHovered)
                            .animation(Motion.ringHover, value: isInspected)
                            .animation(Motion.ringHover, value: hasHover)
                            .animation(Motion.ringIntro.delay(0.06 + Double(idx) * 0.03), value: introProgress)
                        }
                    }
                }

                // Outer-ring small event title annotations (strictly outside outer event tracks!)
                if isWiping {
                    if transition.clockEventLabelsAlpha > 0.01 {
                        outerEventTitleLabels(
                            assignments: assignments,
                            center: center,
                            viewSize: geo.size,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            eventThickness: eventThickness,
                            baseToEventGap: baseToEventGap,
                            trackGap: trackGap,
                            scaleFactor: scaleFactor,
                            onEarth: false,
                            activeHover: nil,
                            hasHover: false,
                            extraOpacity: transition.clockEventLabelsAlpha
                        )
                    }
                    if transition.earthEventLabelsAlpha > 0.01 {
                        outerEventTitleLabels(
                            assignments: assignments,
                            center: center,
                            viewSize: geo.size,
                            baseRadius: baseRadius,
                            baseThickness: baseThickness,
                            eventThickness: eventThickness,
                            baseToEventGap: baseToEventGap,
                            trackGap: trackGap,
                            scaleFactor: scaleFactor,
                            onEarth: true,
                            activeHover: nil,
                            hasHover: false,
                            extraOpacity: transition.earthEventLabelsAlpha
                        )
                    }
                } else if !isEditing && eventDrag == nil && !(onEarth && spinController.isActive) {
                    outerEventTitleLabels(
                        assignments: assignments,
                        center: center,
                        viewSize: geo.size,
                        baseRadius: baseRadius,
                        baseThickness: baseThickness,
                        eventThickness: eventThickness,
                        baseToEventGap: baseToEventGap,
                        trackGap: trackGap,
                        scaleFactor: scaleFactor,
                        onEarth: onEarth,
                        activeHover: activeHover,
                        hasHover: hasHover,
                        extraOpacity: 1.0
                    )
                    .transition(.opacity)
                }

                // Current moment triangle pointer (hidden while editing routine or dragging events)
                if state.isViewingToday && !isEditing && eventDrag == nil {
                    TimeTrianglePointer(
                        minute: state.currentFractionalMinute,
                        innerRadius: baseRadius - baseThickness / 2.0 - 2,
                        scale: scaleFactor
                    )
                    .opacity(isWiping ? max(transition.clockPointerAlpha, transition.earthPointerAlpha) : 1.0)
                    .animation(.linear(duration: 0.9), value: state.currentFractionalMinute)
                }

                // Pure Typographic Center Readout (Act 1 rotates & fades out; Act 3 swirls & fades in!)
                if isWiping {
                    ZStack {
                        if transition.clockCenterExit < 0.999 {
                            centerReadout(
                                centerState: centerState,
                                diameter: max(112, (cardinalOuterRadius - 32 * scaleFactor) * 2),
                                earthSphereRadius: earthSphereRadius,
                                scale: scaleFactor,
                                forEarth: false
                            )
                            .rotationEffect(.degrees(46.0 * transition.clockCenterExit))
                            .scaleEffect(1.0 - 0.36 * transition.clockCenterExit)
                            .opacity(1.0 - transition.clockCenterExit)
                        }

                        if transition.earthCenterEnter > 0.001 {
                            centerReadout(
                                centerState: centerState,
                                diameter: max(112, (cardinalOuterRadius - 32 * scaleFactor) * 2),
                                earthSphereRadius: earthSphereRadius,
                                scale: scaleFactor,
                                forEarth: true
                            )
                            .rotationEffect(.degrees(-28.0 * (1.0 - transition.earthCenterEnter)))
                            .scaleEffect(0.78 + 0.22 * transition.earthCenterEnter)
                            .opacity(transition.earthCenterEnter)
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    centerReadout(
                        centerState: centerState,
                        diameter: max(112, (cardinalOuterRadius - 32 * scaleFactor) * 2),
                        earthSphereRadius: earthSphereRadius,
                        scale: scaleFactor,
                        forEarth: onEarth
                    )
                }
            }
            .background(
                GeometryReader { ringGeo in
                    let frame = ringGeo.frame(in: .named("rootCanvas"))
                    Color.clear.preference(
                        key: RingCenterPreferenceKey.self,
                        value: CGPoint(x: frame.midX, y: frame.midY)
                    )
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Circle().inset(by: -10))
            .onContinuousHover { phase in
                guard !isEditing && eventDrag == nil else { return }
                switch phase {
                case .active(let location):
                    let hit = RingLayoutEngine.hitTest(
                        point: location,
                        center: center,
                        baseRadius: baseRadius,
                        baseThickness: baseThickness,
                        eventThickness: eventThickness,
                        baseToEventGap: baseToEventGap,
                        trackGap: trackGap,
                        tolerance: 5,
                        routines: state.routineBlocks,
                        tracks: assignments
                    )
                    if hit != state.hoveredRingTarget {
                        withAnimation(Motion.ringHover) {
                            state.hoveredRingTarget = hit
                        }
                    }
                    hoverPointerMinute = (hit != nil && state.earthModeEnabled)
                        ? RingLayoutEngine.minute(forPoint: location, center: center)
                        : nil
                case .ended:
                    hoverPointerMinute = nil
                    if state.hoveredRingTarget != nil {
                        withAnimation(Motion.ringHover) {
                            state.hoveredRingTarget = nil
                        }
                    }
                }
            }
            .contextMenu {
                Button(isEditing ? "完成编辑" : "在圆环上编辑作息…") {
                    withAnimation(Motion.cardSpring) {
                        state.isEditingRoutine.toggle()
                        if state.isEditingRoutine && state.selectedRoutineID == nil {
                            state.selectedRoutineID = state.routineBlocks.first?.id
                        }
                    }
                }
            }
        }
        .onAppear {
            spinController.spaceMotion = state.spaceMotion
            withAnimation(Motion.ringIntro) {
                introProgress = 1.0
            }
        }
        .onChange(of: state.selectedDate) { oldDate, newDate in
            hoverPointerMinute = nil
            state.clearInspectedRingTarget()
            spinController.spaceMotion = state.spaceMotion
            if state.earthModeEnabled && !state.isEditingRoutine {
                spinController.handleDateChange(
                    from: oldDate,
                    to: newDate,
                    todayString: state.todayString,
                    currentMinute: state.currentFractionalMinute,
                    routines: state.routineBlocks,
                    soundEnabled: state.soundEnabled,
                    assignmentsForDate: { state.trackAssignments(forDate: $0) }
                )
            } else {
                spinController.cancel()
            }
        }
        .onChange(of: state.earthModeEnabled) { _, enabled in
            if !enabled {
                hoverPointerMinute = nil
                spinController.cancel()
            }
        }
        .onChange(of: state.isEditingRoutine) { _, editing in
            if editing {
                hoverPointerMinute = nil
                state.clearInspectedRingTarget()
                spinController.cancel()
            }
        }
        .onDisappear {
            hoverPointerMinute = nil
            spinController.cancel()
        }
    }

    // MARK: - Outer-Ring Event Title Annotations

    @ViewBuilder
    private func outerEventTitleLabels(
        assignments: [RingTrackAssignment],
        center: CGPoint,
        viewSize: CGSize,
        baseRadius: CGFloat,
        baseThickness: CGFloat,
        eventThickness: CGFloat,
        baseToEventGap: CGFloat,
        trackGap: CGFloat,
        scaleFactor: CGFloat,
        onEarth: Bool,
        activeHover: RingTarget?,
        hasHover: Bool,
        extraOpacity: Double = 1.0
    ) -> some View {
        let fontSize = max(9.5, min(11.5, 10.2 * scaleFactor))
        let maxCapW = max(56, min(110 * scaleFactor, viewSize.width * 0.20))
        let boxH = ceil(fontSize * 1.35)
        let edgePad: CGFloat = 8

        ForEach(assignments, id: \.item.id) { assignment in
            let item = assignment.item
            let track = assignment.trackIndex
            let radius = RingLayoutEngine.eventTrackRadius(
                trackIndex: track,
                baseRadius: baseRadius,
                baseThickness: baseThickness,
                eventThickness: eventThickness,
                baseToEventGap: baseToEventGap,
                trackGap: trackGap
            )
            let isHovered = (activeHover == .event(item, track: track))
            let isInspected: Bool = {
                guard case .event(let insp, _) = state.effectiveInspectedTarget else { return false }
                return insp.id == item.id
            }()
            let isHighlighted = isHovered || isInspected
            let midDeg: Double = {
                let s = item.startMinute ?? 0
                if item.isPointEvent {
                    return RingLayoutEngine.angleDegrees(forMinute: Double(s))
                }
                let e = item.endMinute ?? ((s + 60) % 1440)
                let dur = (e > s) ? (e - s) : (1440 - s + e)
                return RingLayoutEngine.angleDegrees(forMinute: Double(s) + Double(dur) * 0.5)
            }()
            let rad = midDeg * .pi / 180.0
            let cosR = CGFloat(cos(rad))
            let sinR = CGFloat(sin(rad))

            let eventOuterR = radius + eventThickness / 2.0
            let safetyGap = 9.5 * scaleFactor
            let minClearR = eventOuterR + safetyGap

            let nsFont = NSFont.systemFont(ofSize: fontSize, weight: isHighlighted ? .semibold : .medium)
            let measuredW = ceil((item.title as NSString).size(withAttributes: [.font: nsFont]).width) + 2

            let ax = center.x + cosR * minClearR
            let ay = center.y + sinR * minClearR

            let layout: (align: Alignment, boxW: CGFloat, boxX: CGFloat, boxY: CGFloat) = {
                let align: Alignment
                var w: CGFloat
                var x: CGFloat
                var y: CGFloat = ay

                if cosR > 0.25 {
                    align = .leading
                    let avail = max(0, viewSize.width - edgePad - ax)
                    w = min(measuredW, maxCapW, avail)
                    x = ax + w / 2.0
                } else if cosR < -0.25 {
                    align = .trailing
                    let avail = max(0, ax - edgePad)
                    w = min(measuredW, maxCapW, avail)
                    x = ax - w / 2.0
                } else {
                    align = .center
                    w = min(measuredW, maxCapW, max(0, viewSize.width - edgePad * 2))
                    x = min(max(w / 2.0 + edgePad, ax), viewSize.width - w / 2.0 - edgePad)
                    y = ay + (sinR >= 0 ? (boxH / 2.0 + 2) : -(boxH / 2.0 + 2))
                }

                // Strict circle-to-AABB clearance guarantee: NEVER touch or enter the event ring
                let halfW = w / 2.0
                let halfH = boxH / 2.0
                let closestX = max(x - halfW, min(center.x, x + halfW))
                let closestY = max(y - halfH, min(center.y, y + halfH))
                let dist = hypot(closestX - center.x, closestY - center.y)
                if dist < minClearR {
                    let push = (minClearR - dist) + 2.0
                    x += cosR * push
                    y += sinR * push
                    // Re-trim width strictly against the OUTER screen edge (never slide back inward!)
                    if cosR > 0.25 {
                        let leftEdge = x - halfW
                        let maxAvail = max(0, viewSize.width - edgePad - leftEdge)
                        w = min(w, maxAvail)
                        x = leftEdge + w / 2.0
                    } else if cosR < -0.25 {
                        let rightEdge = x + halfW
                        let maxAvail = max(0, rightEdge - edgePad)
                        w = min(w, maxAvail)
                        x = rightEdge - w / 2.0
                    }
                }
                y = min(max(halfH + 4, y), viewSize.height - halfH - 4)
                return (align, w, x, y)
            }()

            if layout.boxW >= 18 {
                let inkColor: Color = onEarth
                    ? Color.white.opacity(isInspected ? 1.0 : (isHovered ? 0.96 : (hasHover ? 0.20 : (item.isCompleted ? 0.34 : 0.78))))
                    : Palette.ink.opacity(isInspected ? 1.0 : (isHovered ? 0.94 : (hasHover ? 0.18 : (item.isCompleted ? 0.32 : 0.72))))

                Text(item.title)
                    .font(.system(size: fontSize, weight: isHighlighted ? .semibold : .medium))
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: layout.boxW, height: boxH, alignment: layout.align)
                    .shadow(color: onEarth ? Color.black.opacity(0.68) : .clear, radius: 3, x: 0, y: 1)
                    .position(x: layout.boxX, y: layout.boxY)
                    .opacity((introProgress > 0.65 ? 1.0 : 0.0) * extraOpacity)
                    .animation(Motion.ringHover, value: isHovered)
                    .animation(Motion.ringHover, value: isInspected)
                    .animation(Motion.ringHover, value: hasHover)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Orbital Transition Events (Date-Spin Feel for 3-Act Mode Switch)

    @ViewBuilder
    private func orbitalTransitionEvents(
        assignments: [RingTrackAssignment],
        enterU: Double,
        exitV: Double,
        dir: Double,
        center: CGPoint,
        baseRadius: CGFloat,
        baseThickness: CGFloat,
        eventThickness: CGFloat,
        baseToEventGap: CGFloat,
        trackGap: CGFloat,
        scaleFactor: CGFloat
    ) -> some View {
        let alphaEnv = min(1.0, enterU * 2.2) * min(1.0, (1.0 - exitV) * 2.2)
        if alphaEnv > 0.01 {
            ZStack {
                ForEach(assignments, id: \.item.id) { assignment in
                    let item = assignment.item
                    let track = assignment.trackIndex
                    let radius = RingLayoutEngine.eventTrackRadius(
                        trackIndex: track,
                        baseRadius: baseRadius,
                        baseThickness: baseThickness,
                        eventThickness: eventThickness,
                        baseToEventGap: baseToEventGap,
                        trackGap: trackGap
                    )
                    let vivid = Palette.eventColor(for: item.colorKey)
                    let baseAlpha: Double = item.isCompleted ? 0.36 : 0.96

                    if item.isPointEvent {
                        let baseDeg = RingLayoutEngine.angleDegrees(forMinute: Double(item.startMinute ?? 0))
                        let slideDeg = -dir * 14.0 * (1.0 - enterU) + dir * 16.0 * exitV
                        let rad = (baseDeg + slideDeg) * .pi / 180.0
                        let dotScale = max(0.16, min(enterU, 1.0 - exitV))

                        Circle()
                            .fill(vivid)
                            .frame(width: eventThickness, height: eventThickness)
                            .shadow(color: vivid.opacity(0.32), radius: 5, x: 0, y: 1.5)
                            .scaleEffect(dotScale)
                            .position(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
                            .opacity(baseAlpha * alphaEnv)
                            .allowsHitTesting(false)
                    } else {
                        let effStart = item.startMinute ?? 0
                        let eVal = item.endMinute ?? ((effStart + 60) % 1440)
                        let effDur = (eVal > effStart) ? (eVal - effStart) : (1440 - effStart + eVal)
                        let rawStart = RingLayoutEngine.angleDegrees(forMinute: Double(effStart))
                        let rawEnd = rawStart + (Double(effDur) / 1440.0) * 360.0
                        let span = rawEnd - rawStart
                        let inset = min(0.8, max(0, (span - 1.5) / 2.0))
                        let fullStart = rawStart + inset
                        let fullEnd = max(fullStart + 0.6, rawEnd - inset)
                        let fullSpan = fullEnd - fullStart

                        let bounds: (Double, Double) = {
                            if exitV == 0 {
                                let slide = -dir * 11.0 * (1.0 - enterU)
                                return (fullStart + slide, fullStart + slide + max(0.6, fullSpan * enterU))
                            } else {
                                let slide = dir * 12.0 * exitV
                                return (fullStart + slide + fullSpan * exitV, fullEnd + slide)
                            }
                        }()

                        if bounds.1 - bounds.0 > 0.45 {
                            RoundedAnnularSectorShape(
                                startDegrees: bounds.0,
                                endDegrees: bounds.1,
                                innerRadius: radius - eventThickness / 2.0,
                                outerRadius: radius + eventThickness / 2.0,
                                cornerRadius: 3.5 * scaleFactor
                            )
                            .fill(vivid)
                            .shadow(color: vivid.opacity(0.24), radius: 5, x: 0, y: 1.5)
                            .opacity(baseAlpha * alphaEnv)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Time-Lapse Orbital Event Flash

    private func smoothstep01(_ x: Double) -> Double {
        let c = max(0.0, min(1.0, x))
        return c * c * (3.0 - 2.0 * c)
    }

    @ViewBuilder
    private func timeLapseOrbitalEvents(
        center: CGPoint,
        baseRadius: CGFloat,
        baseThickness: CGFloat,
        eventThickness: CGFloat,
        baseToEventGap: CGFloat,
        trackGap: CGFloat,
        scaleFactor: CGFloat
    ) -> some View {
        let dir = spinController.spinDirection
        let contDay = spinController.continuousDayOffset

        ZStack {
            ForEach(spinController.daySnapshots) { snapshot in
                let signedDist = (contDay - Double(snapshot.dayOffsetFromToday)) * dir
                let phase: (enterU: Double, exitV: Double)? = {
                    switch snapshot.role {
                    case .departing:
                        guard signedDist >= -0.02 && signedDist < 0.50 else { return nil }
                        return (1.0, smoothstep01(signedDist / 0.50))
                    case .intermediate:
                        guard signedDist > -0.58 && signedDist < 0.58 else { return nil }
                        if signedDist <= 0 {
                            return (smoothstep01((signedDist + 0.58) / 0.58), 0.0)
                        } else {
                            return (1.0, smoothstep01(signedDist / 0.58))
                        }
                    case .arriving:
                        guard signedDist > -0.60 && signedDist <= 0.02 else { return nil }
                        return (smoothstep01((signedDist + 0.60) / 0.60), 0.0)
                    }
                }()

                if let (enterU, exitV) = phase {
                    let alphaEnv = min(1.0, enterU * 2.4) * min(1.0, (1.0 - exitV) * 2.4)
                    if alphaEnv > 0.01 {
                        ForEach(snapshot.assignments, id: \.item.id) { assignment in
                            let item = assignment.item
                            let track = assignment.trackIndex
                            let radius = RingLayoutEngine.eventTrackRadius(
                                trackIndex: track,
                                baseRadius: baseRadius,
                                baseThickness: baseThickness,
                                eventThickness: eventThickness,
                                baseToEventGap: baseToEventGap,
                                trackGap: trackGap
                            )
                            let vivid = Palette.eventColor(for: item.colorKey)
                            let baseAlpha: Double = item.isCompleted ? 0.36 : 0.96

                            if item.isPointEvent {
                                let baseDeg = RingLayoutEngine.angleDegrees(forMinute: Double(item.startMinute ?? 0))
                                let slideDeg = -dir * 14.0 * (1.0 - enterU) + dir * 16.0 * exitV
                                let rad = (baseDeg + slideDeg) * .pi / 180.0
                                let dotScale = max(0.18, min(enterU, 1.0 - exitV))

                                Circle()
                                    .fill(vivid)
                                    .frame(width: eventThickness, height: eventThickness)
                                    .shadow(color: vivid.opacity(0.32), radius: 5, x: 0, y: 1.5)
                                    .scaleEffect(dotScale)
                                    .position(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
                                    .opacity(baseAlpha * alphaEnv)
                                    .allowsHitTesting(false)
                            } else {
                                let effStart = item.startMinute ?? 0
                                let eVal = item.endMinute ?? ((effStart + 60) % 1440)
                                let effDur = (eVal > effStart) ? (eVal - effStart) : (1440 - effStart + eVal)
                                let rawStart = RingLayoutEngine.angleDegrees(forMinute: Double(effStart))
                                let rawEnd = rawStart + (Double(effDur) / 1440.0) * 360.0
                                let span = rawEnd - rawStart
                                let inset = min(0.8, max(0, (span - 1.5) / 2.0))
                                let fullStart = rawStart + inset
                                let fullEnd = max(fullStart + 0.6, rawEnd - inset)
                                let fullSpan = fullEnd - fullStart

                                let bounds: (Double, Double) = {
                                    if dir > 0 {
                                        if exitV == 0 {
                                            let slide = -11.0 * (1.0 - enterU)
                                            return (fullStart + slide, fullStart + slide + max(0.6, fullSpan * enterU))
                                        } else {
                                            let slide = 12.0 * exitV
                                            return (fullStart + slide + fullSpan * exitV, fullEnd + slide)
                                        }
                                    } else {
                                        if exitV == 0 {
                                            let slide = 11.0 * (1.0 - enterU)
                                            return (fullEnd + slide - max(0.6, fullSpan * enterU), fullEnd + slide)
                                        } else {
                                            let slide = -12.0 * exitV
                                            return (fullStart + slide, fullEnd + slide - fullSpan * exitV)
                                        }
                                    }
                                }()

                                if bounds.1 - bounds.0 > 0.45 {
                                    RoundedAnnularSectorShape(
                                        startDegrees: bounds.0,
                                        endDegrees: bounds.1,
                                        innerRadius: radius - eventThickness / 2.0,
                                        outerRadius: radius + eventThickness / 2.0,
                                        cornerRadius: 3.5 * scaleFactor
                                    )
                                    .fill(vivid)
                                    .shadow(color: vivid.opacity(0.24), radius: 5, x: 0, y: 1.5)
                                    .opacity(baseAlpha * alphaEnv)
                                    .allowsHitTesting(false)
                                }
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Cyclic Minute Helpers

    private func mod1440(_ m: Int) -> Int {
        ((m % 1440) + 1440) % 1440
    }

    private func cwDist(from a: Int, to b: Int) -> Int {
        mod1440(b - a)
    }

    private func shortestCircularDelta(from a: Double, to b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 1440.0)
        if d > 720 { d -= 1440 }
        if d < -720 { d += 1440 }
        return d
    }

    private func canonicalEnd(start: Int, duration: Int) -> Int {
        let s = mod1440(start)
        let raw = s + duration
        return raw <= 1440 ? raw : (raw % 1440)
    }

    private func formatRange(_ s: Int, _ e: Int) -> String {
        if e < s {
            return "\(DateFormatting.formatMinute(s))–次日\(DateFormatting.formatMinute(e))"
        }
        return "\(DateFormatting.formatMinute(s))–\(DateFormatting.formatMinute(e))"
    }

    // MARK: - Drag Gestures

    private func routineBodyDragGesture(for block: RoutineBlock, center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard draggingHandle == nil else { return }
                let m = RingLayoutEngine.minute(forPoint: value.location, center: center)
                if routineBodyDrag == nil {
                    let others = state.routineBlocks.filter { $0.id != block.id }
                    let dur = block.durationMinutes
                    let freeBefore: Int
                    let freeAfter: Int
                    if others.isEmpty {
                        freeBefore = max(0, 1440 - dur)
                        freeAfter = max(0, 1440 - dur)
                    } else {
                        let endMod = mod1440(block.endMinute)
                        freeBefore = others.map { cwDist(from: mod1440($0.endMinute), to: block.startMinute) }.min() ?? 0
                        freeAfter = others.map { cwDist(from: endMod, to: $0.startMinute) }.min() ?? 0
                    }
                    let lease = state.beginInteractionLease()
                    state.selectedRoutineID = block.id
                    routineBodyDrag = RoutineBodyDragState(
                        blockID: block.id,
                        duration: dur,
                        origStart: block.startMinute,
                        origEnd: block.endMinute,
                        lastPointerMinute: m,
                        accumulatedDelta: 0,
                        freeBefore: freeBefore,
                        freeAfter: freeAfter,
                        currentStart: block.startMinute,
                        currentEnd: block.endMinute,
                        lease: lease
                    )
                }
                guard var drag = routineBodyDrag else { return }
                drag.accumulatedDelta += shortestCircularDelta(from: drag.lastPointerMinute, to: m)
                drag.lastPointerMinute = m
                let snappedDelta = Int((drag.accumulatedDelta / 15.0).rounded()) * 15
                let clampedDelta = max(-drag.freeBefore, min(drag.freeAfter, snappedDelta))
                let newStart = mod1440(drag.origStart + clampedDelta)
                drag.currentStart = newStart
                drag.currentEnd = canonicalEnd(start: newStart, duration: drag.duration)
                routineBodyDrag = drag
            }
            .onEnded { _ in
                guard let finished = routineBodyDrag else { return }
                routineBodyDrag = nil
                if finished.currentStart != finished.origStart || finished.currentEnd != finished.origEnd {
                    var copy = state.routineBlocks
                    if let idx = copy.firstIndex(where: { $0.id == finished.blockID }) {
                        copy[idx].startMinute = finished.currentStart
                        copy[idx].endMinute = finished.currentEnd
                        withAnimation(Motion.snappy) {
                            state.routineBlocks = copy
                        }
                        state.saveRoutines(copy)
                    }
                }
                state.endInteractionLease(finished.lease)
            }
    }

    private func eventRingDragGesture(for item: TaskItem, center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                let m = RingLayoutEngine.minute(forPoint: value.location, center: center)
                guard let origS = item.startMinute else { return }
                if eventDrag == nil {
                    let lease = state.beginInteractionLease()
                    let dur = item.durationMinutes ?? 0
                    eventDrag = EventDragState(
                        item: item,
                        grabOffsetMinute: m - Double(origS),
                        duration: dur,
                        origStart: origS,
                        origEnd: item.endMinute,
                        currentStart: origS,
                        currentEnd: item.endMinute,
                        lease: lease
                    )
                }
                guard var drag = eventDrag else { return }
                let rawStart = m - drag.grabOffsetMinute
                let snapped = mod1440(Int((rawStart / 15.0).rounded()) * 15)
                if drag.item.isPointEvent {
                    drag.currentStart = snapped
                    drag.currentEnd = nil
                } else {
                    drag.currentStart = snapped
                    drag.currentEnd = canonicalEnd(start: snapped, duration: drag.duration)
                }
                eventDrag = drag
            }
            .onEnded { _ in
                guard let finished = eventDrag else { return }
                eventDrag = nil
                if finished.currentStart != finished.origStart, let d = finished.item.date {
                    state.rescheduleItem(
                        finished.item,
                        toDate: d,
                        startMinute: finished.currentStart,
                        endMinute: finished.currentEnd,
                        preserveTime: false
                    )
                    let newLabel: String = {
                        if let e = finished.currentEnd {
                            return formatRange(finished.currentStart, e)
                        }
                        return DateFormatting.formatMinute(finished.currentStart)
                    }()
                    state.showToast("已调整至 \(newLabel)")
                }
                state.endInteractionLease(finished.lease)
            }
    }

    private func routineDragHandle(
        for block: RoutineBlock,
        side: RoutineHandleSide,
        minute: Int,
        center: CGPoint,
        baseRadius: CGFloat,
        scale: CGFloat
    ) -> some View {
        let rad = RingLayoutEngine.angleRadians(forMinute: Double(minute))
        let hx = center.x + cos(rad) * baseRadius
        let hy = center.y + sin(rad) * baseRadius
        let isDragging = (draggingHandle == side)
        let knobSize = (isDragging ? 20 : 17) * scale

        return ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: knobSize, height: knobSize)
                .shadow(color: Color.black.opacity(0.22), radius: 5, x: 0, y: 2)
                .overlay(
                    Circle()
                        .strokeBorder(Palette.routineInk(for: block.colorKey), lineWidth: 2)
                )
            Circle()
                .fill(Palette.routineInk(for: block.colorKey))
                .frame(width: 4.5 * scale, height: 4.5 * scale)
        }
        .position(x: hx, y: hy)
        .transition(.scale.combined(with: .opacity))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let rawMin = RingLayoutEngine.minute(forPoint: value.location, center: center)
                    if handleDragState == nil {
                        let others = state.routineBlocks.filter { $0.id != block.id }
                        let minDur = 30
                        let blockDur = block.durationMinutes
                        let lease = state.beginInteractionLease()
                        draggingHandle = side

                        if side == .end {
                            let endMod = mod1440(block.endMinute)
                            let next = others.min(by: { cwDist(from: endMod, to: $0.startMinute) < cwDist(from: endMod, to: $1.startMinute) })
                            let gapAfter = next.map { cwDist(from: endMod, to: $0.startMinute) } ?? max(0, 1440 - blockDur)
                            let minDelta = -max(0, blockDur - minDur)
                            let coupled = (gapAfter == 0) ? next : nil
                            let maxDelta = coupled.map { max(0, $0.durationMinutes - minDur) } ?? gapAfter
                            handleDragState = RoutineHandleDragState(
                                blockID: block.id,
                                side: side,
                                origBlockStart: block.startMinute,
                                origBlockDur: blockDur,
                                coupledNeighborID: coupled?.id,
                                origNeighborStart: coupled?.startMinute ?? 0,
                                origNeighborDur: coupled?.durationMinutes ?? 0,
                                lastPointerMinute: rawMin,
                                accumulatedDelta: 0,
                                minDelta: minDelta,
                                maxDelta: maxDelta,
                                lease: lease
                            )
                        } else {
                            let prev = others.min(by: { cwDist(from: mod1440($0.endMinute), to: block.startMinute) < cwDist(from: mod1440($1.endMinute), to: block.startMinute) })
                            let gapBefore = prev.map { cwDist(from: mod1440($0.endMinute), to: block.startMinute) } ?? max(0, 1440 - blockDur)
                            let maxDelta = max(0, blockDur - minDur)
                            let coupled = (gapBefore == 0) ? prev : nil
                            let minDelta = -(coupled.map { max(0, $0.durationMinutes - minDur) } ?? gapBefore)
                            handleDragState = RoutineHandleDragState(
                                blockID: block.id,
                                side: side,
                                origBlockStart: block.startMinute,
                                origBlockDur: blockDur,
                                coupledNeighborID: coupled?.id,
                                origNeighborStart: coupled?.startMinute ?? 0,
                                origNeighborDur: coupled?.durationMinutes ?? 0,
                                lastPointerMinute: rawMin,
                                accumulatedDelta: 0,
                                minDelta: minDelta,
                                maxDelta: maxDelta,
                                lease: lease
                            )
                        }
                    }
                    guard var hDrag = handleDragState else { return }
                    hDrag.accumulatedDelta += shortestCircularDelta(from: hDrag.lastPointerMinute, to: rawMin)
                    hDrag.lastPointerMinute = rawMin
                    handleDragState = hDrag
                    let snappedDelta = Int((hDrag.accumulatedDelta / 15.0).rounded()) * 15
                    let clampedDelta = max(hDrag.minDelta, min(hDrag.maxDelta, snappedDelta))
                    applyCyclicBoundaryDrag(hDrag, delta: clampedDelta)
                }
                .onEnded { _ in
                    draggingHandle = nil
                    let finishedLease = handleDragState?.lease
                    handleDragState = nil
                    if let finishedLease {
                        state.endInteractionLease(finishedLease)
                    }
                    state.saveRoutines(state.routineBlocks)
                }
        )
    }

    private func applyCyclicBoundaryDrag(_ drag: RoutineHandleDragState, delta: Int) {
        var blocks = state.routineBlocks
        guard let idx = blocks.firstIndex(where: { $0.id == drag.blockID }) else { return }

        if drag.side == .end {
            let newDur = drag.origBlockDur + delta
            let newEnd = canonicalEnd(start: drag.origBlockStart, duration: newDur)
            guard blocks[idx].endMinute != newEnd else { return }
            blocks[idx].endMinute = newEnd
            if let nid = drag.coupledNeighborID, let nIdx = blocks.firstIndex(where: { $0.id == nid }) {
                let newNStart = mod1440(drag.origNeighborStart + delta)
                let newNDur = drag.origNeighborDur - delta
                blocks[nIdx].startMinute = newNStart
                blocks[nIdx].endMinute = canonicalEnd(start: newNStart, duration: newNDur)
            }
        } else {
            let newStart = mod1440(drag.origBlockStart + delta)
            let newDur = drag.origBlockDur - delta
            let newEnd = canonicalEnd(start: newStart, duration: newDur)
            guard blocks[idx].startMinute != newStart || blocks[idx].endMinute != newEnd else { return }
            blocks[idx].startMinute = newStart
            blocks[idx].endMinute = newEnd
            if let nid = drag.coupledNeighborID, let nIdx = blocks.firstIndex(where: { $0.id == nid }) {
                let newNDur = drag.origNeighborDur + delta
                blocks[nIdx].endMinute = canonicalEnd(start: drag.origNeighborStart, duration: newNDur)
            }
        }

        withAnimation(.spring(response: 0.12, dampingFraction: 0.90)) {
            state.routineBlocks = blocks
        }
    }

    private func insertRoutineInGapIfEmpty(at location: CGPoint, center: CGPoint, baseRadius: CGFloat, baseThickness: CGFloat) {
        let r = hypot(location.x - center.x, location.y - center.y)
        guard abs(r - baseRadius) <= baseThickness * 0.85 else { return }
        let m = mod1440(Int((RingLayoutEngine.minute(forPoint: location, center: center) / 15.0).rounded()) * 15)
        guard !state.routineBlocks.contains(where: { $0.contains(minute: m) }) else { return }

        let gapStart: Int
        let gapDur: Int
        if state.routineBlocks.isEmpty {
            gapStart = m
            gapDur = 120
        } else {
            let prev = state.routineBlocks.min(by: { cwDist(from: mod1440($0.endMinute), to: m) < cwDist(from: mod1440($1.endMinute), to: m) })!
            let next = state.routineBlocks.min(by: { cwDist(from: m, to: $0.startMinute) < cwDist(from: m, to: $1.startMinute) })!
            gapStart = mod1440(prev.endMinute)
            gapDur = cwDist(from: gapStart, to: next.startMinute)
            guard gapDur >= 30 else { return }
        }

        let newBlock = RoutineBlock(
            title: "新时段",
            startMinute: gapStart,
            endMinute: canonicalEnd(start: gapStart, duration: gapDur),
            colorKey: "rest",
            icon: "circle",
            sortOrder: state.routineBlocks.count
        )
        var next = state.routineBlocks
        next.append(newBlock)
        next.sort { $0.startMinute < $1.startMinute }
        withAnimation(Motion.snappy) {
            state.routineBlocks = next
            state.selectedRoutineID = newBlock.id
        }
        state.saveRoutines(next)
    }

    // MARK: - Routine Blocks Layer

    /// Finds the routine block start boundary closest to 12:00 (720 min) so clockwise sweeps never slice a block in half.
    private var naturalRoutineSweepOriginMinute: Int {
        guard !state.routineBlocks.isEmpty else { return 720 }
        return state.routineBlocks.min(by: {
            abs(shortestCircularDelta(from: 720.0, to: Double($0.startMinute))) <
                abs(shortestCircularDelta(from: 720.0, to: Double($1.startMinute)))
        })?.startMinute ?? 720
    }

    @ViewBuilder
    private func routineBlocksLayer(
        forEarth earthStyle: Bool,
        isEditing: Bool,
        eventDragActive: Bool,
        activeHover: RingTarget?,
        hasHover: Bool,
        centerState: RingCenterState,
        center: CGPoint,
        baseRadius: CGFloat,
        baseThickness: CGFloat,
        routineHalfGapDeg: Double,
        scaleFactor: CGFloat,
        wipeExit: Double = 0.0,
        wipeEnter: Double = 1.0,
        sweepOriginMinute: Int = 720
    ) -> some View {
        let isSweeping = (wipeExit > 0.0005 || wipeEnter < 0.9995)

        ForEach(Array(state.routineBlocks.enumerated()), id: \.element.id) { idx, block in
            let isSelectedInEdit = isEditing && (state.selectedRoutineID == block.id)
            let isHovered = !isEditing && !eventDragActive && (activeHover == .routine(block))
            let isCurrent = !isEditing && !eventDragActive && state.isViewingToday &&
                block.contains(minute: state.currentMinute) &&
                !hasHover &&
                !centerState.isEvent

            let bodyOverride = (routineBodyDrag?.blockID == block.id) ? routineBodyDrag : nil
            let effStartMin = bodyOverride?.currentStart ?? block.startMinute
            let effEndMin = bodyOverride?.currentEnd ?? block.endMinute
            let effDur = (effEndMin >= effStartMin) ? (effEndMin - effStartMin) : (1440 - effStartMin + effEndMin)

            let rawStart = RingLayoutEngine.angleDegrees(forMinute: Double(effStartMin))
            let rawEnd = rawStart + (Double(effDur) / 1440.0) * 360.0
            let span = rawEnd - rawStart
            let inset = min(routineHalfGapDeg, max(0, (span - 1.5) / 2.0))
            let startDeg = rawStart + inset
            let endDeg = max(startDeg + 0.6, rawEnd - inset)
            let baseAnimatedEnd = startDeg + max(0.3, (endDeg - startDeg) * introProgress)

            let relStart = Double(cwDist(from: sweepOriginMinute, to: effStartMin))
            let relEnd = min(1440.0, relStart + Double(effDur))
            let relSpan = max(1.0, relEnd - relStart)

            let visibleSpan = endDeg - startDeg
            let iconAngleDeg = visibleSpan < 24.0 ? (startDeg + endDeg) * 0.5 : (startDeg + 4.8)
            let iconFrac = max(0.0, min(1.0, (iconAngleDeg - startDeg) / max(0.1, visibleSpan)))
            let iconRel = relStart + relSpan * iconFrac

            let sweep: (visible: Bool, sDeg: Double, eDeg: Double, segAlpha: Double, iconAlpha: Double) = {
                if wipeExit > 0.0005 {
                    let cut = wipeExit * 1440.0
                    if cut >= relEnd - 0.5 {
                        return (false, startDeg, endDeg, 0.0, 0.0)
                    }
                    let sDeg: Double = cut > relStart
                        ? (startDeg + visibleSpan * ((cut - relStart) / relSpan))
                        : startDeg
                    let edgeAlpha = min(1.0, max(0.0, (endDeg - sDeg) / 3.0))
                    let icAlpha = 1.0 - wipeSmoothstep(iconRel - 45.0, iconRel + 5.0, cut)
                    return (endDeg - sDeg > 0.35, sDeg, endDeg, edgeAlpha, icAlpha)
                }
                if wipeEnter < 0.9995 {
                    let head = wipeEnter * 1440.0
                    if head <= relStart + 0.5 {
                        return (false, startDeg, endDeg, 0.0, 0.0)
                    }
                    let eDeg: Double = head < relEnd
                        ? (startDeg + visibleSpan * ((head - relStart) / relSpan))
                        : endDeg
                    let edgeAlpha = min(1.0, max(0.0, (eDeg - startDeg) / 3.0))
                    let icAlpha = wipeSmoothstep(iconRel, iconRel + 55.0, head)
                    return (eDeg - startDeg > 0.35, startDeg, eDeg, edgeAlpha, icAlpha)
                }
                return (true, startDeg, baseAnimatedEnd, 1.0, 1.0)
            }()

            if sweep.visible {
                let expand: CGFloat = isSelectedInEdit ? 2.8 : (isHovered ? 2.0 : (isCurrent ? 0.6 : 0))
                let rIn = baseRadius - baseThickness / 2.0 - expand
                let rOut = baseRadius + baseThickness / 2.0 + expand
                let dimOpacity: Double = {
                    if earthStyle {
                        if isEditing {
                            return isSelectedInEdit ? 1.0 : 0.48
                        }
                        if eventDragActive {
                            return 0.36
                        }
                        if hasHover {
                            return isHovered ? 1.0 : 0.28
                        }
                        return 0.46
                    } else {
                        return isEditing
                            ? (isSelectedInEdit ? 1.0 : 0.66)
                            : (eventDragActive ? 0.55 : (hasHover ? (isHovered ? 1.0 : 0.36) : 1.0))
                    }
                }()

                ZStack {
                    RoundedAnnularSectorShape(
                        startDegrees: sweep.sDeg,
                        endDegrees: sweep.eDeg,
                        innerRadius: rIn,
                        outerRadius: rOut,
                        cornerRadius: 5.5 * scaleFactor
                    )
                    .fill(earthStyle ? Palette.spaceRoutineColor(for: block.colorKey) : Palette.routineColor(for: block.colorKey))
                    .overlay(
                        RoundedAnnularSectorShape(
                            startDegrees: sweep.sDeg,
                            endDegrees: sweep.eDeg,
                            innerRadius: rIn,
                            outerRadius: rOut,
                            cornerRadius: 5.5 * scaleFactor
                        )
                        .stroke(
                            isSelectedInEdit
                                ? (earthStyle ? Color.white.opacity(0.65) : Palette.routineInk(for: block.colorKey).opacity(0.65))
                                : ((earthStyle && isHovered) ? Color.white.opacity(0.18) : Color.clear),
                            lineWidth: isSelectedInEdit ? 1.6 : 1.0
                        )
                    )
                    .shadow(
                        color: (isHovered || isSelectedInEdit) ? (earthStyle ? Color.black.opacity(0.45) : Palette.routineInk(for: block.colorKey).opacity(0.18)) : .clear,
                        radius: (isHovered || isSelectedInEdit) ? 9 : 0
                    )
                    .onTapGesture { location in
                        if isEditing {
                            withAnimation(Motion.snappy) {
                                state.selectedRoutineID = block.id
                            }
                        } else if !eventDragActive {
                            let clickedMinute = RingLayoutEngine.minute(forPoint: location, center: center)
                            state.inspectRoutine(block, atMinute: clickedMinute)
                        }
                    }
                    .onLongPressGesture(minimumDuration: 0.32) {
                        if !isEditing && !eventDragActive {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                                state.selectedRoutineID = block.id
                                state.isEditingRoutine = true
                                state.hoveredRingTarget = nil
                            }
                        }
                    }
                    .gesture(isEditing ? routineBodyDragGesture(for: block, center: center) : nil)

                    let arcPx = Double(baseRadius) * (visibleSpan * .pi / 180.0)
                    if arcPx >= 13.0 && introProgress > 0.72 && sweep.iconAlpha > 0.01 {
                        let iconAngleRad = iconAngleDeg * .pi / 180.0
                        let ix = center.x + cos(iconAngleRad) * baseRadius
                        let iy = center.y + sin(iconAngleRad) * baseRadius
                        let baseIconSize = max(9.5, baseThickness * 0.38)
                        let fittedIconSize = max(8.5, min(baseIconSize, CGFloat(arcPx * 0.56)))
                        Image(systemName: block.icon)
                            .font(.system(size: fittedIconSize, weight: .regular))
                            .foregroundStyle(
                                earthStyle
                                    ? Color.white.opacity((isHovered || isSelectedInEdit) ? 0.90 : 0.56)
                                    : Palette.routineInk(for: block.colorKey).opacity((isHovered || isSelectedInEdit) ? 0.92 : 0.66)
                            )
                            .opacity(sweep.iconAlpha)
                            .scaleEffect(isSweeping ? (0.80 + 0.20 * sweep.iconAlpha) : 1.0)
                            .position(x: ix, y: iy)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(dimOpacity * sweep.segAlpha)
                .animation(Motion.ringHover, value: isHovered)
                .animation(Motion.ringHover, value: hasHover)
                .animation(Motion.snappy, value: isSelectedInEdit)
                .animation(Motion.ringIntro.delay(Double(idx) * 0.02), value: introProgress)
                .animation(bodyOverride != nil ? .spring(response: 0.12, dampingFraction: 0.9) : Motion.snappy, value: effStartMin)
                .animation(bodyOverride != nil ? .spring(response: 0.12, dampingFraction: 0.9) : Motion.snappy, value: effEndMin)
            }
        }
    }

    // MARK: - Cardinal Marks (Precision 144-step 10-min Dial + Protruding Numbered Ticks + Aligned 12/Sun & 00/Moon)

    private func atomicDialAlpha(forMinute m: Int, spread: Double, isSweeping: Bool, waveHead: Double) -> Double {
        guard isSweeping else { return 1.0 }
        let rel = Double(cwDist(from: 720, to: m))
        return 1.0 - wipeSmoothstep(rel, rel + spread, waveHead)
    }

    @ViewBuilder
    private func cardinalMarks(
        outerRadius: CGFloat,
        center: CGPoint,
        scale: CGFloat,
        forEarth onEarth: Bool,
        wipeExit: Double = 0.0
    ) -> some View {
        let isSweeping = wipeExit > 0.0005
        let waveHead = wipeExit * (1440.0 + 110.0)

        ZStack {
            if isSweeping {
                // Atomic per-tick clockwise withdrawal (each stroke shrinks cleanly along its own radius!)
                Canvas { context, _ in
                    for step in 0..<144 {
                        let minute = step * 10
                        let a = atomicDialAlpha(forMinute: minute, spread: 90.0, isSweeping: isSweeping, waveHead: waveHead)
                        guard a > 0.01 else { continue }

                        let isPrimary = (step % 36 == 0)
                        let isSecondary = (step % 18 == 0 && !isPrimary)
                        let isHour = (step % 6 == 0 && !isPrimary && !isSecondary)

                        let rIn: CGFloat
                        let rOut: CGFloat
                        let lineW: CGFloat
                        let baseColor: Color

                        if isPrimary {
                            rIn = outerRadius - 11.2 * scale
                            rOut = outerRadius + 3.2 * scale
                            lineW = 1.75
                            baseColor = onEarth ? Color.white.opacity(0.96) : Palette.ink.opacity(0.88)
                        } else if isSecondary {
                            rIn = outerRadius - 8.8 * scale
                            rOut = outerRadius + 2.2 * scale
                            lineW = 1.3
                            baseColor = onEarth ? Color.white.opacity(0.84) : Palette.inkSecondary.opacity(0.76)
                        } else if isHour {
                            rIn = outerRadius - 6.2 * scale
                            rOut = outerRadius
                            lineW = 1.0
                            baseColor = onEarth ? Color.white.opacity(0.58) : Palette.inkSecondary.opacity(0.52)
                        } else {
                            rIn = outerRadius - 3.6 * scale
                            rOut = outerRadius
                            lineW = 0.75
                            baseColor = onEarth ? Color.white.opacity(0.34) : Palette.inkMuted.opacity(0.34)
                        }

                        let dynIn = rOut - (rOut - rIn) * CGFloat(a)
                        let rad = RingLayoutEngine.angleRadians(forMinute: Double(minute))
                        let c = cos(rad), s = sin(rad)
                        var p = Path()
                        p.move(to: CGPoint(x: center.x + c * dynIn, y: center.y + s * dynIn))
                        p.addLine(to: CGPoint(x: center.x + c * rOut, y: center.y + s * rOut))
                        context.stroke(p, with: .color(baseColor.opacity(a)), style: StrokeStyle(lineWidth: lineW, lineCap: .round))
                    }
                }
            } else {
                // Layer 1: Fine 10-minute ticks (120 ticks, batched into one Path)
                Path { p in
                    let rIn = outerRadius - 3.6 * scale
                    let rOut = outerRadius
                    for step in 0..<144 where step % 6 != 0 {
                        let rad = RingLayoutEngine.angleRadians(forMinute: Double(step) * 10.0)
                        let c = cos(rad), s = sin(rad)
                        p.move(to: CGPoint(x: center.x + c * rIn, y: center.y + s * rIn))
                        p.addLine(to: CGPoint(x: center.x + c * rOut, y: center.y + s * rOut))
                    }
                }
                .stroke(onEarth ? Color.white.opacity(0.34) : Palette.inkMuted.opacity(0.34), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))

                // Layer 2: Non-numbered integer-hour ticks (16 ticks)
                Path { p in
                    let rIn = outerRadius - 6.2 * scale
                    let rOut = outerRadius
                    for step in 0..<144 where step % 6 == 0 && step % 18 != 0 {
                        let rad = RingLayoutEngine.angleRadians(forMinute: Double(step) * 10.0)
                        let c = cos(rad), s = sin(rad)
                        p.move(to: CGPoint(x: center.x + c * rIn, y: center.y + s * rIn))
                        p.addLine(to: CGPoint(x: center.x + c * rOut, y: center.y + s * rOut))
                    }
                }
                .stroke(onEarth ? Color.white.opacity(0.58) : Palette.inkSecondary.opacity(0.52), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))

                // Layer 3: Secondary numbered 3-hour protruding ticks (03, 09, 15, 21)
                Path { p in
                    let rIn = outerRadius - 8.8 * scale
                    let rOut = outerRadius + 2.2 * scale
                    for step in 0..<144 where step % 18 == 0 && step % 36 != 0 {
                        let rad = RingLayoutEngine.angleRadians(forMinute: Double(step) * 10.0)
                        let c = cos(rad), s = sin(rad)
                        p.move(to: CGPoint(x: center.x + c * rIn, y: center.y + s * rIn))
                        p.addLine(to: CGPoint(x: center.x + c * rOut, y: center.y + s * rOut))
                    }
                }
                .stroke(onEarth ? Color.white.opacity(0.84) : Palette.inkSecondary.opacity(0.76), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

                // Layer 4: Primary numbered 6-hour protruding ticks (00, 06, 12, 18)
                Path { p in
                    let rIn = outerRadius - 11.2 * scale
                    let rOut = outerRadius + 3.2 * scale
                    for step in 0..<144 where step % 36 == 0 {
                        let rad = RingLayoutEngine.angleRadians(forMinute: Double(step) * 10.0)
                        let c = cos(rad), s = sin(rad)
                        p.move(to: CGPoint(x: center.x + c * rIn, y: center.y + s * rIn))
                        p.addLine(to: CGPoint(x: center.x + c * rOut, y: center.y + s * rOut))
                    }
                }
                .stroke(onEarth ? Color.white.opacity(0.96) : Palette.ink.opacity(0.88), style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
            }

            // 2-tier 3-hour numerals (atomic whole-label fade — never sliced!)
            let labelR = outerRadius - 21.5 * scale
            ForEach([0, 3, 6, 9, 12, 15, 18, 21], id: \.self) { hour in
                let rad = RingLayoutEngine.angleRadians(forMinute: Double(hour) * 60.0)
                let isPrimary = (hour % 6 == 0)
                let a = atomicDialAlpha(forMinute: hour * 60, spread: 110.0, isSweeping: isSweeping, waveHead: waveHead)
                Text(String(format: "%02d", hour))
                    .font(.system(size: (isPrimary ? 11.0 : 8.8) * scale, weight: isPrimary ? .semibold : .regular, design: .monospaced))
                    .foregroundStyle(
                        isPrimary
                            ? (onEarth ? Color.white.opacity(0.96) : Palette.ink.opacity(0.84))
                            : (onEarth ? Color.white.opacity(0.64) : Palette.inkMuted.opacity(0.52))
                    )
                    .scaleEffect(isSweeping ? (0.76 + 0.24 * a) : 1.0)
                    .opacity(a)
                    .position(x: center.x + cos(rad) * labelR, y: center.y + sin(rad) * labelR)
            }

            // Minimal Sun (below 12) and Moon (above 00) — atomic whole-icon fade!
            let iconR = outerRadius - 35.5 * scale
            let sunAlpha = atomicDialAlpha(forMinute: 720, spread: 110.0, isSweeping: isSweeping, waveHead: waveHead)
            Image(systemName: "sun.max")
                .font(.system(size: 9.5 * scale, weight: .regular))
                .foregroundStyle(onEarth ? Color.white.opacity(0.90) : Color(hex: 0xC8913D).opacity(0.82))
                .scaleEffect(isSweeping ? (0.76 + 0.24 * sunAlpha) : 1.0)
                .opacity(sunAlpha)
                .position(x: center.x, y: center.y - iconR)

            let moonAlpha = atomicDialAlpha(forMinute: 0, spread: 110.0, isSweeping: isSweeping, waveHead: waveHead)
            Image(systemName: "moon")
                .font(.system(size: 9 * scale, weight: .regular))
                .foregroundStyle(onEarth ? Color.white.opacity(0.90) : Color(hex: 0x5A6A82).opacity(0.78))
                .scaleEffect(isSweeping ? (0.76 + 0.24 * moonAlpha) : 1.0)
                .opacity(moonAlpha)
                .position(x: center.x, y: center.y + iconR)
        }
        .shadow(color: onEarth ? Color.black.opacity(0.62) : .clear, radius: 3, x: 0, y: 1)
        .allowsHitTesting(false)
    }

    private func resolveEarthTargetMinute(activeHover: RingTarget?) -> Double {
        if let middleMin = middleDragMinute {
            return middleMin
        }
        if let drag = eventDrag {
            if let e = drag.currentEnd {
                let dur = (e >= drag.currentStart) ? (e - drag.currentStart) : (1440 - drag.currentStart + e)
                return Double(mod1440(drag.currentStart + dur / 2))
            }
            return Double(drag.currentStart)
        }
        if let bDrag = routineBodyDrag {
            let dur = (bDrag.currentEnd >= bDrag.currentStart) ? (bDrag.currentEnd - bDrag.currentStart) : (1440 - bDrag.currentStart + bDrag.currentEnd)
            return Double(mod1440(bDrag.currentStart + dur / 2))
        }
        if let hovered = state.hoveredRingTarget {
            switch hovered {
            case .event(let item, _):
                guard let s = item.startMinute else { return state.currentFractionalMinute }
                if let dur = item.durationMinutes {
                    return Double(mod1440(s + dur / 2))
                }
                return Double(s)
            case .routine(let block):
                return hoverPointerMinute ?? Double(mod1440(block.startMinute + block.durationMinutes / 2))
            }
        }
        if let inspected = state.effectiveInspectedTarget {
            switch inspected {
            case .event(let item, _):
                guard let s = item.startMinute else { return state.currentFractionalMinute }
                if let dur = item.durationMinutes {
                    return Double(mod1440(s + dur / 2))
                }
                return Double(s)
            case .routine(let block):
                return state.inspectedRingMinute ?? Double(mod1440(block.startMinute + block.durationMinutes / 2))
            }
        }
        return state.currentFractionalMinute
    }

    @ViewBuilder
    private func spinBadgePill(_ badge: String, warmInk: Color, fontSize: CGFloat) -> some View {
        Text(badge)
            .font(.system(size: max(11, fontSize * 0.72), weight: .semibold, design: .monospaced))
            .foregroundStyle(warmInk)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(warmInk.opacity(0.16))
                    .overlay(Capsule().stroke(warmInk.opacity(0.32), lineWidth: 0.75))
            )
            .fixedSize()
            .transition(.opacity.combined(with: .scale(scale: 0.90)))
    }

    // MARK: - Center Readout

    @ViewBuilder
    private func centerReadout(
        centerState: RingCenterState,
        diameter: CGFloat,
        earthSphereRadius: CGFloat,
        scale: CGFloat,
        forEarth onEarth: Bool
    ) -> some View {
        let primaryInk: Color = onEarth ? Color.white.opacity(0.96) : Palette.ink
        let secondaryInk: Color = onEarth ? Color.white.opacity(0.80) : Palette.inkSecondary
        let mutedInk: Color = onEarth ? Color.white.opacity(0.62) : Palette.inkMuted
        let warmInk: Color = onEarth ? Color(hex: 0xFF9366) : Palette.accentWarm
        let earthTitleSize = max(30, min(50, earthSphereRadius * 0.34))
        let earthTimeSize = max(16, min(23, earthSphereRadius * 0.155))
        let earthMaxWidth = max(150, earthSphereRadius * 1.56)
        let isShowingInspectedEvent: Bool = {
            guard case .hoveredEvent(let item) = centerState.source,
                  case .event(let insp, _) = state.effectiveInspectedTarget else { return false }
            return insp.id == item.id
        }()
        let inspectedEventNotes: String? = {
            guard isShowingInspectedEvent,
                  case .hoveredEvent(let item) = centerState.source else { return nil }
            let trimmed = item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }()
        let earthOffsetY: CGFloat = onEarth
            ? (inspectedEventNotes != nil ? -earthSphereRadius * 0.31 : -earthSphereRadius * 0.26)
            : (inspectedEventNotes != nil ? -14 * scale : 0)
        let activeDayOffset: Int = {
            if spinController.isActive, let live = spinController.liveDayOffsetFromToday {
                return live
            }
            return DateFormatting.daysBetween(state.todayString, state.selectedDate) ?? 0
        }()
        let dayOffsetBadge: String? = activeDayOffset == 0 ? nil : (activeDayOffset > 0 ? "+\(activeDayOffset) d" : "\(activeDayOffset) d")

        if onEarth, spinController.isActive {
            let spinClockMinute = mod1440(Int(spinController.liveMinute.rounded()))
            let steadyTitle: String = {
                if case .currentRoutine(let block) = centerState.source {
                    return block.title
                }
                if case .activeEvent(let item) = centerState.source {
                    return item.title
                }
                return "今日"
            }()
            let displayTitle = spinController.liveTitle.isEmpty ? steadyTitle : spinController.liveTitle
            VStack(spacing: 6 * scale) {
                Text(displayTitle)
                    .font(.system(size: earthTitleSize, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(primaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 12)
                    .id(displayTitle)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.14), value: displayTitle)
                    .frame(minHeight: earthTitleSize * 1.25, alignment: .bottom)
                HStack(spacing: 8) {
                    Text(DateFormatting.formatMinute(spinClockMinute))
                        .font(.system(size: earthTimeSize, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.92))
                    if let badge = dayOffsetBadge {
                        spinBadgePill(badge, warmInk: warmInk, fontSize: earthTimeSize)
                    }
                }
            }
            .frame(maxWidth: earthMaxWidth)
            .shadow(color: Color.black.opacity(0.68), radius: 10, x: 0, y: 2)
            .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
            .offset(y: earthOffsetY)
            .allowsHitTesting(false)
        } else if onEarth, let scrubMin = middleDragMinute {
            let scrubMinuteInt = mod1440(Int(scrubMin.rounded()))
            let scrubState = RingLayoutEngine.resolveCenterState(
                nowMinute: scrubMinuteInt,
                hovered: nil,
                routines: state.routineBlocks,
                timedEvents: state.isViewingToday ? state.scheduledItemsForSelectedDay : []
            )
            let scrubTitle = scrubState.title.isEmpty ? "今日" : scrubState.title
            VStack(spacing: 6 * scale) {
                if scrubState.isEvent {
                    Circle()
                        .fill(Palette.eventColor(for: scrubState.colorKey))
                        .frame(width: 7 * scale, height: 7 * scale)
                }
                Text(scrubTitle)
                    .font(.system(size: earthTitleSize, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(primaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 12)
                Text(DateFormatting.formatMinute(scrubMinuteInt))
                    .font(.system(size: earthTimeSize, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(warmInk)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: earthMaxWidth)
            .shadow(color: Color.black.opacity(0.68), radius: 10, x: 0, y: 2)
            .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
            .offset(y: earthOffsetY)
            .allowsHitTesting(false)
        } else if let drag = eventDrag {
            let oldText: String = {
                if let e = drag.origEnd {
                    return formatRange(drag.origStart, e)
                }
                return DateFormatting.formatMinute(drag.origStart)
            }()
            let newText: String = {
                if let e = drag.currentEnd {
                    return formatRange(drag.currentStart, e)
                }
                return DateFormatting.formatMinute(drag.currentStart)
            }()
            VStack(spacing: 6) {
                Circle()
                    .fill(Palette.eventColor(for: drag.item.colorKey))
                    .frame(width: 7 * scale, height: 7 * scale)
                Text(drag.item.title)
                    .font(.system(size: onEarth ? earthTitleSize : max(16, min(24, diameter * 0.125)), weight: .semibold))
                    .tracking(onEarth ? -0.5 : 0)
                    .foregroundStyle(primaryInk)
                    .lineLimit(onEarth ? 2 : 1)
                    .minimumScaleFactor(0.72)
                Text(newText)
                    .font(.system(size: onEarth ? earthTimeSize : max(14, min(20, diameter * 0.11)), weight: .semibold, design: .monospaced))
                    .foregroundStyle(onEarth ? warmInk : Palette.eventColor(for: drag.item.colorKey))
                if newText != oldText {
                    Text("原 \(oldText)")
                        .font(.system(size: 11 * scale, design: .monospaced))
                        .foregroundStyle(mutedInk)
                }
            }
            .frame(maxWidth: onEarth ? earthMaxWidth : nil)
            .shadow(color: onEarth ? Color.black.opacity(0.72) : .clear, radius: 8, x: 0, y: 1)
            .offset(y: earthOffsetY)
            .allowsHitTesting(false)
        } else if state.isEditingRoutine,
                  let selID = state.selectedRoutineID,
                  let sel = state.routineBlocks.first(where: { $0.id == selID }) {
            let bDrag = (routineBodyDrag?.blockID == selID) ? routineBodyDrag : nil
            let s = bDrag?.currentStart ?? sel.startMinute
            let e = bDrag?.currentEnd ?? sel.endMinute
            let dur = (e >= s) ? (e - s) : (1440 - s + e)
            VStack(spacing: 6) {
                Circle()
                    .fill(Palette.routineInk(for: sel.colorKey))
                    .frame(width: 7 * scale, height: 7 * scale)
                Text(sel.title)
                    .font(.system(size: onEarth ? earthTitleSize : max(17, min(25, diameter * 0.13)), weight: .semibold))
                    .tracking(onEarth ? -0.5 : 0)
                    .foregroundStyle(primaryInk)
                    .lineLimit(onEarth ? 2 : 1)
                    .minimumScaleFactor(0.72)
                Text(formatRange(s, e))
                    .font(.system(size: onEarth ? earthTimeSize : max(12.5, min(16, diameter * 0.088)), weight: .medium, design: .monospaced))
                    .foregroundStyle(secondaryInk)
                Text(bDrag != nil && (s != bDrag!.origStart || e != bDrag!.origEnd)
                     ? "原 \(formatRange(bDrag!.origStart, bDrag!.origEnd))"
                     : DateFormatting.formatDuration(dur))
                    .font(.system(size: 11 * scale))
                    .foregroundStyle(mutedInk)
            }
            .frame(maxWidth: onEarth ? earthMaxWidth : nil)
            .shadow(color: onEarth ? Color.black.opacity(0.72) : .clear, radius: 8, x: 0, y: 1)
            .offset(y: earthOffsetY)
            .allowsHitTesting(false)
        } else {
            let dotColor = Palette.colorFor(key: centerState.colorKey, isEvent: centerState.isEvent)
            let showClock = !centerState.isHovered && !centerState.isEvent

            VStack(spacing: showClock ? 6 * scale : 7 * scale) {
                if showClock {
                    if onEarth {
                        if state.clockMode == .clock {
                            if let next = state.nextUpcomingEvent {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(Palette.eventColor(for: next.colorKey))
                                        .frame(width: 5 * scale, height: 5 * scale)
                                    Text(next.title)
                                        .font(.system(size: max(11, min(13.5, 11.5 * scale)), weight: .medium))
                                        .foregroundStyle(Color.white.opacity(0.74))
                                        .lineLimit(1)
                                    if let start = next.startMinute {
                                        Text(DateFormatting.formatMinute(start))
                                            .font(.system(size: max(10.5, min(12.5, 11 * scale)), weight: .regular, design: .monospaced))
                                            .foregroundStyle(Color.white.opacity(0.58))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .transition(.opacity)
                            }

                            let routineTitle: String = {
                                if case .currentRoutine(let block) = centerState.source {
                                    return block.title
                                }
                                return "今日"
                            }()
                            Text(routineTitle)
                                .font(.system(size: earthTitleSize, weight: .semibold))
                                .tracking(-0.5)
                                .foregroundStyle(primaryInk)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                                .padding(.horizontal, 12)

                            HStack(spacing: 8) {
                                Text(DateFormatting.formatClock(state.now, showSeconds: false))
                                    .font(.system(size: earthTimeSize, weight: .medium, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(secondaryInk)
                                    .contentTransition(.numericText())
                                    .animation(Motion.snappy, value: state.currentMinute)
                                if let badge = dayOffsetBadge {
                                    spinBadgePill(badge, warmInk: warmInk, fontSize: earthTimeSize)
                                }
                            }
                        } else {
                            if let next = state.nextUpcomingEvent, let mins = state.remainingMinutesUntilNextEvent {
                                Text(next.title)
                                    .font(.system(size: earthTitleSize, weight: .semibold))
                                    .tracking(-0.5)
                                    .foregroundStyle(primaryInk)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.72)
                                    .padding(.horizontal, 12)

                                HStack(spacing: 8) {
                                    Text(DateFormatting.formatCalmCountdown(remainingMinutes: mins))
                                        .font(.system(size: earthTimeSize, weight: .medium, design: .monospaced))
                                        .foregroundStyle(warmInk)
                                        .contentTransition(.numericText())
                                    if let badge = dayOffsetBadge {
                                        spinBadgePill(badge, warmInk: warmInk, fontSize: earthTimeSize)
                                    }
                                }
                            } else {
                                let routineTitle: String = {
                                    if case .currentRoutine(let block) = centerState.source {
                                        return block.title
                                    }
                                    return "今日"
                                }()
                                Text(routineTitle)
                                    .font(.system(size: earthTitleSize, weight: .semibold))
                                    .tracking(-0.5)
                                    .foregroundStyle(primaryInk)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.72)
                                    .padding(.horizontal, 12)

                                HStack(spacing: 8) {
                                    Text(DateFormatting.formatClock(state.now, showSeconds: false))
                                        .font(.system(size: earthTimeSize, weight: .medium, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(secondaryInk)
                                        .contentTransition(.numericText())
                                    if let badge = dayOffsetBadge {
                                        spinBadgePill(badge, warmInk: warmInk, fontSize: earthTimeSize)
                                    }
                                }
                            }
                        }
                    } else if state.clockMode == .clock {
                        if let next = state.nextUpcomingEvent {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Palette.eventColor(for: next.colorKey))
                                    .frame(width: 5 * scale, height: 5 * scale)
                                Text(next.title)
                                    .font(.system(size: max(11, min(13.5, 11.5 * scale)), weight: .medium))
                                    .foregroundStyle(secondaryInk)
                                    .lineLimit(1)
                                if let start = next.startMinute {
                                    Text(DateFormatting.formatMinute(start))
                                        .font(.system(size: max(10.5, min(12.5, 11 * scale)), weight: .regular, design: .monospaced))
                                        .foregroundStyle(mutedInk)
                                }
                            }
                            .padding(.horizontal, 10)
                            .transition(.opacity)
                        }

                        Text(DateFormatting.formatClock(state.now, showSeconds: false))
                            .font(.system(size: max(32, min(68, diameter * 0.27)), weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(primaryInk)
                            .contentTransition(.numericText())
                            .animation(Motion.snappy, value: state.currentMinute)

                        if case .currentRoutine(let block) = centerState.source {
                            Text(block.title)
                                .font(.system(size: max(13, min(16, 13 * scale)), weight: .regular))
                                .foregroundStyle(secondaryInk)
                        }
                    } else {
                        if let mins = state.remainingMinutesUntilNextEvent {
                            styledChineseCountdown(minutes: mins, diameter: diameter)
                            if let next = state.nextUpcomingEvent {
                                Text(next.title)
                                    .font(.system(size: max(13, min(16, 13 * scale)), weight: .regular))
                                    .foregroundStyle(secondaryInk)
                                    .lineLimit(1)
                            }
                        } else {
                            Text("—")
                                .font(.system(size: max(28, min(52, diameter * 0.23)), weight: .regular, design: .monospaced))
                                .foregroundStyle(mutedInk)
                        }
                    }
                } else {
                    let isLiveHoveredRoutineTime: Bool = {
                        guard onEarth,
                              state.hoveredRingTarget != nil,
                              hoverPointerMinute != nil,
                              case .hoveredRoutine = centerState.source else { return false }
                        return true
                    }()
                    let isInspectedRoutineClickedTime: Bool = {
                        guard onEarth, !isLiveHoveredRoutineTime, let _ = state.inspectedRingMinute,
                              case .hoveredRoutine(let block) = centerState.source,
                              case .routine(let insp) = state.effectiveInspectedTarget else { return false }
                        return insp.id == block.id
                    }()
                    let isShowingRoutinePointerTime = isLiveHoveredRoutineTime || isInspectedRoutineClickedTime
                    let isShowingCountdown: Bool = {
                        guard state.clockMode == .countdown else { return false }
                        switch centerState.source {
                        case .hoveredEvent(let item), .activeEvent(let item):
                            return !item.isCompleted && state.calmCountdownLabel(for: item) != nil
                        default:
                            return false
                        }
                    }()
                    let subtitleText: String = {
                        if isLiveHoveredRoutineTime, let liveHoverMin = hoverPointerMinute {
                            return DateFormatting.formatMinute(mod1440(Int(liveHoverMin.rounded())))
                        }
                        if isInspectedRoutineClickedTime, let clickedMin = state.inspectedRingMinute {
                            return DateFormatting.formatMinute(mod1440(Int(clickedMin.rounded())))
                        }
                        return centerSubtitle(for: centerState)
                    }()

                    if !onEarth || centerState.isEvent {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 6.5 * scale, height: 6.5 * scale)
                    }

                    Text(centerState.title)
                        .font(.system(size: onEarth ? earthTitleSize : max(16, min(26, diameter * 0.125)), weight: .semibold))
                        .tracking(onEarth ? -0.5 : 0)
                        .foregroundStyle(primaryInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .padding(.horizontal, 12)

                    HStack(spacing: 8) {
                        Text(subtitleText)
                            .font(.system(size: onEarth ? earthTimeSize : max(12, min(15, 12 * scale)), weight: (onEarth && (isShowingCountdown || isShowingRoutinePointerTime)) ? .medium : .regular, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle((onEarth && (isShowingCountdown || isShowingRoutinePointerTime)) ? warmInk : secondaryInk)
                            .lineLimit(1)
                        if onEarth, let badge = dayOffsetBadge {
                            spinBadgePill(badge, warmInk: warmInk, fontSize: earthTimeSize)
                        }
                    }

                    if let notes = inspectedEventNotes {
                        Text(notes)
                            .font(.system(size: onEarth ? max(11.5, min(13.5, earthSphereRadius * 0.088)) : max(11.5, min(13.5, 11.5 * scale)), weight: .regular))
                            .foregroundStyle(onEarth ? Color.white.opacity(0.76) : secondaryInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(onEarth ? 2 : 3)
                            .padding(.horizontal, onEarth ? 14 : 12)
                            .padding(.top, 2)
                            .transition(.opacity.combined(with: .offset(y: 4)))
                    }
                }
            }
            .frame(maxWidth: onEarth ? earthMaxWidth : max(124, diameter - 4))
            .shadow(color: onEarth ? Color.black.opacity(0.68) : .clear, radius: 10, x: 0, y: 2)
            .shadow(color: onEarth ? Color.black.opacity(0.45) : .clear, radius: 3, x: 0, y: 1)
            .offset(y: earthOffsetY)
            .id(transitionKey(centerState: centerState, showClock: showClock, onEarth: onEarth))
            .transition(.opacity.combined(with: .scale(scale: 0.97)).combined(with: .offset(y: 3)))
            .animation(.spring(response: 0.15, dampingFraction: 0.88), value: centerState.source)
            .animation(Motion.snappy, value: inspectedEventNotes != nil)
            .animation(Motion.snappy, value: state.clockMode)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func styledChineseCountdown(minutes: Int, diameter: CGFloat) -> some View {
        let numSize = max(28, min(60, diameter * 0.25))
        let unitSize = max(14, numSize * 0.42)

        if minutes <= 0 {
            Text("已结束")
                .font(.system(size: numSize * 0.65, weight: .medium))
                .foregroundStyle(Palette.inkMuted)
        } else if minutes < 60 {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(minutes)")
                    .font(.system(size: numSize, weight: .medium, design: .monospaced))
                Text("分")
                    .font(.system(size: unitSize, weight: .regular))
            }
            .foregroundStyle(Palette.accentWarm)
            .contentTransition(.numericText())
        } else if minutes < 1440 {
            let h = minutes / 60
            let m = minutes % 60
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(h)")
                    .font(.system(size: numSize, weight: .medium, design: .monospaced))
                Text("时")
                    .font(.system(size: unitSize, weight: .regular))
                    .padding(.trailing, m > 0 ? 5 : 0)
                if m > 0 {
                    Text("\(m)")
                        .font(.system(size: numSize, weight: .medium, design: .monospaced))
                    Text("分")
                        .font(.system(size: unitSize, weight: .regular))
                }
            }
            .foregroundStyle(Palette.accentWarm)
            .contentTransition(.numericText())
        } else {
            let d = minutes / 1440
            let h = (minutes % 1440) / 60
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(d)")
                    .font(.system(size: numSize, weight: .medium, design: .monospaced))
                Text("天")
                    .font(.system(size: unitSize, weight: .regular))
                    .padding(.trailing, h > 0 ? 5 : 0)
                if h > 0 {
                    Text("\(h)")
                        .font(.system(size: numSize, weight: .medium, design: .monospaced))
                    Text("时")
                        .font(.system(size: unitSize, weight: .regular))
                }
            }
            .foregroundStyle(Palette.accentWarm)
            .contentTransition(.numericText())
        }
    }

    private func centerSubtitle(for centerState: RingCenterState) -> String {
        switch centerState.source {
        case .hoveredEvent(let item), .activeEvent(let item):
            if state.clockMode == .countdown, !item.isCompleted,
               let cd = state.calmCountdownLabel(for: item) {
                return cd
            }
            return item.timeDisplayLabel ?? ""
        case .hoveredRoutine(let block), .currentRoutine(let block):
            return block.timeRangeLabel
        case .idle:
            return ""
        }
    }

    private func transitionKey(centerState: RingCenterState, showClock: Bool, onEarth: Bool) -> String {
        let modeTag = onEarth ? "earth-" : ""
        if showClock {
            return "\(modeTag)clock-\(state.clockMode.rawValue)"
        }
        switch centerState.source {
        case .hoveredEvent(let item): return "\(modeTag)he-\(item.id)"
        case .hoveredRoutine(let block): return "\(modeTag)hr-\(block.id)"
        case .activeEvent(let item): return "\(modeTag)ae-\(item.id)"
        case .currentRoutine(let block): return "\(modeTag)cr-\(block.id)"
        case .idle: return "\(modeTag)idle"
        }
    }
}
