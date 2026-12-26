import SwiftUI
import AppKit
import Carbon.HIToolbox
import DaylineCore

struct ParsedQuickTask: Equatable {
    var title: String
    var date: String
    var dateLabel: String
    var startMinute: Int?
    var endMinute: Int?
    var recurrence: RecurrenceRule
    var isImportant: Bool
    var highlightRanges: [NSRange]

    var timeLabel: String? {
        guard let s = startMinute else { return nil }
        if let e = endMinute {
            if e < s {
                return "\(DateFormatting.formatMinute(s))–次日\(DateFormatting.formatMinute(e))"
            }
            return "\(DateFormatting.formatMinute(s))–\(DateFormatting.formatMinute(e))"
        }
        return DateFormatting.formatMinute(s)
    }
}

enum QuickCaptureParser {
    static func parse(_ raw: String, todayString: String, now: Date = Date()) -> ParsedQuickTask {
        var working = raw
        var isImportant = false

        // Important flag (`!` or `！`)
        if working.contains("!") || working.contains("！") {
            isImportant = true
            working = working.replacingOccurrences(of: "!", with: " ")
                .replacingOccurrences(of: "！", with: " ")
        }

        let smart = SmartDateParser.parse(working, now: now)
        let smartRaw = SmartDateParser.parse(raw, now: now)
        let resolvedDate = smart.resolvedDate ?? todayString
        let dateLabel: String = {
            if let diff = DateFormatting.daysBetween(todayString, resolvedDate) {
                switch diff {
                case 0: return "今天"
                case 1: return "明天"
                case 2: return "后天"
                case -1: return "昨天"
                default: return DateFormatting.shortDateLabel(from: resolvedDate)
                }
            }
            return DateFormatting.shortDateLabel(from: resolvedDate)
        }()

        return ParsedQuickTask(
            title: smart.cleanedTitle,
            date: resolvedDate,
            dateLabel: dateLabel,
            startMinute: smart.startMinute,
            endMinute: smart.endMinute,
            recurrence: smart.recurrence ?? .none,
            isImportant: isImportant,
            highlightRanges: smartRaw.highlightRanges
        )
    }
}

private func globalHotKeyEventHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    if status == noErr && hotKeyID.signature == GlobalHotKeyManager.signature && hotKeyID.id == GlobalHotKeyManager.quickCaptureID {
        DispatchQueue.main.async {
            QuickCaptureController.shared.toggle()
        }
    }
    return noErr
}

final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()
    fileprivate static let signature: OSType = 0x444C4E45 // 'DLNE'
    fileprivate static let quickCaptureID: UInt32 = 1

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private(set) var isRegistered: Bool = false

    func registerControlSpace() {
        guard !isRegistered else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            globalHotKeyEventHandler,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        guard installStatus == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.quickCaptureID)
        // Explicitly Control + Space (NOT Command)
        let regStatus = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(controlKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        isRegistered = (regStatus == noErr)
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        isRegistered = false
    }
}

private final class QuickCaptureFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class QuickCaptureController: NSObject, NSWindowDelegate {
    static let shared = QuickCaptureController()

    private let panelWidth: CGFloat = 520
    private let panelHeight: CGFloat = 108

    private weak var state: AppState?
    private var panel: QuickCaptureFloatingPanel?
    private var sessionID = UUID()

    func attach(state: AppState) {
        self.state = state
        GlobalHotKeyManager.shared.registerControlSpace()
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard let state else { return }
        let p = ensurePanel(state: state)
        sessionID = UUID()
        if let hosting = p.contentView as? NSHostingView<QuickCaptureView> {
            hosting.rootView = QuickCaptureView(state: state, sessionID: sessionID) { [weak self] in
                self?.hide()
            }
        }
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = CGPoint(
            x: visible.midX - panelWidth / 2.0,
            y: visible.minY + visible.height * 0.68
        )
        p.setFrameOrigin(origin)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    private func ensurePanel(state: AppState) -> QuickCaptureFloatingPanel {
        if let panel { return panel }
        let p = QuickCaptureFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self

        let hosting = NSHostingView(rootView: QuickCaptureView(state: state, sessionID: sessionID) { [weak self] in
            self?.hide()
        })
        hosting.frame = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = hosting
        self.panel = p
        return p
    }
}

struct QuickCaptureView: View {
    @ObservedObject var state: AppState
    let sessionID: UUID
    let onClose: () -> Void

    @State private var text: String = ""
    @State private var focusTrigger: Int = 0

    private var parsed: ParsedQuickTask {
        QuickCaptureParser.parse(text, todayString: state.todayString, now: state.now)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle()
                    .fill(parsed.isImportant ? Palette.accentWarm : Palette.inkMuted.opacity(0.45))
                    .frame(width: 8, height: 8)

                SmartTitleField(
                    text: $text,
                    placeholder: "随手记… 例：后天下午两点半 体检 / mon 2pm call",
                    fontSize: 17.5,
                    fontWeight: .medium,
                    highlightRanges: parsed.highlightRanges,
                    focusTrigger: focusTrigger,
                    onReturn: submit,
                    onCmdReturn: submit,
                    onEscape: onClose
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Rectangle().fill(Palette.hairline).frame(height: 1)

            HStack(spacing: 8) {
                previewPill(parsed.dateLabel, isAccent: parsed.date != state.todayString)
                if let timeLabel = parsed.timeLabel {
                    previewPill(timeLabel, isAccent: true)
                }
                if parsed.recurrence != .none {
                    previewPill(parsed.recurrence.displayName, isAccent: false)
                }
                if parsed.isImportant {
                    previewPill("重要", isAccent: true)
                }

                Spacer()

                Text("⌃Space · 回车保存")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.inkMuted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .frame(width: 520, height: 108)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Palette.hairline, lineWidth: 1)
                )
        )
        .onChange(of: sessionID) { _, _ in
            text = ""
            focusTrigger += 1
        }
        .onAppear {
            text = ""
            focusTrigger += 1
        }
    }

    private func previewPill(_ label: String, isAccent: Bool) -> some View {
        let green = Color(hex: 0x228B5B)
        return Text(label)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(isAccent ? green : Palette.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(isAccent ? Color(hex: 0x33A66B, alpha: 0.14) : Palette.recessed))
    }

    private func submit() {
        let p = parsed
        guard !p.title.isEmpty else { return }
        state.addFullItem(
            title: p.title,
            date: p.date,
            startMinute: p.startMinute,
            endMinute: p.endMinute,
            colorKey: p.isImportant ? "terracotta" : (p.startMinute != nil ? "cobalt" : "emerald"),
            isImportant: p.isImportant,
            isUrgent: false,
            recurrence: p.recurrence
        )
        state.showToast("已添加「\(p.title)」")
        text = ""
        onClose()
    }
}
