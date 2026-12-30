#if os(macOS)
import AVFoundation
import Foundation

/// Short nonmusical tones encode the traced ordinate; the engine supplies the coordinate.
@MainActor
final class TraceTonePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var prepared = false
    private var lastPlayed = Date.distantPast

    func play(normalizedY: Double, normalizedX: Double) throws {
        guard Date().timeIntervalSince(lastPlayed) > 0.065 else { return }
        let sampleRate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        if !prepared {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            try engine.start()
            player.play()
            prepared = true
        }
        let duration = 0.055, count = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = count
        let frequency = 220 * pow(2, max(0, min(1, normalizedY)) * 2.5)
        for index in 0..<Int(count) {
            let time = Double(index) / sampleRate
            let envelope = sin(Double.pi * time / duration)
            samples[index] = Float(0.12 * envelope * sin(2 * Double.pi * frequency * time))
        }
        player.pan = Float(max(-1, min(1, 2 * normalizedX - 1)))
        player.scheduleBuffer(buffer)
        lastPlayed = Date()
    }

    func stop() {
        if prepared { player.stop(); engine.stop(); prepared = false; engine.detach(player) }
    }
}
#endif
