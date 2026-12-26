import Foundation
import AVFoundation

/// Zero-latency pre-warmed AVAudioEngine player using the bundled custom completion WAV
/// plus an independent velocity-coupled looping time-jump clockwork player.
final class SoundFeedback {
    static let shared = SoundFeedback()

    private let engine = AVAudioEngine()
    private let players: [AVAudioPlayerNode] = [AVAudioPlayerNode(), AVAudioPlayerNode(), AVAudioPlayerNode()]
    private let buffer: AVAudioPCMBuffer?
    private let spinPlayer = AVAudioPlayerNode()
    private let spinVarispeed = AVAudioUnitVarispeed()
    private let spinBuffer: AVAudioPCMBuffer?
    private var spinBufferDuration: Double = 9.404
    private var nextPlayerIndex: Int = 0
    private var isReady: Bool = false
    private var masterEnabled: Bool = true
    private var isSpinPlaying: Bool = false
    private var currentSpinRate: Double = 0.86
    private var currentSpinVolume: Float = 0.0
    private var estimatedCursorSec: Double = 0.0
    private var lastModulateUptime: TimeInterval = 0.0
    private var tailTimer: Timer? = nil

    // Measured 「答」 peak & post-「答」 valley timestamps inside `Resources/timejump.wav`
    private static let tockPeakSeconds: [Double] = [
        0.51, 0.95, 1.44, 1.90, 2.37, 2.83, 3.30, 3.76, 4.23, 4.69,
        5.16, 5.62, 6.09, 6.55, 6.99, 7.48, 7.95, 8.42, 8.89
    ]
    private static let tockTailSeconds: [Double] = [
        0.64, 1.09, 1.57, 2.03, 2.50, 2.96, 3.43, 3.89, 4.36, 4.82,
        5.29, 5.75, 6.22, 6.68, 7.13, 7.61, 8.08, 8.55, 9.02
    ]

    private init() {
        let loaded = Self.loadBundledWAV(named: "completion") ?? Self.synthesizeFallbackBuffer()
        self.buffer = loaded
        let loadedSpin = Self.loadBundledWAV(named: "timejump") ?? Self.synthesizeTimeJumpFallbackBuffer()
        self.spinBuffer = loadedSpin
        if let loadedSpin {
            self.spinBufferDuration = max(1.0, Double(loadedSpin.frameLength) / max(1.0, loadedSpin.format.sampleRate))
        }

        var needsPrepare = false
        if let format = loaded?.format {
            for player in players {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                player.volume = 0.15
            }
            needsPrepare = true
        }
        if let spinFormat = loadedSpin?.format {
            engine.attach(spinPlayer)
            engine.attach(spinVarispeed)
            engine.connect(spinPlayer, to: spinVarispeed, format: spinFormat)
            engine.connect(spinVarispeed, to: engine.mainMixerNode, format: spinFormat)
            spinPlayer.volume = 0.0
            spinVarispeed.rate = 0.82
            needsPrepare = true
        }
        if needsPrepare {
            engine.mainMixerNode.outputVolume = 1.0
            engine.prepare()
        }
    }

    private static func loadBundledWAV(named name: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else {
            return nil
        }
        guard let file = try? AVAudioFile(forReading: url) else {
            return nil
        }
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        do {
            try file.read(into: pcmBuffer)
            return pcmBuffer
        } catch {
            return nil
        }
    }

    private static func synthesizeFallbackBuffer() -> AVAudioPCMBuffer? {
        let sampleRate: Double = 44100
        let duration: Double = 0.165
        let frameCount = AVAudioFrameCount(sampleRate * duration)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        pcmBuffer.frameLength = frameCount
        if let channel = pcmBuffer.floatChannelData?[0] {
            func renderTone(t: Double, onset: Double, freq: Double, tau: Double, gain: Double, harmonicMix: Double) -> Double {
                let local = t - onset
                guard local >= 0 else { return 0 }
                let attack = min(1.0, local / 0.0018)
                let decay = exp(-local / tau)
                let fundamental = sin(2.0 * .pi * freq * local)
                let harmonic = sin(2.0 * .pi * freq * 2.0 * local) * harmonicMix
                return (fundamental + harmonic) * attack * decay * gain
            }
            for i in 0..<Int(frameCount) {
                let t = Double(i) / sampleRate
                let v1 = renderTone(t: t, onset: 0.000, freq: 784.0, tau: 0.020, gain: 0.25, harmonicMix: 0.18)
                let v2 = renderTone(t: t, onset: 0.044, freq: 1174.66, tau: 0.032, gain: 0.30, harmonicMix: 0.15)
                channel[i] = Float(max(-0.98, min(0.98, v1 + v2)))
            }
        }
        return pcmBuffer
    }

    /// Clean pure-DSP mechanical tick-tock fallback when `Resources/timejump.wav` is absent (e.g., source builds).
    private static func synthesizeTimeJumpFallbackBuffer() -> AVAudioPCMBuffer? {
        let sampleRate: Double = 44100
        let duration: Double = 9.404
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        pcmBuffer.frameLength = frameCount
        guard let channel = pcmBuffer.floatChannelData?[0] else { return pcmBuffer }
        for i in 0..<Int(frameCount) { channel[i] = 0 }

        func addEscapementClick(at sec: Double, freq: Double, gain: Double, decayTau: Double) {
            let startIdx = Int(sec * sampleRate)
            let len = Int(0.055 * sampleRate)
            for j in 0..<len {
                let idx = startIdx + j
                guard idx >= 0 && idx < Int(frameCount) else { continue }
                let local = Double(j) / sampleRate
                let env = min(1.0, local / 0.0009) * exp(-local / decayTau)
                let tone = sin(2.0 * .pi * freq * local) + 0.35 * sin(2.0 * .pi * freq * 2.18 * local)
                channel[idx] = Float(max(-0.98, min(0.98, Double(channel[idx]) + tone * env * gain)))
            }
        }

        for (idx, tock) in tockPeakSeconds.enumerated() {
            let tick = max(0.02, tock - 0.23)
            addEscapementClick(at: tick, freq: idx % 2 == 0 ? 1820.0 : 1760.0, gain: 0.22, decayTau: 0.0065)
            addEscapementClick(at: tock, freq: idx % 2 == 0 ? 1240.0 : 1190.0, gain: 0.26, decayTau: 0.0095)
        }
        return pcmBuffer
    }

    static var isEnabled: Bool {
        get { shared.masterEnabled }
        set { shared.setMasterEnabled(newValue) }
    }

    static func warmUp() {
        shared.ensureRunning()
    }

    static func playCompletion(forcePreview: Bool = false) {
        shared.playInstant(forcePreview: forcePreview)
    }

    static func startTimeJumpLoop(initialRate: Double = 0.86) {
        shared.beginSpinLoop(initialRate: initialRate)
    }

    static func updateTimeJump(progress t: Double, speedNorm: Double, rate: Double) {
        shared.modulateSpinLoop(progress: t, speedNorm: speedNorm, rate: rate)
    }

    static func finishTimeJumpGracefully() {
        shared.scheduleBeatLockedFinish()
    }

    static func stopTimeJumpLoop() {
        shared.endSpinLoop()
    }

    private func setMasterEnabled(_ enabled: Bool) {
        masterEnabled = enabled
        if !enabled {
            endSpinLoop()
            for player in players where player.isPlaying {
                player.stop()
            }
        }
    }

    private func ensureRunning() {
        guard buffer != nil || spinBuffer != nil else { return }
        if !engine.isRunning {
            do {
                try engine.start()
                isReady = true
            } catch {
                isReady = false
            }
        } else {
            isReady = true
        }
    }

    private func playInstant(forcePreview: Bool = false) {
        guard forcePreview || masterEnabled else { return }
        guard let buffer else { return }
        ensureRunning()
        guard isReady else { return }
        let player = players[nextPlayerIndex]
        nextPlayerIndex = (nextPlayerIndex + 1) % players.count
        if player.isPlaying {
            player.stop()
        }
        player.volume = 0.15
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }

    private func cancelTailTimer() {
        tailTimer?.invalidate()
        tailTimer = nil
    }

    private func currentAudioCursorSeconds() -> Double {
        if let lastRender = spinPlayer.lastRenderTime,
           let pt = spinPlayer.playerTime(forNodeTime: lastRender),
           pt.sampleTime >= 0,
           pt.sampleRate > 0 {
            let raw = Double(pt.sampleTime) / pt.sampleRate
            return raw.truncatingRemainder(dividingBy: spinBufferDuration)
        }
        return estimatedCursorSec.truncatingRemainder(dividingBy: spinBufferDuration)
    }

    private func beginSpinLoop(initialRate: Double = 0.86) {
        guard masterEnabled else {
            endSpinLoop()
            return
        }
        guard let spinBuffer else { return }
        ensureRunning()
        guard isReady else { return }
        cancelTailTimer()
        let clampedRate = max(0.65, min(1.45, initialRate))
        currentSpinRate = clampedRate
        lastModulateUptime = ProcessInfo.processInfo.systemUptime
        if !isSpinPlaying {
            spinPlayer.volume = 0.0
            currentSpinVolume = 0.0
            estimatedCursorSec = 0.0
            spinVarispeed.rate = Float(clampedRate)
            spinPlayer.scheduleBuffer(spinBuffer, at: nil, options: .loops, completionHandler: nil)
            spinPlayer.play()
            isSpinPlaying = true
        }
    }

    private func modulateSpinLoop(progress t: Double, speedNorm: Double, rate: Double) {
        guard masterEnabled else {
            endSpinLoop()
            return
        }
        guard isSpinPlaying else { return }
        cancelTailTimer()
        let now = ProcessInfo.processInfo.systemUptime
        let dt = max(0.0, min(0.1, now - lastModulateUptime))
        lastModulateUptime = now
        estimatedCursorSec = (estimatedCursorSec + dt * currentSpinRate).truncatingRemainder(dividingBy: spinBufferDuration)

        let clampedRate = max(0.65, min(1.45, rate))
        currentSpinRate = clampedRate
        spinVarispeed.rate = Float(clampedRate)

        let fadeInRaw = min(1.0, max(0.0, t / 0.14))
        let fadeIn = fadeInRaw * fadeInRaw * (3.0 - 2.0 * fadeInRaw)
        // Maintain audible floor during deceleration so the resolving 「答」 is never swallowed by fade-out.
        let bodyGain = 0.42 + 0.58 * pow(max(0.0, min(1.0, speedNorm)), 0.72)
        let vol = Float(fadeIn * bodyGain * 0.15)
        spinPlayer.volume = vol
        currentSpinVolume = vol
    }

    private func scheduleBeatLockedFinish() {
        guard masterEnabled else {
            endSpinLoop()
            return
        }
        guard isSpinPlaying else { return }
        cancelTailTimer()

        let pos = currentAudioCursorSeconds()
        var chosenTail: Double = Self.tockTailSeconds[0] + spinBufferDuration
        var chosenPeak: Double = Self.tockPeakSeconds[0] + spinBufferDuration
        for idx in 0..<Self.tockTailSeconds.count {
            let tail = Self.tockTailSeconds[idx]
            if tail > pos + 0.025 {
                chosenTail = tail
                chosenPeak = Self.tockPeakSeconds[idx]
                break
            }
        }

        let remAudio = min(0.55, max(0.06, chosenTail - pos))
        let safeRate = max(0.65, currentSpinRate)
        let tailWallDur = remAudio / safeRate
        let peakAudioDelay = max(0.0, (chosenPeak + 0.045) - pos)
        let fadeStartWall = min(tailWallDur * 0.72, peakAudioDelay / safeRate)
        let fadeLenWall = max(0.055, tailWallDur - fadeStartWall)
        let holdVol = max(currentSpinVolume, 0.0675)
        let startUptime = ProcessInfo.processInfo.systemUptime

        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let elapsed = ProcessInfo.processInfo.systemUptime - startUptime
            if elapsed >= tailWallDur {
                self.endSpinLoop()
                return
            }
            if elapsed <= fadeStartWall {
                self.spinPlayer.volume = holdVol
                self.currentSpinVolume = holdVol
            } else {
                let u = min(1.0, max(0.0, (elapsed - fadeStartWall) / fadeLenWall))
                let env = Float(0.5 * (1.0 + cos(.pi * u)))
                let vol = holdVol * env
                self.spinPlayer.volume = vol
                self.currentSpinVolume = vol
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tailTimer = timer
    }

    private func endSpinLoop() {
        cancelTailTimer()
        spinPlayer.volume = 0.0
        currentSpinVolume = 0.0
        if isSpinPlaying {
            spinPlayer.stop()
            isSpinPlaying = false
        }
    }
}
