import SwiftUI
import AppKit
import DayringCore

/// Native IME-safe single-line title input that highlights recognized natural-language
/// date/time expressions in crisp pine green in real time without disrupting Chinese Pinyin composition.
struct SmartTitleField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var fontSize: CGFloat = 18
    var fontWeight: NSFont.Weight = .semibold
    let highlightRanges: [NSRange]
    var focusTrigger: Int = 0
    var isDarkSurface: Bool = false
    var onReturn: () -> Void
    var onCmdReturn: (() -> Void)? = nil
    var onEscape: () -> Void

    private static let highlightTextColor = NSColor(srgbRed: 0x22 / 255.0, green: 0x8B / 255.0, blue: 0x5B / 255.0, alpha: 1.0)
    private static let highlightBgColor = NSColor(srgbRed: 0x33 / 255.0, green: 0xA6 / 255.0, blue: 0x6B / 255.0, alpha: 0.14)
    private static let normalTextColor = NSColor(srgbRed: 0x14 / 255.0, green: 0x16 / 255.0, blue: 0x15 / 255.0, alpha: 1.0)
    private static let placeholderColor = NSColor(srgbRed: 0x9B / 255.0, green: 0xA0 / 255.0, blue: 0x9C / 255.0, alpha: 1.0)

    private static let darkHighlightTextColor = NSColor(srgbRed: 0x5A / 255.0, green: 0xDB / 255.0, blue: 0x9B / 255.0, alpha: 1.0)
    private static let darkHighlightBgColor = NSColor(srgbRed: 0x45 / 255.0, green: 0xCC / 255.0, blue: 0x86 / 255.0, alpha: 0.18)
    private static let darkNormalTextColor = NSColor(srgbRed: 0.95, green: 0.96, blue: 0.98, alpha: 0.96)
    private static let darkPlaceholderColor = NSColor(srgbRed: 0.78, green: 0.82, blue: 0.90, alpha: 0.44)

    final class PlaceholderTextView: NSTextView {
        var placeholderText: String = ""
        var placeholderFont: NSFont = .systemFont(ofSize: 18, weight: .semibold)
        var placeholderColor: NSColor = SmartTitleField.placeholderColor

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            if string.isEmpty && !hasMarkedText() {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: placeholderFont,
                    .foregroundColor: placeholderColor
                ]
                let inset = textContainerInset
                let pad = textContainer?.lineFragmentPadding ?? 0
                let point = NSPoint(x: inset.width + pad, y: inset.height)
                (placeholderText as NSString).draw(at: point, withAttributes: attrs)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> PlaceholderTextView {
        let tv = PlaceholderTextView(frame: NSRect(x: 0, y: 0, width: 220, height: fontSize + 10))
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.importsGraphics = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.focusRingType = .none
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainerInset = NSSize(width: 0, height: 1)
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.maximumNumberOfLines = 2
        let baseColor = isDarkSurface ? Self.darkNormalTextColor : Self.normalTextColor
        tv.insertionPointColor = baseColor

        let font = NSFont.systemFont(ofSize: fontSize, weight: fontWeight)
        tv.font = font
        tv.placeholderText = placeholder
        tv.placeholderFont = font
        tv.placeholderColor = isDarkSurface ? Self.darkPlaceholderColor : Self.placeholderColor
        tv.typingAttributes = [
            .font: font,
            .foregroundColor: baseColor
        ]
        tv.string = text
        applyHighlights(to: tv, ranges: highlightRanges, font: font)
        return tv
    }

    func updateNSView(_ nsView: PlaceholderTextView, context: Context) {
        context.coordinator.parent = self
        let font = NSFont.systemFont(ofSize: fontSize, weight: fontWeight)
        let baseColor = isDarkSurface ? Self.darkNormalTextColor : Self.normalTextColor
        nsView.font = font
        nsView.placeholderText = placeholder
        nsView.placeholderFont = font
        nsView.placeholderColor = isDarkSurface ? Self.darkPlaceholderColor : Self.placeholderColor
        nsView.insertionPointColor = baseColor

        if !nsView.hasMarkedText() {
            if nsView.string != text {
                let prevRange = nsView.selectedRange()
                nsView.string = text
                let clampedLoc = min(prevRange.location, (text as NSString).length)
                nsView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            }
            applyHighlights(to: nsView, ranges: highlightRanges, font: font)
            nsView.needsDisplay = true
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
                let end = (nsView.string as NSString).length
                nsView.setSelectedRange(NSRange(location: end, length: 0))
            }
        }
    }

    private func applyHighlights(to tv: NSTextView, ranges: [NSRange], font: NSFont) {
        let baseColor = isDarkSurface ? Self.darkNormalTextColor : Self.normalTextColor
        let hiColor = isDarkSurface ? Self.darkHighlightTextColor : Self.highlightTextColor
        let hiBG = isDarkSurface ? Self.darkHighlightBgColor : Self.highlightBgColor
        tv.typingAttributes = [
            .font: font,
            .foregroundColor: baseColor
        ]
        guard let storage = tv.textStorage else { return }
        let len = storage.length
        guard len > 0 else { return }
        let full = NSRange(location: 0, length: len)
        storage.beginEditing()
        storage.setAttributes([
            .font: font,
            .foregroundColor: baseColor
        ], range: full)
        for r in ranges {
            guard r.location >= 0 && r.length > 0 && r.location + r.length <= len else { continue }
            storage.addAttributes([
                .foregroundColor: hiColor,
                .backgroundColor: hiBG
            ], range: r)
        }
        storage.endEditing()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PlaceholderTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 220
        nsView.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        guard let lm = nsView.layoutManager, let tc = nsView.textContainer else {
            return CGSize(width: width, height: fontSize + 8)
        }
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        let h = max(fontSize + 8, ceil(used.height) + 4)
        return CGSize(width: width, height: h)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SmartTitleField
        var lastFocusTrigger: Int

        init(parent: SmartTitleField) {
            self.parent = parent
            self.lastFocusTrigger = -1
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if tv.hasMarkedText() { return }
            let newText = tv.string
            if parent.text != newText {
                parent.text = newText
            }
            tv.needsDisplay = true
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) ||
                commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
                let flags = NSApp.currentEvent?.modifierFlags.intersection([.command, .control, .option]) ?? []
                if flags.contains(.command), let onCmd = parent.onCmdReturn {
                    onCmd()
                } else {
                    parent.onReturn()
                }
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onEscape()
                return true
            }
            return false
        }
    }
}

/// Compact pine-green pill summarizing recognized natural-language date/time with one-click ignore.
struct SmartParsedGreenBadge: View {
    let label: String
    var isDarkSurface: Bool = false
    let onIgnore: () -> Void

    var body: some View {
        let fg = isDarkSurface ? Color(hex: 0x5ADB9B) : Color(hex: 0x228B5B)
        let bg = isDarkSurface ? Color(hex: 0x45CC86, alpha: 0.16) : Color(hex: 0x33A66B, alpha: 0.12)
        let stroke = isDarkSurface ? Color(hex: 0x5ADB9B, alpha: 0.28) : Color(hex: 0x228B5B, alpha: 0.22)

        HStack(spacing: 5) {
            Image(systemName: "sparkles")
                .font(.system(size: 9.5, weight: .semibold))
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .lineLimit(1)
            Button(action: onIgnore) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(fg.opacity(0.68))
            }
            .buttonStyle(.plain)
            .help("忽略时间识别，保留原文")
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(bg)
                .overlay(Capsule().stroke(stroke, lineWidth: 0.7))
        )
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
    }
}
