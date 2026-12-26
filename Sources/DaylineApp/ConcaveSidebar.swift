import SwiftUI

/// Per-tab liquid bloom-and-fuse cutout shape.
/// Each tab independently blooms a warm-white circle in place around its icon and bridges
/// rightward into the main canvas with smooth top/bottom concave fillets (zero vertical sliding!).
struct TabBloomNotchShape: Shape {
    let centerY: CGFloat
    var progress: CGFloat
    var notchHalfHeight: CGFloat = 23
    var circleCenterX: CGFloat = 35
    var filletRadius: CGFloat = 15

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = max(0, min(1, progress))
        guard p > 0.005 else { return Path() }

        let right = rect.maxX + 1.5
        let cy = centerY

        func easeOutCubic(_ t: CGFloat) -> CGFloat {
            1.0 - pow(1.0 - t, 3.0)
        }
        func easeInOutCubic(_ t: CGFloat) -> CGFloat {
            t < 0.5 ? 4.0 * t * t * t : 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0
        }
        func easeInOutQuad(_ t: CGFloat) -> CGFloat {
            t < 0.5 ? 2.0 * t * t : 1.0 - pow(-2.0 * t + 2.0, 2.0) / 2.0
        }

        // Phase 1 (0 -> 0.42): pure circle blooms rapidly in place around the clicked icon
        let circleT = min(1.0, p / 0.42)
        let r = max(1.0, notchHalfHeight * easeOutCubic(circleT))

        // Phase 2 (0.18 -> 1.0): single branch-free cubic Bézier morph from pure circle
        // -> kissing the right edge -> liquid concave fillets (ZERO sharp 90° corners, ZERO jump!)
        let morphT = max(0.0, min(1.0, (p - 0.18) / 0.82))
        let k: CGFloat = 0.55228475

        let reachT = easeOutCubic(min(1.0, morphT / 0.55))
        let convexT = easeInOutQuad(min(1.0, morphT / 0.55))
        let concaveT = easeOutCubic(max(0.0, (morphT - 0.50) / 0.50))
        let qT = easeInOutCubic(morphT)

        let fMax = min(filletRadius, max(0, right - circleCenterX - 4))
        let xRight = (circleCenterX + r) + (right - (circleCenterX + r)) * reachT
        let qX = circleCenterX + (right - fMax - circleCenterX) * qT
        let c1X = (circleCenterX + k * r) + ((right - fMax + k * fMax) - (circleCenterX + k * r)) * qT

        let topEndY = cy - r * convexT - fMax * concaveT
        let topC2Y = cy - k * r - (1.0 - k) * r * convexT - (1.0 - k) * fMax * concaveT
        let botEndY = cy + r * convexT + fMax * concaveT
        let botC2Y = cy + k * r + (1.0 - k) * r * convexT + (1.0 - k) * fMax * concaveT

        var path = Path()
        path.move(to: CGPoint(x: circleCenterX, y: cy - r))
        path.addLine(to: CGPoint(x: qX, y: cy - r))
        path.addCurve(
            to: CGPoint(x: xRight, y: topEndY),
            control1: CGPoint(x: c1X, y: cy - r),
            control2: CGPoint(x: xRight, y: topC2Y)
        )
        path.addLine(to: CGPoint(x: xRight, y: botEndY))
        path.addCurve(
            to: CGPoint(x: qX, y: cy + r),
            control1: CGPoint(x: xRight, y: botC2Y),
            control2: CGPoint(x: c1X, y: cy + r)
        )
        path.addLine(to: CGPoint(x: circleCenterX, y: cy + r))
        path.addArc(
            center: CGPoint(x: circleCenterX, y: cy),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

struct ConcaveSidebar: View {
    @Binding var selectedTab: NavTab
    var isSpaceCanvas: Bool = false
    @State private var hoveredTab: NavTab? = nil

    private let railWidth: CGFloat = 70
    private let brandTopPadding: CGFloat = 46
    private let brandHeight: CGFloat = 32
    private let brandToIconsGap: CGFloat = 24
    private let itemHeight: CGFloat = 44
    private let itemSpacing: CGFloat = 10
    private let bottomPadding: CGFloat = 22

    private func centerY(for tab: NavTab, totalHeight: CGFloat) -> CGFloat {
        if tab == .settings {
            return totalHeight - bottomPadding - itemHeight / 2.0
        }
        let idx = NavTab.primaryTabs.firstIndex(of: tab) ?? 0
        let firstTop = brandTopPadding + brandHeight + brandToIconsGap
        return firstTop + CGFloat(idx) * (itemHeight + itemSpacing) + itemHeight / 2.0
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Palette.sidebarBG
                    .ignoresSafeArea()

                // Independent bloom-and-fuse notch for EVERY tab (zero vertical elevator translation)
                ForEach(NavTab.allCases) { tab in
                    let isSelected = (selectedTab == tab)
                    TabBloomNotchShape(
                        centerY: centerY(for: tab, totalHeight: geo.size.height),
                        progress: isSelected ? 1.0 : 0.0
                    )
                    .fill(isSpaceCanvas ? Palette.spaceCanvas : Palette.canvas)
                    .animation(
                        isSelected
                            ? .spring(response: 0.34, dampingFraction: 0.82)
                            : .easeInOut(duration: 0.20),
                        value: isSelected
                    )
                    .animation(Motion.cardSpring, value: isSpaceCanvas)
                    .allowsHitTesting(false)
                }

                VStack(spacing: 0) {
                    brandMark
                        .padding(.top, brandTopPadding)
                        .frame(height: brandTopPadding + brandHeight, alignment: .top)

                    Spacer()
                        .frame(height: brandToIconsGap)

                    VStack(spacing: itemSpacing) {
                        ForEach(NavTab.primaryTabs) { tab in
                            iconButton(for: tab)
                        }
                    }

                    Spacer()

                    iconButton(for: .settings)
                        .padding(.bottom, bottomPadding)
                }
                .frame(width: railWidth, height: geo.size.height, alignment: .top)

                if let hovered = hoveredTab {
                    let tipY = centerY(for: hovered, totalHeight: geo.size.height)
                    Text(hovered.title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Palette.sidebarTooltipBG)
                                .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 3)
                        )
                        .fixedSize()
                        .position(x: railWidth + 32, y: tipY)
                        .transition(.opacity.combined(with: .offset(x: -4)))
                        .allowsHitTesting(false)
                        .zIndex(50)
                }
            }
        }
        .frame(width: railWidth)
        .zIndex(20)
    }

    private var brandMark: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.07))
                .frame(width: 30, height: 30)
            Circle()
                .trim(from: 0.08, to: 0.72)
                .stroke(Color.white.opacity(0.88), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(-90))
            Circle()
                .fill(Palette.accentWarm)
                .frame(width: 4.5, height: 4.5)
                .offset(x: -4.8, y: -4.8)
        }
        .accessibilityLabel("Dayline")
    }

    private func iconButton(for tab: NavTab) -> some View {
        let isActive = selectedTab == tab
        let isHovered = hoveredTab == tab

        return Button {
            withAnimation(Motion.sidebarSpring) {
                selectedTab = tab
            }
        } label: {
            ZStack {
                if !isActive && isHovered {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 34, height: 34)
                        .transition(.scale(scale: 0.88).combined(with: .opacity))
                }
                Image(systemName: tab.symbol)
                    .font(.system(size: 16, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(
                        isActive ? (isSpaceCanvas ? Color.white.opacity(0.94) : Palette.sidebarIconActive) :
                        (isHovered ? Palette.sidebarIconHover : Palette.sidebarIconIdle)
                    )
                    .scaleEffect(isActive ? 1.06 : 1.0)
            }
            .frame(width: railWidth, height: itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .onHover { hovering in
            withAnimation(Motion.snappy) {
                if hovering {
                    hoveredTab = tab
                } else if hoveredTab == tab {
                    hoveredTab = nil
                }
            }
        }
    }
}
