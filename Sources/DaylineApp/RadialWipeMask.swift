import SwiftUI

/// Smoothstep helper clamping `x` cleanly into `[0, 1]`.
func wipeSmoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    guard abs(edge1 - edge0) > 0.00001 else {
        return x >= edge1 ? 1.0 : 0.0
    }
    let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)
}

/// Computes feathered clockwise radial wipe alpha at normalized angle `theta` (`0` = 12:00, `0.25` = 3:00, `0.5` = 6:00, `0.75` = 9:00, `1` = 12:00).
func radialWipeAlpha(theta: Double, progress u: Double, feather: Double, softenOrigin: Bool) -> Double {
    if u <= 0.0005 { return 0.0 }
    if u >= 0.9995 { return 1.0 }
    let head = u * (1.0 + feather)
    let rawFront = wipeSmoothstep(head, head - feather, theta)
    guard softenOrigin else { return rawFront }
    let seamFeather = 0.055
    let seal = wipeSmoothstep(0.80, 1.0, u)
    let originRamp = wipeSmoothstep(0.0, seamFeather, theta)
    let originMask = max(seal, originRamp)
    return rawFront * originMask
}

/// Pure soft-feathered angular wipe mask starting at 12:00 (`-90°`) and sweeping clockwise (`-90° -> 270°`).
/// Used with `progress` advancing `0 -> 1` for Clock→Earth and reversing `1 -> 0` for Earth→Clock.
struct RadialWipeMaskView: View {
    let progress: Double
    var center: UnitPoint = .center
    var feather: Double = 0.18
    var softenOrigin: Bool = true
    var inverted: Bool = false

    private static let sampleCount = 64

    var body: some View {
        let stops: [Gradient.Stop] = (0...Self.sampleCount).map { i in
            let loc = Double(i) / Double(Self.sampleCount)
            let a = radialWipeAlpha(theta: loc, progress: progress, feather: feather, softenOrigin: softenOrigin)
            let alpha = inverted ? (1.0 - a) : a
            return Gradient.Stop(color: Color.black.opacity(alpha), location: loc)
        }
        return AngularGradient(
            gradient: Gradient(stops: stops),
            center: center,
            startAngle: .degrees(-90),
            endAngle: .degrees(270)
        )
    }
}

/// PreferenceKey propagating the ring center in `"rootCanvas"` coordinate space for coaxial full-window wipes.
struct RingCenterPreferenceKey: PreferenceKey {
    static let defaultValue: CGPoint? = nil

    static func reduce(value: inout CGPoint?, nextValue: () -> CGPoint?) {
        if let next = nextValue() {
            value = next
        }
    }
}
