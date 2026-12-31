#if os(macOS)
import AVFoundation
import XCTest
import AxiomMath
import AxiomAutomation
@testable import AxiomApp

/// Actual AVAudioEngine offline rendering. These fixed mathematical signals
/// never open a speaker output and are not physical/audibility acceptance.
final class NativeToneTests: XCTestCase {
    @MainActor private func withRenderer<T>(_ tones: [MathTone],
        _ body: @MainActor (AVAudioEngine, NativeToneSignal, AVAudioFormat) throws -> T) throws -> T {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: NativeToneSignal.sampleRate, channels: 2))
        let signal = NativeToneSignal()
        try signal.publish(tones)
        let node = try signal.makeNode(format: format)
        let engine = AVAudioEngine()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4800)
        engine.prepare()
        try engine.start()
        defer { engine.stop(); engine.detach(node) }
        return try body(engine, signal, format)
    }

    private func render(_ engine: AVAudioEngine, format: AVAudioFormat) throws -> [[Float]] {
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        for _ in 0..<8 {
            let status = try engine.renderOffline(4800, to: buffer)
            if status == .cannotDoInCurrentContext { continue }
            guard status == .success, buffer.frameLength == 4800, let channels = buffer.floatChannelData else {
                throw MathError.nonConvergence("Actual offline audio rendering failed or returned a short buffer")
            }
            return (0..<2).map { Array(UnsafeBufferPointer(start: channels[$0], count: 4800)) }
        }
        throw MathError.nonConvergence("Actual offline audio rendering remained unavailable")
    }

    private func amplitude(_ values: [Float], frequency: Double) -> Double {
        var sine = 0.0, cosine = 0.0
        for (index, value) in values.enumerated() {
            let angle = 2 * Double.pi * frequency * Double(index) / 48_000
            sine += Double(value) * sin(angle); cosine += Double(value) * cos(angle)
        }
        return 2 * hypot(sine, cosine) / Double(values.count)
    }

    @MainActor func testActualRendererPreservesFrequencyGainAndStereoAtBothRangeEnds() throws {
        for frequency in [20.0,400,20_000] {
            let gain = frequency == 20_000 ? 0.025 : 0.25
            try withRenderer([MathTone(frequency: frequency, gain: gain)]) { engine, _, format in
                _ = try render(engine, format: format) // allow the bounded five-millisecond gain ramp
                let channels = try render(engine, format: format)
                XCTAssertEqual(channels[0], channels[1])
                XCTAssertTrue(channels[0].allSatisfy(\.isFinite))
                let expectedAmplitude = gain * 0.01
                XCTAssertEqual(amplitude(channels[0], frequency: frequency), expectedAmplitude, accuracy: 2e-7)
                let rms = sqrt(channels[0].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(channels[0].count))
                XCTAssertEqual(rms, expectedAmplitude / sqrt(2), accuracy: 2e-7)
                XCTAssertLessThanOrEqual(channels[0].map { abs($0) }.max() ?? 0, Float(0.100001))
            }
        }
    }

    @MainActor func testActualRendererUpdatesControlsAndProducesZeroAfterMute() throws {
        try withRenderer([MathTone(frequency: 400, gain: 0.25)]) { engine, signal, format in
            _ = try render(engine, format: format)
            try signal.publish([MathTone(frequency: 1000, gain: 0.5)])
            _ = try render(engine, format: format)
            let changed = try render(engine, format: format)
            XCTAssertEqual(amplitude(changed[0], frequency: 1000), 0.005, accuracy: 2e-7)
            try signal.publish([])
            _ = try render(engine, format: format)
            let silent = try render(engine, format: format)
            XCTAssertTrue(silent.flatMap { $0 }.allSatisfy { $0 == 0 })
        }
    }

    @MainActor func testActualMixerRetainsIndependentRelativeGains() throws {
        try withRenderer([MathTone(frequency: 400, gain: 0.25),MathTone(frequency: 1000, gain: 0.5)]) { engine, _, format in
            _ = try render(engine, format: format)
            let values = try render(engine, format: format)[0]
            XCTAssertEqual(amplitude(values, frequency: 400), 0.00125, accuracy: 2e-7)
            XCTAssertEqual(amplitude(values, frequency: 1000), 0.0025, accuracy: 2e-7)
        }
    }

    @MainActor func testActualRendererLimitsHeadroomAndRejectsExcessVoices() throws {
        let tone = try MathTone(frequency: 20, gain: 10)
        try withRenderer(Array(repeating: tone, count: 64)) { engine, signal, format in
            _ = try render(engine, format: format)
            let values = try render(engine, format: format)[0]
            XCTAssertEqual(amplitude(values, frequency: 20), 0.1, accuracy: 2e-7)
            XCTAssertLessThanOrEqual(values.map { abs($0) }.max() ?? 0, Float(0.100001))
            XCTAssertThrowsError(try signal.publish(Array(repeating: tone, count: 65)))
        }
    }

    @MainActor func testCoordinateCueRendersTheSelectedStereoSideOffline() throws {
        for x in [0.0, 0.5, 1.0] {
            let pulse = try TraceTonePulse(normalizedY: 0.4, normalizedX: x)
            let buffer = try pulse.makeBuffer()
            XCTAssertEqual(buffer.frameLength, 2640)
            XCTAssertEqual(buffer.format.channelCount, 2)
            XCTAssertEqual(buffer.format.sampleRate, 48_000)
            let engine = AVAudioEngine()
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
            try engine.enableManualRenderingMode(.offline, format: buffer.format, maximumFrameCount: 4800)
            engine.prepare()
            try engine.start()
            defer { node.stop(); engine.stop(); engine.detach(node) }
            node.scheduleBuffer(buffer)
            node.play()
            let channels = try render(engine, format: buffer.format)
            let peaks = channels.map { samples in samples.map { abs($0) }.max() ?? 0 }
            for side in 0..<2 {
                if (x == 0 && side == 1) || (x == 1 && side == 0) {
                    XCTAssertEqual(peaks[side], 0, accuracy: 1e-7)
                } else {
                    XCTAssertGreaterThan(peaks[side], 0.05)
                    XCTAssertLessThanOrEqual(peaks[side], 0.120001)
                    XCTAssertGreaterThan(amplitude(channels[side], frequency: 440), 0.02)
                }
            }
            if x == 0.5 { XCTAssertEqual(channels[0], channels[1]) }
            XCTAssertTrue(channels.allSatisfy { $0.suffix(512).allSatisfy { $0 == 0 } })
        }
    }

    @MainActor func testToneLayoutUsesTheNativeTypesetterAndRejectsWrongAudioFormats() throws {
        let value = try MathEngine().evaluate("tone(400,1/4)")
        let layout = try MathTypesetting.layout(value: value)
        XCTAssertGreaterThan(layout.width, 0)
        let signal = NativeToneSignal()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        XCTAssertThrowsError(try signal.makeNode(format: format))
    }
}
#endif
