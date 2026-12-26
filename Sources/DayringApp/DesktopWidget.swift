import SwiftUI
import AppKit
import DayringCore

/// Non-activating borderless panel that sits gracefully on the desktop layer without stealing focus.
private final class DesktopWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    static let shared = DesktopWidgetController()

    private weak var state: AppState?
    private var panel: DesktopWidgetPanel?
    private var onRequestOpenMainWindow: (() -> Void)?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private var currentSide: CGFloat {
        (state?.desktopWidgetSize == "medium") ? 216 : 176
    }

    private var currentCornerRadius: CGFloat {
        (state?.desktopWidgetSize == "medium") ? 28 : 24
    }

    func attach(state: AppState, onOpenMain: @escaping () -> Void) {
        self.state = state
        self.onRequestOpenMainWindow = onOpenMain
        syncVisibility()
    }

    func syncVisibility() {
        guard let state else { return }
        if state.desktopWidgetEnabled {
            let p = ensurePanel(state: state)
            syncSize()
            syncWindowLevel()
            p.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    func syncSize() {
        guard let panel else { return }
        let side = currentSide
        let radius = currentCornerRadius
        let oldFrame = panel.frame
        let newOrigin = CGPoint(x: oldFrame.maxX - side, y: oldFrame.maxY - side)
        let newFrame = NSRect(origin: newOrigin, size: NSSize(width: side, height: side))
        panel.setFrame(newFrame, display: true, animate: true)

        if #available(macOS 26.0, *), let glass = panel.contentView as? NSGlassEffectView {
            glass.cornerRadius = radius
            glass.frame = NSRect(x: 0, y: 0, width: side, height: side)
            glass.contentView?.frame = NSRect(x: 0, y: 0, width: side, height: side)
        } else if let view = panel.contentView {
            view.frame = NSRect(x: 0, y: 0, width: side, height: side)
            view.layer?.cornerRadius = radius
        }
        state?.saveWidgetOrigin(newOrigin)
    }

    func syncWindowLevel() {
        guard let panel, let state else { return }
        if state.desktopWidgetPinnedTop {
            panel.level = .floating
        } else {
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        }
    }

    func repositionToDefault() {
        guard let panel else { return }
        let origin = defaultOrigin()
        panel.setFrameOrigin(origin)
        state?.saveWidgetOrigin(origin)
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        state?.saveWidgetOrigin(panel.frame.origin)
    }

    private func defaultOrigin() -> CGPoint {
        let side = currentSide
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(
            x: visible.maxX - side - 36,
            y: visible.maxY - side - 36
        )
    }

    private func clampedOrigin(_ origin: CGPoint) -> CGPoint {
        let side = currentSide
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return origin }
        let candidate = NSRect(origin: origin, size: NSSize(width: side, height: side))
        if screens.contains(where: { $0.visibleFrame.intersects(candidate.insetBy(dx: 24, dy: 24)) }) {
            return origin
        }
        return defaultOrigin()
    }

    private func ensurePanel(state: AppState) -> DesktopWidgetPanel {
        if let panel { return panel }

        let side = currentSide
        let radius = currentCornerRadius
        let initialOrigin = state.savedWidgetOrigin().map { clampedOrigin($0) } ?? defaultOrigin()
        let frame = NSRect(x: initialOrigin.x, y: initialOrigin.y, width: side, height: side)

        let p = DesktopWidgetPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.appearance = NSAppearance(named: .darkAqua)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.delegate = self

        let openMain: () -> Void = { [weak self] in
            self?.onRequestOpenMainWindow?()
        }

        if #available(macOS 26.0, *) {
            let hosting = NSHostingView(
                rootView: DesktopMiniRingWidgetView(state: state, showsFallbackRim: false, onOpenMain: openMain)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: side, height: side)
            hosting.autoresizingMask = [.width, .height]
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor

            let glass = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: side, height: side))
            glass.style = .clear
            glass.cornerRadius = radius
            glass.tintColor = nil
            glass.contentView = hosting
            p.contentView = glass
        } else {
            let hosting = NSHostingView(
                rootView: DesktopMiniRingWidgetView(state: state, showsFallbackRim: true, onOpenMain: openMain)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: side, height: side)
            hosting.autoresizingMask = [.width, .height]
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor

            let blur = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: side, height: side))
            blur.material = .hudWindow
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = radius
            blur.layer?.cornerCurve = .continuous
            blur.layer?.masksToBounds = true
            blur.addSubview(hosting)
            p.contentView = blur
        }

        self.panel = p
        return p
    }
}

/// Pure monochrome white-and-gray plump single-ring desktop widget.
/// Displays only the inner routine donut ring (subtle rounded corners) and large balanced center text (+ optional calm countdown).
struct DesktopMiniRingWidgetView: View {
    @ObservedObject var state: AppState
    let showsFallbackRim: Bool
    let onOpenMain: () -> Void

    @State private var hoveredTarget: RingTarget? = nil

    private var widgetSide: CGFloat {
        state.desktopWidgetSize == "medium" ? 216 : 176
    }

    private var widgetCornerRadius: CGFloat {
        state.desktopWidgetSize == "medium" ? 28 : 24
    }

    var body: some View {
        let side = widgetSide
        let scale = side / 176.0
        let pad: CGFloat = (side == 216) ? 19 : 16
        let centerState = state.todayCenterState(hovered: hoveredTarget)
        let hasHover = (hoveredTarget != nil)
        let rawTitle = centerState.title.isEmpty ? "留白" : centerState.title
        let formatted = balancedWidgetTitle(rawTitle, scale: scale)
        let countdownText = state.desktopWidgetShowCountdown ? state.todayCenterRemainingLabel(for: centerState) : nil

        ZStack {
            if showsFallbackRim {
                RoundedRectangle(cornerRadius: widgetCornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.32),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }

            GeometryReader { geo in
                let ringSide = min(geo.size.width, geo.size.height)
                let center = CGPoint(x: geo.size.width / 2.0, y: geo.size.height / 2.0)

                let outerRadius = ringSide / 2.0
                let thickness = ringSide * 0.19
                let innerRadius = outerRadius - thickness
                let baseRadius = (innerRadius + outerRadius) / 2.0
                let routineHalfGapDeg = 1.25

                ZStack {
                    ForEach(state.routineBlocks) { block in
                        let isHovered = (hoveredTarget == .routine(block))
                        let isCurrent = !hasHover && block.contains(minute: state.currentMinute)

                        let effDur = block.durationMinutes
                        let rawStart = RingLayoutEngine.angleDegrees(forMinute: Double(block.startMinute))
                        let rawEnd = rawStart + (Double(effDur) / 1440.0) * 360.0
                        let span = rawEnd - rawStart
                        let inset = min(routineHalfGapDeg, max(0, (span - 1.5) / 2.0))
                        let startDeg = rawStart + inset
                        let endDeg = max(startDeg + 0.6, rawEnd - inset)

                        let fillOpacity: Double = isHovered ? 0.56 : (isCurrent ? 0.46 : 0.16)
                        let expand: CGFloat = isHovered ? 1.0 : 0

                        RoundedAnnularSectorShape(
                            startDegrees: startDeg,
                            endDegrees: endDeg,
                            innerRadius: innerRadius - expand,
                            outerRadius: outerRadius + expand,
                            cornerRadius: 2.4 * scale
                        )
                        .fill(Color.white.opacity(fillOpacity))
                        .animation(.easeOut(duration: 0.14), value: isHovered)
                    }

                    miniTimePointer(
                        minute: state.currentFractionalMinute,
                        innerRadius: innerRadius - 1.8 * scale,
                        center: center,
                        scale: scale
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Circle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = RingLayoutEngine.hitTest(
                            point: location,
                            center: center,
                            baseRadius: baseRadius,
                            baseThickness: thickness,
                            eventThickness: 0,
                            baseToEventGap: 0,
                            trackGap: 0,
                            tolerance: 4,
                            routines: state.routineBlocks,
                            tracks: []
                        )
                        if hit != hoveredTarget {
                            withAnimation(.easeOut(duration: 0.14)) {
                                hoveredTarget = hit
                            }
                        }
                    case .ended:
                        if hoveredTarget != nil {
                            withAnimation(.easeOut(duration: 0.14)) {
                                hoveredTarget = nil
                            }
                        }
                    }
                }
            }
            .padding(pad)

            VStack(spacing: 3 * scale) {
                Text(formatted.text)
                    .font(.system(size: formatted.fontSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.96))
                    .multilineTextAlignment(.center)
                    .lineSpacing(1.5)
                    .lineLimit(2)
                    .minimumScaleFactor(0.80)
                    .frame(maxWidth: side - 28)

                if let countdownText {
                    Text(countdownText)
                        .font(.system(size: 11.2 * scale, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .contentTransition(.numericText())
                }
            }
            .id(rawTitle)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .animation(.easeOut(duration: 0.14), value: rawTitle)
            .allowsHitTesting(false)
        }
        .frame(width: side, height: side)
        .contentShape(RoundedRectangle(cornerRadius: widgetCornerRadius, style: .continuous))
        .onTapGesture(count: 2) {
            onOpenMain()
        }
        .contextMenu {
            Button("打开 Dayring") {
                onOpenMain()
            }
            Button(state.desktopWidgetSize == "medium" ? "切换为小号 (176)" : "切换为中号 (216)") {
                state.setDesktopWidgetSize(state.desktopWidgetSize == "medium" ? "small" : "medium")
            }
            Button(state.desktopWidgetShowCountdown ? "隐藏剩余倒计时" : "显示剩余倒计时") {
                state.setDesktopWidgetShowCountdown(!state.desktopWidgetShowCountdown)
            }
            Button(state.desktopWidgetPinnedTop ? "改为贴合桌面" : "改为置顶悬浮") {
                state.setDesktopWidgetPinnedTop(!state.desktopWidgetPinnedTop)
            }
            Button("重置位置") {
                state.resetWidgetOrigin()
            }
            Divider()
            Button("关闭桌面小组件") {
                state.setDesktopWidgetEnabled(false)
            }
        }
    }

    private func miniTimePointer(minute: Double, innerRadius: CGFloat, center: CGPoint, scale: CGFloat) -> some View {
        let angleRad = RingLayoutEngine.angleRadians(forMinute: minute)
        let tipR = innerRadius + 0.6 * scale
        let baseR = innerRadius - 4.5 * scale
        let halfBase = Double(3.0 * scale)
        let perpX = -sin(angleRad)
        let perpY = cos(angleRad)

        let tip = CGPoint(x: center.x + cos(angleRad) * tipR, y: center.y + sin(angleRad) * tipR)
        let baseCenter = CGPoint(x: center.x + cos(angleRad) * baseR, y: center.y + sin(angleRad) * baseR)
        let left = CGPoint(x: baseCenter.x + perpX * halfBase, y: baseCenter.y + perpY * halfBase)
        let right = CGPoint(x: baseCenter.x - perpX * halfBase, y: baseCenter.y - perpY * halfBase)

        return Path { p in
            p.move(to: tip)
            p.addLine(to: left)
            p.addLine(to: right)
            p.closeSubpath()
        }
        .fill(Color.white.opacity(0.95))
        .allowsHitTesting(false)
    }

    private func isWide(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        return scalar.value > 0x2E80
    }

    private func charWeight(_ ch: Character) -> Double {
        if ch.isWhitespace { return 0.35 }
        return isWide(ch) ? 1.0 : 0.56
    }

    private func balancedWidgetTitle(_ raw: String, scale: CGFloat) -> (text: String, fontSize: CGFloat) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("留白", 24.0 * scale) }

        let chars = Array(trimmed)
        let weights = chars.map(charWeight)
        let totalWeight = weights.reduce(0, +)

        if totalWeight <= 2.5 {
            return (trimmed, 24.0 * scale)
        } else if totalWeight <= 4.5 {
            return (trimmed, 20.5 * scale)
        } else if totalWeight <= 6.5 {
            return (trimmed, 18.5 * scale)
        }

        let target = totalWeight / 2.0
        let minHalfWeight = max(2.0, totalWeight * 0.34)
        var bestIdx: Int? = nil
        var bestScore = Double.infinity
        var bestMaxHalf = totalWeight

        var prefixSum = 0.0
        for i in 1..<chars.count {
            prefixSum += weights[i - 1]
            let leftW = prefixSum
            let rightW = totalWeight - prefixSum
            guard leftW >= minHalfWeight && rightW >= minHalfWeight else { continue }

            var score = abs(leftW - target)
            let prev = chars[i - 1]
            let curr = chars[i]
            let isNaturalBreak = prev.isWhitespace || curr.isWhitespace
                || prev.isPunctuation || curr.isPunctuation
                || (isWide(prev) != isWide(curr))
            if isNaturalBreak {
                score -= 0.65
            }
            if score < bestScore {
                bestScore = score
                bestIdx = i
                bestMaxHalf = max(leftW, rightW)
            }
        }

        if let split = bestIdx {
            let line1 = String(chars[0..<split]).trimmingCharacters(in: .whitespaces)
            let line2 = String(chars[split..<chars.count]).trimmingCharacters(in: .whitespaces)
            if !line1.isEmpty && !line2.isEmpty {
                let baseSize: CGFloat = bestMaxHalf <= 5.5 ? 17.5 : (bestMaxHalf <= 7.2 ? 16.0 : 14.5)
                return ("\(line1)\n\(line2)", baseSize * scale)
            }
        }

        return (trimmed, 16.0 * scale)
    }
}
