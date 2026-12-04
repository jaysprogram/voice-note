import Testing
@testable import VoiceNote

struct GapFillingTests {
    @Test func speechWhisperSkippedIsFound() {
        // Real case: the speaker model heard the video from 0.8 s, Whisper's first line started at 23.5 s.
        let speech = [(0.8, 14.6), (23.5, 30.8)]
        let covered = [(23.5, 24.5), (26.1, 30.8)]

        let gaps = Transcriber.untranscribedSpeech(speech, covered: covered)

        #expect(gaps.count == 1)
        #expect(gaps.first?.0 == 0.8)
        #expect(gaps.first?.1 == 14.6)
    }

    @Test func fullyTranscribedSpeechHasNoGaps() {
        let gaps = Transcriber.untranscribedSpeech([(0, 10)], covered: [(0, 4.5), (5, 10)])
        #expect(gaps.isEmpty)
    }

    @Test func shortMissesAreIgnored() {
        // Under 2 s is usually a breath or a cough, not a lost sentence.
        let gaps = Transcriber.untranscribedSpeech([(0, 10)], covered: [(0, 4), (5.5, 10)])
        #expect(gaps.isEmpty)
    }

    @Test func gapInTheMiddleOfATurnIsFound() {
        let gaps = Transcriber.untranscribedSpeech([(0, 20)], covered: [(0, 5), (12, 20)])
        #expect(gaps.count == 1)
        #expect(gaps.first?.0 == 5)
        #expect(gaps.first?.1 == 12)
    }

    @Test func briefPausesDontSplitATurn() {
        // The speaker model splits one turn at short pauses; the missed part should stay one gap.
        let gaps = Transcriber.untranscribedSpeech([(0, 3), (3.4, 6), (6.5, 9)], covered: [])
        #expect(gaps.count == 1)
        #expect(gaps.first?.0 == 0)
        #expect(gaps.first?.1 == 9)
    }
}
