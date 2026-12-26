import SwiftUI

enum CheckboxShapeStyle {
    case circle
    case roundedSquare
}

private struct CheckmarkPath: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.23, y: rect.minY + rect.height * 0.52))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + rect.height * 0.72))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.78, y: rect.minY + rect.height * 0.30))
        return p
    }
}

/// Instant, zero-lag tactile checkbox: magnetic hover expansion, generous hit area, crisp vector checkmark stroke, and subtle hairline ripple.
struct TactileCheckbox: View {
    let isCompleted: Bool
    let accentColor: Color
    var borderColor: Color = Palette.inkMuted.opacity(0.48)
    var size: CGFloat = 16
    var style: CheckboxShapeStyle = .circle
    var hitSize: CGFloat? = nil
    let action: () -> Void

    @State private var trimProgress: CGFloat = 0
    @State private var popScale: CGFloat = 1.0
    @State private var rippleScale: CGFloat = 1.0
    @State private var rippleOpacity: Double = 0.0
    @State private var isHovered: Bool = false

    var body: some View {
        let effectiveHitSize = hitSize ?? max(size + 12, 26)
        let cornerRadius = max(3, size * 0.28)
        let baseStrokeWidth: CGFloat = (style == .circle ? 1.4 : 1.35)

        Button {
            if !isCompleted {
                fireCheckAnimation()
            } else {
                withAnimation(.easeOut(duration: 0.09)) {
                    trimProgress = 0
                }
            }
            action()
        } label: {
            ZStack {
                // Soft magnetic hover halo
                if style == .circle {
                    Circle()
                        .fill(accentColor.opacity(isHovered ? 0.14 : 0.0))
                        .frame(width: size + 7, height: size + 7)
                } else {
                    RoundedRectangle(cornerRadius: max(4, (size + 7) * 0.28), style: .continuous)
                        .fill(accentColor.opacity(isHovered ? 0.14 : 0.0))
                        .frame(width: size + 7, height: size + 7)
                }

                if rippleOpacity > 0.01 {
                    if style == .circle {
                        Circle()
                            .stroke(accentColor.opacity(rippleOpacity), lineWidth: 1.3)
                            .frame(width: size, height: size)
                            .scaleEffect(rippleScale)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(accentColor.opacity(rippleOpacity), lineWidth: 1.3)
                            .frame(width: size, height: size)
                            .scaleEffect(rippleScale)
                    }
                }

                if style == .circle {
                    Circle()
                        .strokeBorder((isCompleted || isHovered) ? accentColor : borderColor, lineWidth: isHovered ? 1.65 : baseStrokeWidth)
                        .background(Circle().fill(isCompleted ? accentColor : Color.clear))
                        .frame(width: size, height: size)
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder((isCompleted || isHovered) ? accentColor : borderColor, lineWidth: isHovered ? 1.65 : baseStrokeWidth)
                        .background(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(isCompleted ? accentColor : Color.clear)
                        )
                        .frame(width: size, height: size)
                }

                // Subtle ghost checkmark preview on hover before completing
                if !isCompleted && isHovered {
                    CheckmarkPath()
                        .stroke(accentColor.opacity(0.42), style: StrokeStyle(lineWidth: max(1.4, size * 0.115), lineCap: .round, lineJoin: .round))
                        .frame(width: size, height: size)
                }

                CheckmarkPath()
                    .trim(from: 0, to: trimProgress)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: max(1.5, size * 0.12), lineCap: .round, lineJoin: .round))
                    .frame(width: size, height: size)
            }
            .scaleEffect(popScale * (isHovered ? 1.24 : 1.0))
            .frame(width: effectiveHitSize, height: effectiveHitSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.spring(response: 0.14, dampingFraction: 0.68)) {
                isHovered = hovering
            }
        }
        .onAppear {
            trimProgress = isCompleted ? 1.0 : 0.0
        }
        .onChange(of: isCompleted) { _, newValue in
            if newValue {
                if trimProgress < 0.99 {
                    withAnimation(.easeOut(duration: 0.11)) {
                        trimProgress = 1.0
                    }
                }
            } else {
                withAnimation(.easeOut(duration: 0.08)) {
                    trimProgress = 0.0
                }
            }
        }
    }

    private func fireCheckAnimation() {
        trimProgress = 0
        popScale = 0.86
        rippleScale = 1.0
        rippleOpacity = 0.55

        withAnimation(.spring(response: 0.12, dampingFraction: 0.62)) {
            popScale = 1.12
        }
        withAnimation(.easeOut(duration: 0.12)) {
            trimProgress = 1.0
        }
        withAnimation(.easeOut(duration: 0.18)) {
            rippleScale = 1.75
            rippleOpacity = 0.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.spring(response: 0.14, dampingFraction: 0.78)) {
                popScale = 1.0
            }
        }
    }
}
