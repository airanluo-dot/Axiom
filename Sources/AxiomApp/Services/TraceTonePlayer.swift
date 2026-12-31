import Foundation
import AxiomMath

/// A single nonmusical coordinate cue. Pan is part of this buffer so a
/// subsequent position cannot move an earlier sound across the stereo field.
struct TraceTonePulse: Sendable {
    static let sampleRate = 48_000.0
    static let frames = 2_640 // 55 ms
    let frequency: Double
    private let leftGain: Double
    private let rightGain: Double

    init(normalizedY y: Double, normalizedX x: Double) throws {
        guard (0...1).contains(x), (0...1).contains(y) else {
            throw MathError.domain("声音追踪需要视口内的有限坐标")
        }
        frequency = 220 * exp2(2.5 * y)
        let angle = x * (.pi / 2)
        leftGain = x == 1 ? 0 : cos(angle)
        rightGain = sin(angle)
    }

    func render(write: (Int, Float, Float) -> Void) {
        let phase = 2 * .pi * frequency / Self.sampleRate
        let last = Self.frames - 1
        write(0, 0, 0)
        for index in 1..<last {
            let envelope = sin(.pi * Double(index) / Double(last))
            let sample = 0.12 * envelope * sin(phase * Double(index))
            write(index, Float(leftGain * sample), Float(rightGain * sample))
        }
        write(last, 0, 0)
    }
}

#if os(macOS)
import AVFoundation

extension TraceTonePulse {
    func makeBuffer() throws -> AVAudioPCMBuffer {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.frames)),
              let channels = buffer.floatChannelData else {
            throw MathError.unsupported("无法为坐标提示创建立体声音频缓冲区")
        }
        buffer.frameLength = buffer.frameCapacity
        render { index, left, right in
            channels[0][index] = left
            channels[1][index] = right
        }
        return buffer
    }
}

@MainActor
final class TraceTonePlayer {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var lastPlayed: ContinuousClock.Instant?
    private var releaseWhenIdle: Task<Void, Never>?

    func play(normalizedY: Double, normalizedX: Double) throws {
        let pulse = try TraceTonePulse(normalizedY: normalizedY, normalizedX: normalizedX)
        if let lastPlayed, lastPlayed.duration(to: .now) < .milliseconds(65) { return }
        let buffer = try pulse.makeBuffer()
        if let engine, engine.isRunning, let player {
            player.scheduleBuffer(buffer)
            if !player.isPlaying { player.play() }
        } else {
            stop()
            let next = AVAudioEngine()
            let node = AVAudioPlayerNode()
            next.attach(node)
            next.connect(node, to: next.mainMixerNode, format: buffer.format)
            next.prepare()
            do {
                try next.start()
            } catch {
                next.stop()
                next.detach(node)
                throw error
            }
            node.scheduleBuffer(buffer)
            node.play()
            engine = next
            player = node
        }
        lastPlayed = .now
        releaseWhenIdle?.cancel()
        releaseWhenIdle = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            if !Task.isCancelled { self?.stop() }
        }
    }

    func stop() {
        releaseWhenIdle?.cancel()
        releaseWhenIdle = nil
        player?.stop()
        engine?.stop()
        if let player { engine?.detach(player) }
        engine = nil
        player = nil
        lastPlayed = nil
    }
}
#endif
