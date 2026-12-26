import SwiftUI
import AppKit

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

enum Palette {
    // Serene architectural minimalism (aligned with Skillbox restraint + Case 4)
    static let sidebarBG = Color(hex: 0x232524)
    static let sidebarIconIdle = Color(hex: 0x9CA29E)
    static let sidebarIconHover = Color(hex: 0xF0F1EE)
    static let sidebarIconActive = Color(hex: 0x1D1F1E)
    static let sidebarTooltipBG = Color(hex: 0x181A19)

    static let canvas = Color(hex: 0xF3F4F1)
    static let spaceCanvas = Color(hex: 0x060913)
    static let card = Color(hex: 0xFFFFFF)
    static let recessed = Color.black.opacity(0.048)
    static let recessedStrong = Color.black.opacity(0.085)
    static let darkCard = Color(hex: 0x1A1C1B)
    static let hairline = Color.black.opacity(0.055)

    static let ink = Color(hex: 0x141615)
    static let inkSecondary = Color(hex: 0x6B706D)
    static let inkMuted = Color(hex: 0x9BA09C)
    static let accentWarm = Color(hex: 0xDF5A35)
    static let sage = Color(hex: 0x6F8875)

    // Refined low-saturation Japanese-paper / mineral tones for default 24h routine blocks
    static func routineColor(for key: String) -> Color {
        switch key {
        case "sleep":   return Color(hex: 0xD5DCE3) // cool slate mist
        case "morning": return Color(hex: 0xEDE0CD) // warm washi sand
        case "focus":   return Color(hex: 0xD7E1D8) // muted sage mist
        case "rest":    return Color(hex: 0xE4E6E1) // fog stone
        case "work":    return Color(hex: 0xDDE2E7) // pale steel
        case "evening": return Color(hex: 0xE8DAD4) // dusty clay
        case "night":   return Color(hex: 0xD9D7E1) // muted iris haze
        default:        return Color(hex: 0xE4E6E1)
        }
    }

    static func routineInk(for key: String) -> Color {
        switch key {
        case "sleep":   return Color(hex: 0x52606E)
        case "morning": return Color(hex: 0x7A6043)
        case "focus":   return Color(hex: 0x4A614D)
        case "rest":    return Color(hex: 0x5D635E)
        case "work":    return Color(hex: 0x505D6B)
        case "evening": return Color(hex: 0x73554B)
        case "night":   return Color(hex: 0x58526B)
        default:        return Color(hex: 0x565C58)
        }
    }

    // Deep, heavy architectural solid tones for default 24h routine blocks in Starfield Earth Mode
    static func spaceRoutineColor(for key: String) -> Color {
        switch key {
        case "sleep":   return Color(hex: 0x1D293B) // abyssal slate navy
        case "morning": return Color(hex: 0x3D2C20) // deep roasted umber
        case "focus":   return Color(hex: 0x1C3328) // deep pine forest
        case "rest":    return Color(hex: 0x282D34) // volcanic charcoal
        case "work":    return Color(hex: 0x212D40) // deep steel indigo
        case "evening": return Color(hex: 0x3B2426) // deep mahogany clay
        case "night":   return Color(hex: 0x2A223A) // deep midnight plum
        default:        return Color(hex: 0x262B33)
        }
    }

    // Crisp jewel-like architectural tones for active outer-ring events (Case 5 contrast)
    static let eventColorOptions: [(key: String, label: String, color: Color)] = [
        ("terracotta", "朱砂", Color(hex: 0xDF5A35)),
        ("emerald", "松绿", Color(hex: 0x338867)),
        ("cobalt", "钴蓝", Color(hex: 0x3B6FBE)),
        ("amber", "琥珀", Color(hex: 0xD88C2C)),
        ("berry", "梅紫", Color(hex: 0x8D5496)),
        ("rose", "绯红", Color(hex: 0xCF5467))
    ]

    static let routineColorOptions: [(key: String, label: String)] = [
        ("sleep", "雾蓝"),
        ("morning", "暖砂"),
        ("focus", "鼠尾草"),
        ("rest", "雾灰"),
        ("work", "冷灰蓝"),
        ("evening", "陶粉"),
        ("night", "暮紫")
    ]

    static func eventColor(for key: String) -> Color {
        if let match = eventColorOptions.first(where: { $0.key == key }) {
            return match.color
        }
        return accentWarm
    }

    static func colorFor(key: String, isEvent: Bool) -> Color {
        isEvent ? eventColor(for: key) : routineInk(for: key)
    }
}

struct PaperSheetModifier: ViewModifier {
    var cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Palette.card)
                    .shadow(color: Color.black.opacity(0.04), radius: 2, x: 0, y: 1)
                    .shadow(color: Color.black.opacity(0.065), radius: 24, x: 0, y: 10)
            )
    }
}

struct AdaptiveSheetModifier: ViewModifier {
    let isSpace: Bool
    var cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background {
                ZStack {
                    shape
                        .fill(Palette.card)
                        .opacity(isSpace ? 0.0 : 1.0)
                        .shadow(color: Color.black.opacity(isSpace ? 0.0 : 0.04), radius: 2, x: 0, y: 1)
                        .shadow(color: Color.black.opacity(isSpace ? 0.0 : 0.065), radius: 24, x: 0, y: 10)

                    ZStack {
                        shape
                            .fill(.ultraThinMaterial)
                            .environment(\.colorScheme, .dark)
                        shape
                            .fill(Color(hex: 0x0B101E).opacity(0.62))
                        shape
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.085), Color.white.opacity(0.015), Color.clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .clipShape(shape)
                    .overlay(
                        shape.stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.22), Color.white.opacity(0.07), Color.white.opacity(0.12)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                    )
                    .shadow(color: Color.black.opacity(0.46), radius: 28, x: 0, y: 12)
                    .opacity(isSpace ? 1.0 : 0.0)
                }
                .animation(.easeInOut(duration: 0.36), value: isSpace)
            }
    }
}

/// Forces enclosing AppKit `NSScrollView` to use sleek floating overlay scrollers
/// that appear only while scrolling and auto-fade out — even when an external mouse is attached.
private struct OverlayScrollerEnforcer: NSViewRepresentable {
    final class ProbeView: NSView {
        private var observer: NSObjectProtocol?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyOverlayStyle()
            DispatchQueue.main.async { [weak self] in
                self?.applyOverlayStyle()
            }
            if observer == nil {
                observer = NotificationCenter.default.addObserver(
                    forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    self?.applyOverlayStyle()
                }
            }
        }

        private func findEnclosingScrollView() -> NSScrollView? {
            if let sv = enclosingScrollView { return sv }
            var cur = superview
            while let v = cur {
                if let sv = v as? NSScrollView { return sv }
                cur = v.superview
            }
            return nil
        }

        func applyOverlayStyle() {
            guard let sv = findEnclosingScrollView() else { return }
            sv.scrollerStyle = .overlay
            sv.autohidesScrollers = true
            sv.verticalScroller?.scrollerStyle = .overlay
            sv.horizontalScroller?.scrollerStyle = .overlay
        }

        deinit {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }

    func makeNSView(context: Context) -> ProbeView {
        ProbeView(frame: .zero)
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        DispatchQueue.main.async {
            nsView.applyOverlayStyle()
        }
    }
}

extension View {
    func paperSheet(cornerRadius: CGFloat = 22) -> some View {
        modifier(PaperSheetModifier(cornerRadius: cornerRadius))
    }

    func adaptiveSheet(isSpace: Bool, cornerRadius: CGFloat = 22) -> some View {
        modifier(AdaptiveSheetModifier(isSpace: isSpace, cornerRadius: cornerRadius))
    }

    func overlayScrollIndicators() -> some View {
        background(OverlayScrollerEnforcer())
    }
}

enum Motion {
    static let sidebarSpring = Animation.spring(response: 0.22, dampingFraction: 0.84)
    static let ringHover = Animation.spring(response: 0.15, dampingFraction: 0.86)
    static let ringIntro = Animation.spring(response: 0.42, dampingFraction: 0.88)
    static let cardSpring = Animation.spring(response: 0.20, dampingFraction: 0.86)
    static let snappy = Animation.spring(response: 0.15, dampingFraction: 0.88)
}
