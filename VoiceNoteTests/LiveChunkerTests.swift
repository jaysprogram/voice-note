import Foundation
import Testing
@testable import VoiceNote

struct LiveChunkerTests {
    /// Room noise at roughly `decibels` dBFS.
    private func noise(_ seconds: Double, decibels: Float = -45) -> [Float] {
        let amplitude = pow(10, decibels / 20) * 1.7 // uniform noise RMS ≈ amplitude / √3
        return (0..<Int(seconds * 16_000)).map { _ in Float.random(in: -amplitude...amplitude) }
    }

    /// A voice-like tone at roughly `decibels` dBFS on top of room noise.
    private func speech(_ seconds: Double, decibels: Float = -20) -> [Float] {
        let amplitude = pow(10, decibels / 20) * 1.414
        return noise(seconds).enumerated().map { index, n in
            n + amplitude * sin(2 * .pi * 180 * Float(index) / 16_000)
        }
    }

    /// Continuous talking: 0.7 s words with 0.1 s gaps, like real speech (never a pause long enough to cut).
    private func monologue(_ seconds: Double) -> [Float] {
        (0..<Int(seconds / 0.8)).flatMap { _ in speech(0.7) + noise(0.1) }
    }

    private func feed(_ audio: [Float], into chunker: inout LiveChunker) -> [LiveChunker.Chunk] {
        stride(from: 0, to: audio.count, by: 1_600).flatMap { start in
            chunker.append(Array(audio[start..<min(start + 1_600, audio.count)]))
        }
    }

    @Test func sentencesSeparatedByPausesBecomeChunks() {
        var chunker = LiveChunker()
        let audio = noise(2) + speech(1.5) + noise(1.2) + speech(2) + noise(1.2)

        let chunks = feed(audio, into: &chunker)

        #expect(chunks.count == 2)
        #expect(abs(chunks[0].start - 1.75) < 0.1) // 2 s minus the 0.25 s pre-roll
        #expect(abs(chunks[1].start - 4.45) < 0.1)
    }

    @Test func roomNoiseFromTheFirstSecondIsNotSpeech() {
        // Regression: a fixed starting noise estimate treated a normal room (-45 dB) as speech.
        var chunker = LiveChunker()
        _ = feed(noise(5), into: &chunker)
        #expect(!chunker.isSpeaking)
        #expect(chunker.finish() == nil)
    }

    @Test func digitalSilenceThenSpeechWorks() {
        var chunker = LiveChunker()
        let audio = [Float](repeating: 0, count: 32_000) + speech(1.5) + [Float](repeating: 0, count: 20_000)

        #expect(feed(audio, into: &chunker).count == 1)
    }

    @Test func longMonologueIsCutSoTextKeepsAppearing() {
        var chunker = LiveChunker()
        chunker.maxChunk = 5

        let chunks = feed(monologue(12), into: &chunker)

        #expect(chunks.count == 2)
        #expect(chunker.isSpeaking)
    }

    @Test func continuousTalkIsCutAtABreathAfterFourSeconds() {
        // Real case: two people talking for 12 s with no 0.7 s pause showed nothing until the end.
        var chunker = LiveChunker()
        let talk = (0..<12).flatMap { _ in speech(0.7) + noise(0.3) } // 0.3 s breaths

        let chunks = feed(talk, into: &chunker)

        #expect(chunks.count == 2)
        for chunk in chunks {
            let length = Double(chunk.samples.count) / 16_000
            #expect(length >= 4 && length < 6)
        }
    }

    @Test func clicksAreIgnored() {
        var chunker = LiveChunker()
        #expect(feed(noise(1) + speech(0.15) + noise(1.5), into: &chunker).isEmpty)
    }

    @Test func speakingFlagFollowsTheVoice() {
        var chunker = LiveChunker()
        _ = feed(noise(1) + speech(1), into: &chunker)
        #expect(chunker.isSpeaking)
        _ = feed(noise(1.2), into: &chunker)
        #expect(!chunker.isSpeaking)
    }
}
