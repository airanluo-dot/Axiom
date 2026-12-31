import Foundation
import Testing
import AxiomMath
@testable import AxiomApp

private func frames(_ signal: NativeToneSignal, _ count: Int) -> ([Float], Bool) {
    var samples = [Float](repeating: .nan, count: count)
    let silence = signal.render(frameCount: count) { samples[$0] = $1 }
    return (samples, silence)
}

@Test @MainActor func toneSignalStartsSilentAndRemainsContinuousAcrossBufferSizes() throws {
    let one = NativeToneSignal(), split = NativeToneSignal()
    let tones = try [MathTone(frequency: 400, gain: 0.25)]
    let initial = frames(one, 193)
    #expect(initial.1 && initial.0.allSatisfy { $0 == 0 })
    try one.publish(tones)
    try split.publish(tones)
    let combined = frames(one, 4800)
    let parts = [17, 103, 128, 1, 337, 4214].flatMap { frames(split, $0).0 }
    #expect(!combined.1)
    #expect(parts == combined.0)
    let crossings = zip(parts.dropFirst(240), parts.dropFirst(241)).filter { $0 <= 0 && $1 > 0 }
    #expect((37...38).contains(crossings.count))
    let rms = sqrt(parts.dropFirst(240).reduce(0.0) { $0 + Double($1) * Double($1) } / 4560)
    #expect(abs(rms - 0.0025 / sqrt(2)) < 1e-9)
}

@Test @MainActor func toneSignalFadesWithoutHoldingADirectCurrentOffsetAndReportsSilence() throws {
    let signal = NativeToneSignal()
    try signal.publish([MathTone(frequency: 1000, gain: 0.5)])
    _ = frames(signal, 4813)
    try signal.publish([])
    let fade = frames(signal, 256)
    #expect(!fade.1)
    #expect(fade.0.allSatisfy { $0.isFinite && abs($0) <= 0.005001 })
    #expect(fade.0.suffix(16).allSatisfy { $0 == 0 })
    let after = frames(signal, 512)
    #expect(after.1 && after.0.allSatisfy { $0 == 0 })
}

@Test @MainActor func toneSignalRefusesUnrepresentableNonzeroOutputAndRetainsPriorControls() throws {
    let signal = NativeToneSignal()
    let normal = try MathTone(frequency: 20, gain: 10)
    try signal.publish(Array(repeating: normal, count: 64))
    _ = frames(signal, 4800)
    #expect(throws: MathError.self) { try signal.publish(Array(repeating: normal, count: 65)) }
    #expect(throws: MathError.self) { try signal.publish([MathTone(frequency: 400, gain: 1e-100)]) }
    let output = frames(signal, 4800)
    #expect(!output.1)
    #expect(output.0.allSatisfy { abs($0) <= 0.100001 })
    #expect(abs((output.0.max() ?? 0) - 0.1) < 1e-6)
    try signal.publish([MathTone(frequency: 400, gain: 0)])
    _ = frames(signal, 256)
    #expect(frames(signal, 256).1)
}
