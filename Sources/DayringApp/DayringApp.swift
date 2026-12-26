import SwiftUI
import AppKit
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let sharedState = AppState()
    private weak var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if NotificationService.isBundleAvailable {
            UNUserNotificationCenter.current().delegate = self
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            for window in NSApp.windows where !(window is NSPanel) {
                self.mainWindow = window
                window.isReleasedWhenClosed = false
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.isMovableByWindowBackground = false
                window.backgroundColor = NSColor(srgbRed: 0x23 / 255.0, green: 0x25 / 255.0, blue: 0x24 / 255.0, alpha: 1.0)
                window.minSize = NSSize(width: 1040, height: 680)
                window.center()
                window.makeKeyAndOrderFront(nil)
            }
            DesktopWidgetController.shared.attach(state: self.sharedState) { [weak self] in
                self?.showMainWindow()
            }
            QuickCaptureController.shared.attach(state: self.sharedState)
        }
    }

    func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindow ?? NSApp.windows.first(where: { !($0 is NSPanel) }) {
            mainWindow = window
            window.makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !DesktopWidgetController.shared.isVisible
    }
}

private struct SidebarSpaceAdapter: View {
    @ObservedObject var state: AppState
    @ObservedObject var transition: EarthTransitionState

    private var isSpace: Bool {
        guard state.selectedTab == .today && state.todayScope == .today else { return false }
        if transition.isTransitioning {
            return transition.isSpaceChromeActive
        }
        return state.earthModeEnabled
    }

    var body: some View {
        ConcaveSidebar(selectedTab: $state.selectedTab, isSpaceCanvas: isSpace)
    }
}

private struct StarfieldWipeBackdrop: View {
    @ObservedObject var state: AppState
    @ObservedObject var transition: EarthTransitionState

    var body: some View {
        let onTodayRing = (state.selectedTab == .today && state.todayScope == .today)
        let starAlpha = transition.starfieldOpacity
        let shouldShow = onTodayRing && (state.earthModeEnabled || starAlpha > 0.001)

        if shouldShow {
            StarfieldCanvasView(
                motion: state.spaceMotion,
                isAppActive: state.isAppActive || transition.isTransitioning,
                viewLatDeg: state.earthLatitude,
                opticalCenter: nil
            )
            .ignoresSafeArea()
            .opacity(transition.isTransitioning ? starAlpha : 1.0)
            .transition(.opacity)
        }
    }
}

struct RootView: View {
    @ObservedObject var state: AppState
    @State private var keyMonitor: Any? = nil

    var body: some View {
        HStack(spacing: 0) {
            SidebarSpaceAdapter(state: state, transition: state.earthTransition)

            ZStack {
                Palette.canvas
                    .ignoresSafeArea()

                StarfieldWipeBackdrop(state: state, transition: state.earthTransition)

                Group {
                    switch state.selectedTab {
                    case .today:
                        TodayView(state: state)
                    case .calendar:
                        CalendarView(state: state)
                    case .quadrant:
                        QuadrantView(state: state)
                    case .anniversary:
                        AnniversaryView(state: state)
                    case .settings:
                        SettingsView(state: state)
                    }
                }
                .id(state.selectedTab)
                .transition(.opacity.combined(with: .offset(y: 4)))
            }
            .coordinateSpace(name: "rootCanvas")
            .onPreferenceChange(RingCenterPreferenceKey.self) { point in
                if let point {
                    state.earthTransition.ringCenterInRoot = point
                }
            }
            .animation(Motion.cardSpring, value: state.selectedTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if let message = state.toastMessage {
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(Palette.darkCard)
                                .shadow(color: Color.black.opacity(0.16), radius: 14, x: 0, y: 6)
                        )
                        .padding(.top, 18)
                        .transition(.opacity.combined(with: .offset(y: -6)).combined(with: .scale(scale: 0.96)))
                        .allowsHitTesting(false)
                }
            }
        }
        .background(Palette.sidebarBG)
        .ignoresSafeArea()
        .frame(minWidth: 1040, minHeight: 680)
        .onAppear(perform: installShortcutMonitor)
        .onDisappear(perform: removeShortcutMonitor)
    }

    private func installShortcutMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak state] event in
            guard let state else { return event }
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            let keyWin = NSApp.keyWindow
            let isTypingInText = (keyWin?.firstResponder is NSTextView)
            let hasSheetOrPopover = (keyWin?.attachedSheet != nil) || (keyWin.map { String(describing: type(of: $0)).contains("Popover") } ?? false)

            // Routine Ring Editing shortcuts (Enter to finish, Backspace to delete, Esc to exit)
            if state.isEditingRoutine && mods.isEmpty && !hasSheetOrPopover {
                if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
                    state.finishRoutineEditing()
                    return nil
                }
                if event.keyCode == 53 { // Escape
                    state.finishRoutineEditing()
                    return nil
                }
                if (event.keyCode == 51 || event.keyCode == 117) && !isTypingInText { // Backspace / Forward Delete
                    state.deleteSelectedRoutineBlock()
                    return nil
                }
                return event
            }

            // Global Quick Capture fallback inside app (Control + Space, NOT Command)
            if mods == .control && event.keyCode == 49 {
                QuickCaptureController.shared.toggle()
                return nil
            }

            // Global Undo (⌘Z) when not editing text or inside a modal sheet/popover
            if mods == .command && event.keyCode == 6 && !isTypingInText && !hasSheetOrPopover {
                state.undo()
                return nil
            }

            // Primary tab navigation (⌘1–⌘4)
            if mods == .command && !hasSheetOrPopover {
                let tabByKeyCode: [UInt16: NavTab] = [
                    18: .today,
                    19: .calendar,
                    20: .quadrant,
                    21: .anniversary
                ]
                if let targetTab = tabByKeyCode[event.keyCode] {
                    withAnimation(Motion.sidebarSpring) {
                        state.selectedTab = targetTab
                    }
                    return nil
                }
            }

            // Guard all navigation shortcuts when typing or inside sheets/popovers
            if isTypingInText || hasSheetOrPopover || !mods.isEmpty {
                return event
            }

            switch event.keyCode {
            case 48: // Tab: dedicated immersive panel toggle on Today Ring (never jumps pages elsewhere)
                if state.selectedTab == .today && state.todayScope == .today {
                    state.toggleTodayRightPanel()
                }
                return nil

            case 49: // Space: independent per-page countdown toggle
                withAnimation(Motion.snappy) {
                    if state.selectedTab == .today {
                        state.clockMode = (state.clockMode == .clock) ? .countdown : .clock
                    } else if state.selectedTab == .quadrant {
                        state.quadrantDateMode = (state.quadrantDateMode == .date) ? .countdown : .date
                    }
                }
                return (state.selectedTab == .today || state.selectedTab == .quadrant) ? nil : event

            case 14: // E: toggle 3D Earth day-night terminator ring mode on Today Ring
                if state.selectedTab == .today && state.todayScope == .today {
                    state.setEarthModeEnabled(!state.earthModeEnabled)
                    return nil
                }
                return event

            case 17: // T: toggle four-corner quadrants overlay around the Today Ring (Option B)
                if state.selectedTab == .today && state.todayScope == .today {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                        state.showCornerQuadrants.toggle()
                    }
                    return nil
                }
                return event

            case 53: // Esc: dismiss inspected ring item or corner quadrants overlay on Today Ring
                if state.selectedTab == .today && state.todayScope == .today && state.inspectedRingTarget != nil {
                    state.clearInspectedRingTarget()
                    return nil
                }
                if state.selectedTab == .today && state.todayScope == .today && state.showCornerQuadrants {
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.86)) {
                        state.showCornerQuadrants = false
                    }
                    return nil
                }
                return event

            case 123, 126: // Left / Up: previous day on Today Ring
                if state.selectedTab == .today && state.todayScope == .today {
                    state.shiftSelectedDate(by: -1)
                    return nil
                }
                return event

            case 124, 125: // Right / Down: next day on Today Ring
                if state.selectedTab == .today && state.todayScope == .today {
                    state.shiftSelectedDate(by: 1)
                    return nil
                }
                return event

            default:
                return event
            }
        }
    }

    private func removeShortcutMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

@main
struct DayringAppMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Dayring") {
            RootView(state: appDelegate.sharedState)
        }
        .defaultSize(width: 1180, height: 760)
        .windowStyle(.hiddenTitleBar)
    }
}
