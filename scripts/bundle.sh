#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> Building Universal release binaries (arm64 + x86_64)..."
swift build -c release --triple arm64-apple-macosx14.0
ARM_BIN="$(swift build -c release --triple arm64-apple-macosx14.0 --show-bin-path)"
swift build -c release --triple x86_64-apple-macosx14.0
X86_BIN="$(swift build -c release --triple x86_64-apple-macosx14.0 --show-bin-path)"

BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/Dayring.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

lipo -create "$ARM_BIN/DayringApp" "$X86_BIN/DayringApp" -output "$MACOS/DayringApp"
lipo -create "$ARM_BIN/dayring" "$X86_BIN/dayring" -output "$MACOS/dayring"
chmod +x "$MACOS/DayringApp" "$MACOS/dayring"

echo "==> Stripping local symbols..."
strip -x "$MACOS/DayringApp" "$MACOS/dayring"

echo "==> Verifying architectures..."
lipo -info "$MACOS/DayringApp" "$MACOS/dayring"

if [ -d "$ROOT/Resources" ]; then
    cp -f "$ROOT/Resources/"* "$RESOURCES/" 2>/dev/null || true
fi

echo "==> Generating Option A (黑曜时计) AppIcon.icns..."
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

swift - "$ICONSET" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation

func rgba(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func linearGradient(_ colors: [CGColor], locations: [CGFloat]? = nil) -> CGGradient {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    return CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

func radialGradient(_ colors: [CGColor], locations: [CGFloat]? = nil) -> CGGradient {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    return CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

func macOSSquirclePath(in rect: CGRect, cornerRadius r: CGFloat = 185) -> CGPath {
    let path = CGMutablePath()
    let minX = rect.minX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let p = min(r * 1.28, rect.width * 0.5)
    let k1 = r * 0.55

    path.move(to: CGPoint(x: minX + p, y: maxY))
    path.addLine(to: CGPoint(x: maxX - p, y: maxY))
    path.addCurve(to: CGPoint(x: maxX, y: maxY - p),
                  control1: CGPoint(x: maxX - k1, y: maxY),
                  control2: CGPoint(x: maxX, y: maxY - k1))
    path.addLine(to: CGPoint(x: maxX, y: minY + p))
    path.addCurve(to: CGPoint(x: maxX - p, y: minY),
                  control1: CGPoint(x: maxX, y: minY + k1),
                  control2: CGPoint(x: maxX - k1, y: minY))
    path.addLine(to: CGPoint(x: minX + p, y: minY))
    path.addCurve(to: CGPoint(x: minX, y: minY + p),
                  control1: CGPoint(x: minX + k1, y: minY),
                  control2: CGPoint(x: minX, y: minY + k1))
    path.addLine(to: CGPoint(x: minX, y: maxY - p))
    path.addCurve(to: CGPoint(x: minX + p, y: maxY),
                  control1: CGPoint(x: minX, y: maxY - k1),
                  control2: CGPoint(x: minX + k1, y: maxY))
    path.closeSubpath()
    return path
}

func strokeGradientArc(
    ctx: CGContext,
    center: CGPoint,
    radius: CGFloat,
    lineWidth: CGFloat,
    startDeg: CGFloat,
    endDeg: CGFloat,
    clockwise: Bool = true,
    startColor: CGColor,
    endColor: CGColor,
    shadowColor: CGColor? = nil,
    shadowBlur: CGFloat = 0,
    shadowOffset: CGSize = .zero
) {
    let arcPath = CGMutablePath()
    arcPath.addArc(
        center: center,
        radius: radius,
        startAngle: startDeg * .pi / 180.0,
        endAngle: endDeg * .pi / 180.0,
        clockwise: clockwise
    )
    let stroked = arcPath.copy(strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 2)

    ctx.saveGState()
    if let shadowColor, shadowBlur > 0 {
        ctx.setShadow(offset: shadowOffset, blur: shadowBlur, color: shadowColor)
        ctx.addPath(stroked)
        ctx.setFillColor(startColor)
        ctx.fillPath()
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(stroked)
    ctx.clip()
    let sRad = startDeg * .pi / 180.0
    let eRad = endDeg * .pi / 180.0
    let p0 = CGPoint(x: center.x + cos(sRad) * radius, y: center.y + sin(sRad) * radius)
    let p1 = CGPoint(x: center.x + cos(eRad) * radius, y: center.y + sin(eRad) * radius)
    ctx.drawLinearGradient(linearGradient([startColor, endColor]), start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.5, lineWidth * 0.12))
    ctx.addPath(stroked)
    ctx.strokePath()
    ctx.restoreGState()
}

func drawIconA(in ctx: CGContext, canvasSize: CGFloat) {
    let scale = canvasSize / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: scale, y: scale)

    let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = macOSSquirclePath(in: bodyRect, cornerRadius: 185)
    let center = CGPoint(x: 512, y: 512)

    // Soft Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 36, color: rgba(0x000000, 0.34))
    ctx.addPath(squircle)
    ctx.setFillColor(rgba(0x181A19, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Matte anodized graphite base
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    ctx.drawLinearGradient(
        linearGradient([rgba(0x323635), rgba(0x212423), rgba(0x151716)], locations: [0.0, 0.52, 1.0]),
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )

    // Diffused top studio light catch
    ctx.drawRadialGradient(
        radialGradient([rgba(0xFFFFFF, 0.11), rgba(0xFFFFFF, 0.025), rgba(0xFFFFFF, 0.0)], locations: [0.0, 0.45, 1.0]),
        startCenter: CGPoint(x: 512, y: 860),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 740),
        endRadius: 480,
        options: [.drawsBeforeStartLocation]
    )

    // Recessed chronometer bed
    let bedR: CGFloat = 332
    let bedRect = CGRect(x: center.x - bedR, y: center.y - bedR, width: bedR * 2, height: bedR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: bedRect)
    ctx.clip()
    ctx.drawRadialGradient(
        radialGradient([rgba(0x121413, 0.96), rgba(0x1A1D1C, 0.92), rgba(0x242827, 0.88)], locations: [0.0, 0.72, 1.0]),
        startCenter: CGPoint(x: 512, y: 550),
        startRadius: 0,
        endCenter: center,
        endRadius: bedR,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: bedRect)
    ctx.setStrokeColor(rgba(0x000000, 0.52))
    ctx.setLineWidth(3.5)
    ctx.strokePath()
    ctx.restoreGState()

    let lipRect = bedRect.insetBy(dx: -2, dy: -2)
    ctx.saveGState()
    ctx.addEllipse(in: lipRect)
    ctx.setStrokeColor(rgba(0xFFFFFF, 0.075))
    ctx.setLineWidth(2.0)
    ctx.strokePath()
    ctx.restoreGState()

    // 24 architectural radial watch ticks
    for i in 0..<24 {
        let isCardinal = (i % 6 == 0)
        let angle = CGFloat(i) / 24.0 * 2.0 * .pi
        let outerTickR: CGFloat = 192
        let innerTickR: CGFloat = isCardinal ? 168 : 178
        let p0 = CGPoint(x: center.x + cos(angle) * innerTickR, y: center.y + sin(angle) * innerTickR)
        let p1 = CGPoint(x: center.x + cos(angle) * outerTickR, y: center.y + sin(angle) * outerTickR)
        ctx.saveGState()
        ctx.setStrokeColor(isCardinal ? rgba(0xF2F3EE, 0.68) : rgba(0x9EA5A0, 0.28))
        ctx.setLineWidth(isCardinal ? 5.2 : 2.6)
        ctx.setLineCap(.round)
        ctx.move(to: p0)
        ctx.addLine(to: p1)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Subtle inner whisper ring
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: center.x - 144, y: center.y - 144, width: 288, height: 288))
    ctx.setStrokeColor(rgba(0xFFFFFF, 0.045))
    ctx.setLineWidth(1.8)
    ctx.strokePath()
    ctx.restoreGState()

    // 3-segment mineral 24h routine ring
    let baseR: CGFloat = 242
    let baseW: CGFloat = 46
    strokeGradientArc(
        ctx: ctx, center: center, radius: baseR, lineWidth: baseW,
        startDeg: 82, endDeg: -22, clockwise: true,
        startColor: rgba(0xDCE4EB, 0.94), endColor: rgba(0xBFCBD6, 0.88),
        shadowColor: rgba(0x000000, 0.36), shadowBlur: 12, shadowOffset: CGSize(width: 0, height: -4)
    )
    strokeGradientArc(
        ctx: ctx, center: center, radius: baseR, lineWidth: baseW,
        startDeg: -42, endDeg: -136, clockwise: true,
        startColor: rgba(0xDAE5DA, 0.94), endColor: rgba(0xB9CEBC, 0.88),
        shadowColor: rgba(0x000000, 0.36), shadowBlur: 12, shadowOffset: CGSize(width: 0, height: -4)
    )
    strokeGradientArc(
        ctx: ctx, center: center, radius: baseR, lineWidth: baseW,
        startDeg: -156, endDeg: -258, clockwise: true,
        startColor: rgba(0xECDDD6, 0.88), endColor: rgba(0xD3BDB4, 0.82),
        shadowColor: rgba(0x000000, 0.36), shadowBlur: 12, shadowOffset: CGSize(width: 0, height: -4)
    )

    // Vivid outer event arcs
    let outerR: CGFloat = 304
    let outerW: CGFloat = 28
    strokeGradientArc(
        ctx: ctx, center: center, radius: outerR, lineWidth: outerW,
        startDeg: 32, endDeg: -50, clockwise: true,
        startColor: rgba(0xF68054, 1.0), endColor: rgba(0xD94C25, 1.0),
        shadowColor: rgba(0xE85D32, 0.52), shadowBlur: 22, shadowOffset: CGSize(width: 0, height: -2)
    )
    strokeGradientArc(
        ctx: ctx, center: center, radius: outerR, lineWidth: outerW,
        startDeg: -112, endDeg: -182, clockwise: true,
        startColor: rgba(0x4AB38B, 1.0), endColor: rgba(0x2B7E5E, 1.0),
        shadowColor: rgba(0x379772, 0.45), shadowBlur: 18, shadowOffset: CGSize(width: 0, height: -2)
    )

    // Cobalt point-event dot
    let cobaltAngle: CGFloat = 132.0 * .pi / 180.0
    let cDotCenter = CGPoint(x: center.x + cos(cobaltAngle) * outerR, y: center.y + sin(cobaltAngle) * outerR)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 16, color: rgba(0x4B87E8, 0.65))
    ctx.setFillColor(rgba(0x528CE8, 1.0))
    ctx.fillEllipse(in: CGRect(x: cDotCenter.x - 16, y: cDotCenter.y - 16, width: 32, height: 32))
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setFillColor(rgba(0xA8C8FF, 0.55))
    ctx.fillEllipse(in: CGRect(x: cDotCenter.x - 6, y: cDotCenter.y + 1, width: 10, height: 10))
    ctx.restoreGState()

    // Active pointer triangle
    let ptrAngle: CGFloat = -9.0 * .pi / 180.0
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: ptrAngle)
    let tri = CGMutablePath()
    tri.move(to: CGPoint(x: 155, y: 0))
    tri.addLine(to: CGPoint(x: 123, y: 12.5))
    tri.addLine(to: CGPoint(x: 123, y: -12.5))
    tri.closeSubpath()
    ctx.setShadow(offset: .zero, blur: 10, color: rgba(0xF06A3E, 0.55))
    ctx.addPath(tri)
    ctx.setFillColor(rgba(0xF26D41, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Center pivot halo + satin ivory core
    ctx.drawRadialGradient(
        radialGradient([rgba(0xF4F5F0, 0.16), rgba(0xF4F5F0, 0.0)], locations: [0.0, 1.0]),
        startCenter: center, startRadius: 0, endCenter: center, endRadius: 96, options: [.drawsBeforeStartLocation]
    )
    let coreR: CGFloat = 38
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgba(0x000000, 0.45))
    ctx.setFillColor(rgba(0xF5F6F1, 1.0))
    ctx.fillEllipse(in: CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2))
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2))
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([rgba(0xFFFFFF, 1.0), rgba(0xE1E3DC, 1.0)]),
        start: CGPoint(x: 512, y: center.y + coreR),
        end: CGPoint(x: 512, y: center.y - coreR),
        options: []
    )
    ctx.restoreGState()

    // Inner specular rim stroke
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setLineWidth(5.5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([rgba(0xFFFFFF, 0.24), rgba(0xFFFFFF, 0.06), rgba(0xFFFFFF, 0.02)], locations: [0.0, 0.42, 1.0]),
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )
    ctx.restoreGState()

    ctx.restoreGState() // unclip squircle
    ctx.restoreGState()
}

let outDir = CommandLine.arguments[1]
let sizes: [(String, CGFloat)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, sz) in sizes {
    let intSize = Int(sz)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: intSize,
        pixelsHigh: intSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    if let ctx = NSGraphicsContext.current?.cgContext {
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        drawIconA(in: ctx, canvasSize: sz)
    }
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
SWIFT

iconutil -c icns "$ICONSET" -o "$RESOURCES/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>DayringApp</string>
    <key>CFBundleIdentifier</key>
    <string>com.dayring.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleName</key>
    <string>Dayring</string>
    <key>CFBundleDisplayName</key>
    <string>Dayring</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>100</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSLocationUsageDescription</key>
    <string>仅用于本地定位您在 3D 地球模式中的视角与位置光点，坐标不会上传至任何服务器。</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Kingsley Xie. Licensed under PolyForm Noncommercial 1.0.0.</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing Dayring.app..."
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "==> Built successfully: $APP_DIR ($(du -sh "$APP_DIR" | awk '{print $1}'))"
ls -la "$APP_DIR" "$MACOS"
