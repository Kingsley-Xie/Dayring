import SwiftUI
import MetalKit
import simd

private struct EarthUniforms {
    var resolution: SIMD2<Float>
    var minuteOfDay: Float
    var timeSeconds: Float
    var viewLonRad: Float
    var viewLatRad: Float
    var beaconLonRad: Float
    var beaconLatRad: Float
    var showBeacon: Float
    var _pad0: Float
}

private let earthShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct EarthUniforms {
    float2 resolution;
    float minuteOfDay;
    float timeSeconds;
    float viewLonRad;
    float viewLatRad;
    float beaconLonRad;
    float beaconLatRad;
    float showBeacon;
    float _pad0;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut earthVertex(uint vid [[vertex_id]]) {
    constexpr float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    VertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = positions[vid] * 0.5 + 0.5;
    return out;
}

fragment float4 earthFragment(
    VertexOut in [[stage_in]],
    constant EarthUniforms &u [[buffer(0)]],
    texture2d<float> dayTex [[texture(0)]],
    texture2d<float> nightTex [[texture(1)]],
    texture2d<float> specTex [[texture(2)]]
) {
    constexpr sampler s(coord::normalized, s_address::repeat, t_address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 aspect = float2(u.resolution.x / max(1.0, u.resolution.y), 1.0);
    float2 p = (in.uv * 2.0 - 1.0) * aspect;

    float r = length(p);
    float R = 0.80;
    float aa = max(0.004, 2.2 / min(u.resolution.x, u.resolution.y));

    // Sun direction synced to 24h local time (12:00 = noon facing viewer, 00:00 = midnight behind north limb)
    float theta = (u.minuteOfDay - 720.0) / 1440.0 * 6.283185307;
    float decl = 0.28; // ~16°N tilt matching the dramatic northern corona at 00:00
    float3 sunDir = normalize(float3(
        -sin(theta) * cos(decl),
        sin(decl),
        cos(theta) * cos(decl)
    ));

    // Thin, realistic physical planetary atmosphere + horizon-hugging northern solar corona
    float outerDist = max(0.0, r - R);
    float tightGlow = exp(-outerDist * 30.0);
    float wideGlow = exp(-outerDist * 16.5);
    float3 limbNormal = normalize(float3(p / max(r, 1e-4), 0.0));
    float limbSun = dot(limbNormal, sunDir);
    float dayRim = smoothstep(-0.20, 0.36, limbSun);
    float termRimTight = exp(-pow((limbSun + 0.01) / 0.20, 2.0));
    float termRimWide = exp(-pow((limbSun + 0.03) / 0.30, 2.0));
    float3 dayHalo = mix(float3(0.08, 0.16, 0.36) * 0.14, float3(0.30, 0.68, 1.0) * 0.86, dayRim) * tightGlow
                   + float3(0.18, 0.48, 0.94) * dayRim * 0.16 * wideGlow;
    float3 termHalo = float3(1.0, 0.52, 0.18) * termRimTight * 0.44 * tightGlow
                    + float3(0.96, 0.36, 0.12) * termRimWide * 0.13 * wideGlow;
    float3 glow = dayHalo + termHalo;

    float behindMask = smoothstep(-0.08, -0.58, sunDir.z);
    if (behindMask > 0.001) {
        float2 sunPos2D = normalize(float2(sunDir.x, max(sunDir.y, 0.22))) * (R * 0.992);
        float sd = length(p - sunPos2D);
        float flare = exp(-sd * 7.8) * exp(-outerDist * 18.0) * behindMask;
        float core = exp(-sd * 16.5) * exp(-outerDist * 26.0) * behindMask;
        glow += float3(1.0, 0.54, 0.18) * flare * 0.86 + float3(1.0, 0.93, 0.76) * core * 0.88;
    }

    float boundsFade = smoothstep(0.94, 0.84, r);
    float3 premulGlow = clamp(glow * boundsFade, 0.0, 1.0);
    float glowAlpha = clamp(max(premulGlow.r, max(premulGlow.g, premulGlow.b)), 0.0, 1.0);

    if (r >= R + aa) {
        return float4(premulGlow, glowAlpha);
    }

    float rn = min(r / R, 1.0);
    float z = sqrt(max(0.0, 1.0 - rn * rn));
    float3 N = float3(p.x / R, p.y / R, z);

    // Rotate camera normal into Earth-fixed frame centered on East Asia (viewLonRad, viewLatRad)
    float cosLat = cos(u.viewLatRad);
    float sinLat = sin(u.viewLatRad);
    float3 n1 = float3(
        N.x,
        N.y * cosLat + N.z * sinLat,
        -N.y * sinLat + N.z * cosLat
    );

    float cosLon = cos(u.viewLonRad);
    float sinLon = sin(u.viewLonRad);
    float3 E = float3(
        n1.x * cosLon + n1.z * sinLon,
        n1.y,
        -n1.x * sinLon + n1.z * cosLon
    );

    // Equirectangular UV lookup with wrap-safe gradients (eliminates 180° Date Line mipmap seam)
    float texU = fract(0.5 + atan2(E.x, E.z) / 6.283185307);
    float texUAlt = fract(texU + 0.5);
    float texV = clamp(0.5 - asin(clamp(E.y, -1.0, 1.0)) / 3.141592654, 0.001, 0.999);
    float2 texUV = float2(texU, texV);

    float dux1 = dfdx(texU), dux2 = dfdx(texUAlt);
    float duy1 = dfdy(texU), duy2 = dfdy(texUAlt);
    float2 dUVdx = clamp(float2(abs(dux1) < abs(dux2) ? dux1 : dux2, dfdx(texV)), -0.04, 0.04);
    float2 dUVdy = clamp(float2(abs(duy1) < abs(duy2) ? duy1 : duy2, dfdy(texV)), -0.04, 0.04);

    float3 dayAlbedo = dayTex.sample(s, texUV, gradient2d(dUVdx, dUVdy)).rgb;
    float3 nightLights = nightTex.sample(s, texUV, gradient2d(dUVdx, dUVdy)).rgb;
    float specMask = specTex.sample(s, texUV, gradient2d(dUVdx, dUVdy)).r;

    float ndotl = dot(N, sunDir);
    float nz = max(N.z, 0.0);
    // True spherical curvature & Lambertian roll-off (亮面 → 灰面 → 明暗交界线)
    float diffuse = pow(max(ndotl, 0.0), 1.06);
    float sunBulge = pow(max(ndotl, 0.0), 3.0) * 0.24; // sculptural highlight peak (高光)
    float formCurve = 0.80 + 0.20 * pow(nz, 0.55);      // subtle 3D spherical volume darkening toward limb
    float dayMask = smoothstep(-0.04, 0.16, ndotl);
    float nightMask = smoothstep(0.05, -0.15, ndotl);

    // Vibrant Blue Marble daylight ocean boost with 3D spherical light falloff
    float3 oceanTint = mix(dayAlbedo, dayAlbedo * float3(0.76, 1.05, 1.24) + float3(0.0, 0.06, 0.14), specMask * 0.45);
    float3 dayCol = oceanTint * (0.03 + (diffuse * 1.18 + sunBulge) * formCurve);

    // Ocean sun specular glint
    float3 viewDir = float3(0.0, 0.0, 1.0);
    float3 halfVec = normalize(sunDir + viewDir);
    float spec = pow(max(dot(N, halfVec), 0.0), 34.0) * specMask * dayMask * 0.52;
    dayCol += float3(1.0, 0.95, 0.88) * spec;

    // Multi-layer physical atmospheric twilight & terminator optical halo (preserved!)
    float atmoDepth = 0.70 + 0.75 * pow(1.0 - nz, 1.55);
    float goldenVeil   = exp(-pow((ndotl - 0.11)  / 0.14,  2.0));
    float sunsetCore   = exp(-pow((ndotl - 0.012) / 0.058, 2.0));
    float crimsonDusk  = exp(-pow((ndotl + 0.052) / 0.055, 2.0));
    float blueTwilight = exp(-pow((ndotl + 0.115) / 0.075, 2.0));
    float landBoost = 0.82 + 0.18 * (1.0 - specMask);
    float3 termColor = (
        float3(1.00, 0.74, 0.40) * goldenVeil   * 0.16 +
        float3(1.00, 0.46, 0.13) * sunsetCore   * 0.44 +
        float3(0.76, 0.16, 0.11) * crimsonDusk  * 0.30 +
        float3(0.10, 0.24, 0.56) * blueTwilight * 0.22
    ) * atmoDepth * landBoost;

    // Sculptural 3D night hemisphere: Core Shadow turning band (明暗交界线暗带) + Subtle Cool Reflected Light (反光)
    float dayLuma = dot(dayAlbedo, float3(0.299, 0.587, 0.114));
    float coreShadow = exp(-pow((ndotl + 0.30) / 0.28, 2.0)); // deepest shadow band just past terminator
    float nightForm = (0.76 + 0.24 * pow(nz, 0.65)) * (1.0 - 0.38 * coreShadow);
    float nightBounce = smoothstep(-0.20, -0.82, ndotl) * (0.32 + 0.68 * pow(1.0 - nz, 1.35)); // cool cosmic reflected bounce
    float3 nightBase = (float3(0.030, 0.050, 0.098) + dayLuma * float3(0.022, 0.035, 0.062) * (1.0 - specMask * 0.55)) * nightForm
                     + float3(0.022, 0.042, 0.084) * nightBounce;

    float nightLuma = dot(nightLights, float3(0.299, 0.587, 0.114));
    float cityClean = smoothstep(0.14, 0.72, nightLuma);
    float3 cities = pow(cityClean, 1.15) * float3(1.42, 1.04, 0.56) * 1.85 * nightMask;
    float3 nightCol = nightBase + cities;

    float3 surface = mix(nightCol, dayCol, dayMask) + termColor;

    // Crisp Fresnel inner atmospheric scattering rim (preserved!)
    float fresnel = pow(1.0 - nz, 3.6);
    float3 innerRimColor = mix(float3(0.12, 0.24, 0.52) * 0.28, float3(0.36, 0.74, 1.0) * 0.92, dayMask)
                         + float3(1.0, 0.48, 0.16) * (sunsetCore + crimsonDusk * 0.55) * 0.55;
    surface += innerRimColor * fresnel;

    // Soft tone-mapping preserving crisp contrast & 3D volume
    surface = clamp(surface / (surface + float3(0.92)) * 1.44, 0.0, 1.0);

    // Dynamic astronomical location beacon (defaults to user timezone / configured coordinates)
    if (u.showBeacon > 0.5) {
        float bLon = u.beaconLonRad;
        float bLat = u.beaconLatRad;
        float3 bDir = float3(cos(bLat) * sin(bLon), sin(bLat), cos(bLat) * cos(bLon));
        float bDist = length(E - bDir);
        float bPulse = 0.5 + 0.5 * sin(u.timeSeconds * 2.1);
        float pinOutline = smoothstep(0.031, 0.014, bDist) * 0.42;
        surface *= (1.0 - pinOutline);
        float haloRadius = 0.032 + 0.013 * bPulse;
        float pinHalo = exp(-pow(bDist / haloRadius, 2.0)) * (0.50 + 0.24 * bPulse);
        float pinCore = smoothstep(0.018, 0.011, bDist);
        surface = mix(surface, float3(1.0, 0.985, 0.96), pinCore);
        surface = clamp(surface + float3(1.0, 0.60, 0.34) * pinHalo * (1.0 - pinCore * 0.65), 0.0, 1.0);
    }

    float edgeAlpha = smoothstep(R + aa, R - aa, r);
    float3 outRGB = mix(premulGlow, surface, edgeAlpha);
    float outA = mix(glowAlpha, 1.0, edgeAlpha);
    return float4(outRGB, outA);
}
"""

enum EarthLightSpeed: Equatable {
    case directScrub  // middle-mouse drag, event drag, routine body drag
    case gentleGlide  // hover or click-inspected ring item (zero-delay planetary inertia)
    case idleReturn   // slow, majestic return to real current time

    var omega: Double {
        switch self {
        case .directScrub: return 16.0
        case .gentleGlide: return 5.2
        case .idleReturn:  return 2.4
        }
    }
}

struct EarthGlobeView: NSViewRepresentable {
    let targetMinute: Double
    var lightSpeed: EarthLightSpeed = .idleReturn
    var isDirectDriven: Bool = false
    var viewLonOffsetRad: Double = 0.0
    var latitudeDeg: Double = 31.23
    var longitudeDeg: Double = 121.47
    var showBeacon: Bool = true
    var isAppActive: Bool = true
    var isTransitioning: Bool = false

    func makeCoordinator() -> Coordinator {
        Coordinator(initialMinute: targetMinute)
    }

    func makeNSView(context: Context) -> MTKView {
        let mtkView = MTKView(frame: .zero, device: context.coordinator.device)
        mtkView.delegate = context.coordinator
        mtkView.preferredFramesPerSecond = 60
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        mtkView.framebufferOnly = true
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mtkView.wantsLayer = true
        mtkView.layer?.isOpaque = false
        mtkView.layer?.backgroundColor = NSColor.clear.cgColor
        return mtkView
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        let c = context.coordinator
        c.targetMinute = targetMinute
        c.lightSpeed = lightSpeed
        c.isDirectDriven = isDirectDriven
        c.viewLonOffsetRad = viewLonOffsetRad
        c.latitudeDeg = latitudeDeg
        c.longitudeDeg = longitudeDeg
        c.showBeacon = showBeacon
        c.isAppActive = isAppActive
        c.isTransitioning = isTransitioning
        c.updateRenderCadence(for: nsView, needsCatchUp: true)
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let device: MTLDevice?
        private let commandQueue: MTLCommandQueue?
        private let pipelineState: MTLRenderPipelineState?
        private let dayTexture: MTLTexture?
        private let nightTexture: MTLTexture?
        private let specTexture: MTLTexture?
        private let startTime: TimeInterval = ProcessInfo.processInfo.systemUptime

        var targetMinute: Double
        var displayedMinute: Double
        private var velocityMinutesPerSec: Double = 0.0
        private var lastDrawTime: TimeInterval = 0.0
        var lightSpeed: EarthLightSpeed = .idleReturn
        var isDirectDriven: Bool = false
        var viewLonOffsetRad: Double = 0.0
        var latitudeDeg: Double = 31.23
        var longitudeDeg: Double = 121.47
        var showBeacon: Bool = true
        var isAppActive: Bool = true
        var isTransitioning: Bool = false
        private var hasRenderedInitialFrame: Bool = false

        init(initialMinute: Double) {
            self.targetMinute = initialMinute
            self.displayedMinute = initialMinute

            let dev = MTLCreateSystemDefaultDevice()
            self.device = dev
            self.commandQueue = dev?.makeCommandQueue()

            if let dev,
               let library = try? dev.makeLibrary(source: earthShaderSource, options: nil),
               let vf = library.makeFunction(name: "earthVertex"),
               let ff = library.makeFunction(name: "earthFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vf
                desc.fragmentFunction = ff
                desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.pipelineState = try? dev.makeRenderPipelineState(descriptor: desc)
            } else {
                self.pipelineState = nil
            }

            if let dev {
                let loader = MTKTextureLoader(device: dev)
                let opts: [MTKTextureLoader.Option: Any] = [
                    .SRGB: false,
                    .generateMipmaps: true
                ]
                func load(_ name: String, _ ext: String) -> MTLTexture? {
                    guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
                    return try? loader.newTexture(URL: url, options: opts)
                }
                let fallbackDay = Self.makeFallbackTexture(device: dev, rgba: [25, 95, 165, 255])
                let fallbackBlack = Self.makeFallbackTexture(device: dev, rgba: [0, 0, 0, 255])
                self.dayTexture = load("earth_day", "jpg") ?? fallbackDay
                self.nightTexture = load("earth_night", "png") ?? fallbackBlack
                self.specTexture = load("earth_specular", "jpg") ?? fallbackBlack
            } else {
                self.dayTexture = nil
                self.nightTexture = nil
                self.specTexture = nil
            }
            super.init()
        }

        private static func makeFallbackTexture(device: MTLDevice, rgba: [UInt8]) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
            desc.usage = .shaderRead
            guard let tex = device.makeTexture(descriptor: desc) else { return nil }
            rgba.withUnsafeBytes { raw in
                if let ptr = raw.baseAddress {
                    tex.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: ptr, bytesPerRow: 4)
                }
            }
            return tex
        }

        func updateRenderCadence(for view: MTKView, needsCatchUp: Bool) {
            let isOccluded = view.window.map { !$0.occlusionState.contains(.visible) } ?? false
            let activeMotion = isTransitioning || lightSpeed == .directScrub || isDirectDriven
            let shouldPause = hasRenderedInitialFrame && (isOccluded || (!isAppActive && !activeMotion))
            if view.isPaused != shouldPause {
                view.isPaused = shouldPause
            }
            if !shouldPause {
                let desiredFPS = (activeMotion || needsCatchUp) ? 60 : 20
                if view.preferredFramesPerSecond != desiredFPS {
                    view.preferredFramesPerSecond = desiredFPS
                }
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let now = ProcessInfo.processInfo.systemUptime
            let rawDt = (lastDrawTime > 0) ? (now - lastDrawTime) : (1.0 / 60.0)
            lastDrawTime = now
            let dt = (rawDt > 0.12) ? (1.0 / 60.0) : min(max(rawDt, 1.0 / 240.0), 0.05)

            var needsCatchUp = false
            if isDirectDriven {
                displayedMinute = targetMinute
                velocityMinutesPerSec = 0.0
            } else {
                // Smooth shortest-path circular 24h interpolation
                var delta = (targetMinute - displayedMinute).truncatingRemainder(dividingBy: 1440.0)
                if delta > 720.0 { delta -= 1440.0 }
                if delta < -720.0 { delta += 1440.0 }

                if abs(delta) <= 0.15 && abs(velocityMinutesPerSec) <= 0.3 {
                    displayedMinute = targetMinute
                    velocityMinutesPerSec = 0.0
                    needsCatchUp = false
                } else {
                    // Analytical critically damped spring (zeta = 1.0): unconditionally stable at any FPS
                    // e = displayedMinute - targetMinute = -delta
                    let e0 = -delta
                    let v0 = velocityMinutesPerSec
                    let w = lightSpeed.omega
                    let decay = exp(-w * dt)
                    let c = v0 + w * e0
                    let eNext = decay * (e0 + c * dt)
                    let vNext = decay * (v0 - w * c * dt)

                    displayedMinute = targetMinute + eNext
                    displayedMinute = ((displayedMinute.truncatingRemainder(dividingBy: 1440.0)) + 1440.0).truncatingRemainder(dividingBy: 1440.0)
                    velocityMinutesPerSec = vNext
                    needsCatchUp = abs(eNext) > 0.20 || abs(vNext) > 0.50
                }
            }

            guard let commandQueue,
                  let pipelineState,
                  let descriptor = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let dayTexture,
                  let nightTexture,
                  let specTexture,
                  let cmd = commandQueue.makeCommandBuffer(),
                  let encoder = cmd.makeRenderCommandEncoder(descriptor: descriptor) else {
                return
            }

            let clampedLat = max(-52.0, min(56.0, latitudeDeg + 9.4))
            var uniforms = EarthUniforms(
                resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                minuteOfDay: Float(displayedMinute),
                timeSeconds: Float(ProcessInfo.processInfo.systemUptime - startTime),
                viewLonRad: Float(longitudeDeg * .pi / 180.0 + viewLonOffsetRad),
                viewLatRad: Float(clampedLat * .pi / 180.0),
                beaconLonRad: Float(longitudeDeg * .pi / 180.0),
                beaconLatRad: Float(latitudeDeg * .pi / 180.0),
                showBeacon: showBeacon ? 1.0 : 0.0,
                _pad0: 0.0
            )

            encoder.setRenderPipelineState(pipelineState)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<EarthUniforms>.stride, index: 0)
            encoder.setFragmentTexture(dayTexture, index: 0)
            encoder.setFragmentTexture(nightTexture, index: 1)
            encoder.setFragmentTexture(specTexture, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()

            cmd.present(drawable)
            cmd.commit()

            hasRenderedInitialFrame = true
            updateRenderCadence(for: view, needsCatchUp: needsCatchUp)
        }
    }
}

struct StarfieldCanvasView: View {
    @ObservedObject var motion: SpaceMotionState
    var isAppActive: Bool = true
    var viewLatDeg: Double = 31.23
    var opticalCenter: CGPoint? = nil

    private struct CelestialStar {
        let cosDec: Double
        let sinDec: Double
        let ra: Double
        let radius: CGFloat
        let baseAlpha: Double
        let speed: Double
        let phase: Double
        let color: Color
    }

    private static let stars: [CelestialStar] = {
        func seeded(_ index: Int, _ salt: Int) -> Double {
            let x = sin(Double(index * 127 + salt * 311) * 12.9898) * 43758.5453
            return x - floor(x)
        }
        return (0..<760).map { i in
            let sinDec = seeded(i, 1) * 2.0 - 1.0
            let cosDec = sqrt(max(0.0, 1.0 - sinDec * sinDec))
            let ra = seeded(i, 2) * Double.pi * 2.0
            let tier = seeded(i, 3)
            let radius: CGFloat = tier > 0.90 ? 1.60 : (tier > 0.55 ? 1.05 : 0.70)
            let baseAlpha = tier > 0.90 ? 0.90 : (tier > 0.55 ? 0.58 : 0.34)
            let speed = 0.5 + seeded(i, 4) * 1.1
            let phase = seeded(i, 5) * Double.pi * 2.0
            let tintRoll = seeded(i, 6)
            let color: Color = tintRoll < 0.25
                ? Color(red: 0.78, green: 0.87, blue: 1.0)
                : (tintRoll > 0.82 ? Color(red: 1.0, green: 0.94, blue: 0.84) : Color.white)
            return CelestialStar(
                cosDec: cosDec,
                sinDec: sinDec,
                ra: ra,
                radius: radius,
                baseAlpha: baseAlpha,
                speed: speed,
                phase: phase,
                color: color
            )
        }
    }()

    private static func project(
        cosDec: Double,
        sinDec: Double,
        phi: Double,
        cosLat: Double,
        sinLat: Double,
        center: CGPoint,
        focalLength: CGFloat
    ) -> CGPoint? {
        let sx = cosDec * sin(phi)
        let sy = sinDec
        let sz = cosDec * cos(phi)
        let cx = sx
        let cy = sy * cosLat - sz * sinLat
        let cz = sy * sinLat + sz * cosLat
        guard cz < -0.22 else { return nil }
        let invZ = 1.0 / -cz
        return CGPoint(
            x: center.x + CGFloat(cx * invZ) * focalLength,
            y: center.y - CGFloat(cy * invZ) * focalLength
        )
    }

    var body: some View {
        let clampedLatRad = max(-52.0, min(56.0, viewLatDeg + 9.4)) * Double.pi / 180.0
        let cosLat = cos(clampedLatRad)
        let sinLat = sin(clampedLatRad)

        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isAppActive)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let skyAngle = motion.angleRadians
            let skyVelocity = motion.angularVelocity
            Canvas { context, size in
                let fullRect = CGRect(origin: .zero, size: size)
                context.fill(Path(fullRect), with: .color(Palette.spaceCanvas))

                // Keep starfield perspective steadily anchored to the full canvas center
                let center = opticalCenter ?? CGPoint(x: size.width * 0.5, y: size.height * 0.52)
                let focalLength = max(size.width, size.height) * 0.72

                // Soft deep-indigo radial depth tint behind the left/ring stage
                let glowRadius = max(size.width, size.height) * 0.62
                let radial = Gradient(colors: [
                    Color(hex: 0x101A36, alpha: 0.22),
                    Color(hex: 0x090F22, alpha: 0.08),
                    Color.clear
                ])
                context.fill(
                    Path(fullRect),
                    with: .radialGradient(radial, center: center, startRadius: 0, endRadius: glowRadius)
                )

                let trailAngle = max(-0.14, min(0.14, skyVelocity * 0.055))
                let drawTrail = abs(trailAngle) > 0.002

                for star in Self.stars {
                    let phi = star.ra - skyAngle
                    guard let head = Self.project(
                        cosDec: star.cosDec,
                        sinDec: star.sinDec,
                        phi: phi,
                        cosLat: cosLat,
                        sinLat: sinLat,
                        center: center,
                        focalLength: focalLength
                    ) else { continue }

                    guard head.x >= -40 && head.x <= size.width + 40 && head.y >= -40 && head.y <= size.height + 40 else {
                        continue
                    }

                    // Softly attenuate stars within the left 12pt edge so ConcaveSidebar notch fuses seamlessly
                    let edgeFade = Double(min(1.0, max(0.0, head.x / 12.0)))
                    let twinkle = 0.72 + 0.28 * sin(t * star.speed + star.phase)
                    let alpha = star.baseAlpha * twinkle * edgeFade
                    guard alpha > 0.02 else { continue }

                    // Option B: true 3D curved latitude star-trails during high-speed time-lapse spin
                    if drawTrail {
                        var trailPath = Path()
                        var prevPt: CGPoint? = nil
                        var totalLen: CGFloat = 0
                        for step in 0...4 {
                            let frac = Double(step) / 4.0
                            let samplePhi = star.ra - (skyAngle - trailAngle * (1.0 - frac))
                            guard let pt = Self.project(
                                cosDec: star.cosDec,
                                sinDec: star.sinDec,
                                phi: samplePhi,
                                cosLat: cosLat,
                                sinLat: sinLat,
                                center: center,
                                focalLength: focalLength
                            ) else { continue }
                            if let prev = prevPt {
                                totalLen += hypot(pt.x - prev.x, pt.y - prev.y)
                                trailPath.addLine(to: pt)
                            } else {
                                trailPath.move(to: pt)
                            }
                            prevPt = pt
                        }
                        if totalLen > 1.2 {
                            context.opacity = alpha * 0.56
                            context.stroke(
                                trailPath,
                                with: .color(star.color),
                                style: StrokeStyle(lineWidth: star.radius * 1.5, lineCap: .round, lineJoin: .round)
                            )
                        }
                    }

                    let rect = CGRect(
                        x: head.x - star.radius,
                        y: head.y - star.radius,
                        width: star.radius * 2,
                        height: star.radius * 2
                    )
                    context.opacity = alpha
                    context.fill(Path(ellipseIn: rect), with: .color(star.color))
                }
                context.opacity = 1.0
            }
        }
        .allowsHitTesting(false)
    }
}
