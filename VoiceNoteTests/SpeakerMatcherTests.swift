import Testing
@testable import VoiceNote

struct SpeakerMatcherTests {
    @Test func cosineDistanceOfSameAndOppositeVoices() {
        #expect(abs(SpeakerMatcher.cosineDistance([1, 2, 3], [2, 4, 6])) < 1e-6)
        #expect(abs(SpeakerMatcher.cosineDistance([1, 0], [0, 1]) - 1) < 1e-6)
    }

    @Test func overlapCountsSharedTimeOnce() {
        let overlap = SpeakerMatcher.overlapFraction(of: [(0, 10)], with: [(2, 6), (4, 8)])
        #expect(abs(overlap - 0.6) < 1e-9)
    }

    @Test func echoThroughSpeakersIsDetected() {
        // Measured on a real recording: echo voice distance 0.126, 93% overlap.
        let call: [Float] = [1, 0.2, 0.1]
        let echo = SpeakerMatcher.Voice(centroid: [1, 0.3, 0.05], spans: [(4, 18), (22, 38)])

        #expect(SpeakerMatcher.micHearsCall(micVoices: [echo], callVoices: [call], callSpeech: [(4, 20), (22, 38)]))
    }

    @Test func ownVoiceWithHeadphonesIsNotEcho() {
        let call: [Float] = [1, 0, 0]
        let me = SpeakerMatcher.Voice(centroid: [0, 1, 0], spans: [(4, 8)])

        #expect(!SpeakerMatcher.micHearsCall(micVoices: [me], callVoices: [call], callSpeech: [(4, 8)]))
    }

    @Test func similarVoiceTalkingAtOtherTimesIsNotEcho() {
        let call: [Float] = [1, 0, 0]
        let lookalike = SpeakerMatcher.Voice(centroid: [1, 0.05, 0], spans: [(30, 40)])

        #expect(!SpeakerMatcher.micHearsCall(micVoices: [lookalike], callVoices: [call], callSpeech: [(0, 10)]))
    }
}
