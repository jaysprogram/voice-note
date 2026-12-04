import Foundation
import Testing
@testable import VoiceNote

struct TranscriptMergerTests {
    let me = UUID()
    let others = UUID()

    private func segment(_ start: TimeInterval, _ end: TimeInterval, _ text: String) -> TranscriptSegment {
        TranscriptSegment(start: start, end: end, text: text)
    }

    @Test func micAndSystemAreInterleavedByTime() {
        let mic = [segment(0, 2, "Hi everyone."), segment(10, 12, "Sounds good to me.")]
        let system = [segment(4, 8, "Let's ship it on Friday.")]

        let merged = TranscriptMerger.merge(mic: mic, system: system, me: me, others: others)

        #expect(merged.map(\.text) == ["Hi everyone.", "Let's ship it on Friday.", "Sounds good to me."])
        #expect(merged.map(\.speakerID) == [me, others, me])
    }

    @Test func micEchoOfSystemAudioIsDropped() {
        // Without headphones the mic hears the call ~150 ms late, with slightly different wording.
        let system = [segment(4.0, 8.0, "I think we can ship it Friday, if the bug is fixed.")]
        let mic = [segment(4.2, 8.3, "I think we can ship it on Friday if the bug is fixed")]

        let merged = TranscriptMerger.merge(mic: mic, system: system, me: me, others: others)

        #expect(merged.count == 1)
        #expect(merged.first?.speakerID == others)
    }

    @Test func echoWithDifferentWordFormsIsDropped() {
        // Real case: the two tracks transcribed the same audio with different wording.
        let system = [segment(22.9, 25.3, "A spoken tongues and summoned Jesus!")]
        let mic = [segment(23.1, 24.9, "I spoke in tongues and summoned Jesus.")]

        #expect(TranscriptMerger.isBleed(mic[0], system: system))
    }

    @Test func shortWordsNeedAnExactMatch() {
        #expect(TranscriptMerger.sameWordForm("spoke", "spoken"))
        #expect(TranscriptMerger.sameWordForm("kinda", "kind"))
        #expect(!TranscriptMerger.sameWordForm("in", "into"))
        #expect(!TranscriptMerger.sameWordForm("ship", "shipping"))
    }

    @Test func ownSpeechOverlappingTheCallIsKept() {
        let system = [segment(4, 8, "Design is ready on my side.")]
        let mic = [segment(6, 9, "Great, can you send the assets today?")]

        let merged = TranscriptMerger.merge(mic: mic, system: system, me: me, others: others)

        #expect(merged.count == 2)
        #expect(merged.contains { $0.speakerID == me })
    }

    @Test func sameWordsFarApartInTimeAreNotBleed() {
        let system = [segment(4, 6, "Ship it on Friday.")]
        let mic = [segment(60, 62, "Ship it on Friday.")]

        #expect(!TranscriptMerger.isBleed(mic[0], system: system))
    }

    @Test func consecutiveLinesFromOneSpeakerAreGrouped() {
        let system = [segment(0, 3, "First point."), segment(3.5, 6, "Second point."), segment(20, 22, "Later.")]

        let merged = TranscriptMerger.merge(mic: [], system: system, me: me, others: others)

        #expect(merged.map(\.text) == ["First point. Second point.", "Later."])
        #expect(merged.first?.end == 6)
    }

    @Test func wordsIgnoreCaseAndPunctuation() {
        #expect(TranscriptMerger.words("Friday, it's DONE!") == ["friday", "it's", "done"])
    }
}
