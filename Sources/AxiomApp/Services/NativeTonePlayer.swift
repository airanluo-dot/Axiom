#if os(macOS)
import AVFoundation
import AudioToolbox
#endif
import Foundation
import Synchronization
import AxiomMath
import AxiomAutomation

/// The main actor publishes controls; only the source-node render callback
/// mutates phases, ramps and scratch storage. Atomics make that ownership
/// explicit without locking or allocating in the audio callback.
final class NativeToneSignal: @unchecked Sendable {
    static let sampleRate = 48_000.0
    static let maximumVoices = WorkspaceTonePlayback.maximumVoices
    private final class Controls: Sendable {
        let frequency = Atomic<UInt64>(0)
        let amplitude = Atomic<UInt64>(0)
    }
    private let controls = (0..<NativeToneSignal.maximumVoices).map { _ in Controls() }
    private let generation = Atomic<UInt64>(0)
    @MainActor private var nextGeneration: UInt64 = 0

    // Render-thread-only storage, allocated before the node starts.
    private var acceptedGeneration: UInt64 = 0
    private var frequencies = [Double](repeating: 0, count: NativeToneSignal.maximumVoices)
    private var amplitudes = [Double](repeating: 0, count: NativeToneSignal.maximumVoices)
    private var scratchFrequencies = [Double](repeating: 0, count: NativeToneSignal.maximumVoices)
    private var scratchAmplitudes = [Double](repeating: 0, count: NativeToneSignal.maximumVoices)
    private var phases = [Double](repeating: 0, count: NativeToneSignal.maximumVoices)
    private var currentAmplitudes = [Double](repeating: 0, count: NativeToneSignal.maximumVoices)

    @MainActor func publish(_ tones: [MathTone]) throws {
        guard tones.count <= Self.maximumVoices else {
            throw MathError.resourceLimit("Native tone rendering supports at most 64 simultaneous voices")
        }
        // A common headroom factor preserves relative gains without clipping.
        // For one voice, gain 1 corresponds to peak 0.01. The sum never exceeds
        // peak 0.1 even when every selected voice has gain 10.
        let scale = 0.01 / Double(max(1, tones.count))
        guard !tones.contains(where: { $0.gain > 0 && Float($0.gain * scale) == 0 }) else {
            throw MathError.resourceLimit("The selected nonzero gain cannot be represented by the Float32 audio output")
        }
        nextGeneration &+= 2
        generation.store(nextGeneration &- 1, ordering: .sequentiallyConsistent)
        for index in 0..<Self.maximumVoices {
            let frequency = index < tones.count ? tones[index].frequency : 0
            let amplitude = index < tones.count ? tones[index].gain * scale : 0
            controls[index].frequency.store(frequency.bitPattern, ordering: .sequentiallyConsistent)
            controls[index].amplitude.store(amplitude.bitPattern, ordering: .sequentiallyConsistent)
        }
        generation.store(nextGeneration, ordering: .sequentiallyConsistent)
    }

    private func receiveControls() {
        let before = generation.load(ordering: .sequentiallyConsistent)
        guard before & 1 == 0, before != acceptedGeneration else { return }
        for index in 0..<Self.maximumVoices {
            scratchFrequencies[index] = Double(bitPattern: controls[index].frequency.load(ordering: .sequentiallyConsistent))
            scratchAmplitudes[index] = Double(bitPattern: controls[index].amplitude.load(ordering: .sequentiallyConsistent))
        }
        // No spin or retry on the real-time thread. A concurrent update is
        // adopted at the next buffer; partially published controls are ignored.
        guard generation.load(ordering: .sequentiallyConsistent) == before else { return }
        for index in 0..<Self.maximumVoices {
            // Removed voices finish fading at their old frequency. Setting
            // it to zero first would turn the tail into a DC offset.
            if scratchFrequencies[index] > 0 || currentAmplitudes[index] == 0 {
                frequencies[index] = scratchFrequencies[index]
            }
            amplitudes[index] = scratchAmplitudes[index]
        }
        acceptedGeneration = before
    }

    /// Shared numerical renderer. One render thread owns the state, and
    /// the nonescaping writer sends each frame to the actual output buffers.
    func render(frameCount: Int, write: (Int, Float) -> Void) -> Bool {
        receiveControls()
        let rampStep = 0.1 / (Self.sampleRate * 0.005)
        var isSilent = true
        for frame in 0..<frameCount {
            var sample = 0.0, amplitudeSum = 0.0
            for index in 0..<Self.maximumVoices {
                let delta = amplitudes[index] - currentAmplitudes[index]
                currentAmplitudes[index] += max(-rampStep, min(rampStep, delta))
                amplitudeSum += currentAmplitudes[index]
                if currentAmplitudes[index] != 0 {
                    sample += currentAmplitudes[index] * sin(2 * Double.pi * phases[index])
                }
                if currentAmplitudes[index] != 0 || amplitudes[index] != 0 {
                    phases[index] += frequencies[index] / Self.sampleRate
                    if phases[index] >= 1 { phases[index] -= 1 }
                }
            }
            if amplitudeSum > 0.1 { sample *= 0.1 / amplitudeSum }
            let projected = Float(sample)
            if projected != 0 { isSilent = false }
            write(frame, projected)
        }
        return isSilent
    }

}

#if os(macOS)
extension NativeToneSignal {
    func makeNode(format: AVAudioFormat) throws -> AVAudioSourceNode {
        guard format.sampleRate == Self.sampleRate, format.channelCount == 2,
              format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
            throw MathError.domain("Native tone rendering requires stereo noninterleaved Float32 at 48000 Hz")
        }
        return AVAudioSourceNode(format: format) { [self] isSilence, _, frames, buffers in
            let output = UnsafeMutableAudioBufferListPointer(buffers)
            let needed = Int(frames) * MemoryLayout<Float>.size
            guard output.count == 2, output.allSatisfy({
                $0.mNumberChannels == 1 && $0.mData != nil && Int($0.mDataByteSize) >= needed
            }) else { return kAudio_ParamError }
            let silent = render(frameCount: Int(frames)) { frame, sample in
                for buffer in output {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = sample
                }
            }
            isSilence.pointee = ObjCBool(silent)
            return noErr
        }
    }
}

@MainActor
final class NativeTonePlayer {
    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var signal: NativeToneSignal?
    var isRunning: Bool { engine?.isRunning == true }

    func play(_ tones: [MathTone]) throws {
        guard !tones.isEmpty else { stop(); return }
        if let signal, let engine, engine.isRunning {
            try signal.publish(tones)
            return
        }
        stop()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: NativeToneSignal.sampleRate, channels: 2) else {
            throw MathError.unsupported("The native tone audio format is unavailable")
        }
        let nextEngine = AVAudioEngine()
        let nextSignal = NativeToneSignal()
        try nextSignal.publish(tones)
        let nextSource = try nextSignal.makeNode(format: format)
        nextEngine.attach(nextSource)
        nextEngine.connect(nextSource, to: nextEngine.mainMixerNode, format: format)
        nextEngine.prepare()
        do { try nextEngine.start() }
        catch {
            nextEngine.stop(); nextEngine.detach(nextSource)
            throw error
        }
        engine = nextEngine; source = nextSource; signal = nextSignal
    }

    func stop() {
        engine?.stop()
        if let source { engine?.detach(source) }
        source = nil; signal = nil; engine = nil
    }
}
#endif
