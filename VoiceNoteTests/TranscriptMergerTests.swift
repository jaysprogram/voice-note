import Foundation
import Testing
@testable import VoiceNote

struct TranscriptMergerTests {
    let me = Speaker.me()

    private func segment(_ start: TimeInterval, _ end: TimeInterval, _ text: String, speaker: Int? = nil) -> TranscriptSegment {
        TranscriptSegment(start: start, end: end, text: text, speaker: speaker)
    }

    private func names(_ result: TranscriptMerger.Result) -> [String] {
        let byID = Dictionary(uniqueKeysWithValues: result.speakers.map { ($0.id, $0.name) })
        return result.utterances.map { byID[$0.speakerID] ?? "?" }
    }

    // MARK: Calls (mic + system)

    @Test func micAndSystemAreInterleavedByTime() {
        let mic = [segment(0, 2, "Hi everyone."), segment(10, 12, "Sounds good to me.")]
        let system = [segment(4, 8, "Let's ship it on Friday.", speaker: 0)]

        let result = TranscriptMerger.merge(mic: mic, system: system, me: me)

        #expect(result.utterances.map(\.text) == ["Hi everyone.", "Let's ship it on Friday.", "Sounds good to me."])
        #expect(names(result) == ["Me", "Speaker 1", "Me"])
    }

    @Test func eachCallVoiceGetsItsOwnSpeaker() {
        let system = [
            segment(0, 2, "I think we can ship Friday.", speaker: 3),
            segment(3, 5, "Design is ready.", speaker: 1),
            segment(6, 8, "Great, Friday it is.", speaker: 3),
        ]

        let result = TranscriptMerger.merge(mic: [], system: system, me: me)

        #expect(names(result) == ["Speaker 1", "Speaker 2", "Speaker 1"])
        #expect(result.speakers.map(\.name) == ["Speaker 1", "Speaker 2"])
        #expect(result.speakers.map(\.colorIndex) == [0, 1])
    }

    @Test func micEchoOfSystemAudioIsDropped() {
        // Without headphones the mic hears the call ~150 ms late, with slightly different wording.
        let system = [segment(4.0, 8.0, "I think we can ship it Friday, if the bug is fixed.", speaker: 0)]
        let mic = [segment(4.2, 8.3, "I think we can ship it on Friday if the bug is fixed")]

        let result = TranscriptMerger.merge(mic: mic, system: system, me: me)

        #expect(names(result) == ["Speaker 1"])
        #expect(!result.speakers.contains { $0.isMe })
    }

    @Test func echoWithDifferentWordFormsIsDropped() {
        // Real case: the two tracks transcribed the same audio with different wording.
        let system = [segment(22.9, 25.3, "A spoken tongues and summoned Jesus!")]
        let mic = [segment(23.1, 24.9, "I spoke in tongues and summoned Jesus.")]

        #expect(TranscriptMerger.isBleed(mic[0], system: system))
    }

    @Test func garbledEchoIsDroppedWhenTheMicHearsTheCall() {
        // Real case: Whisper spelled made-up words differently on each track, so words don't match.
        let system = [segment(13.5, 15.4, "Kak-noskt-milp", speaker: 0)]
        let mic = [segment(13.7, 14.8, "Kak Nost..."), segment(42.3, 44, "Hi. How are you?")]
        let callSpeech = [(4.4, 20.1)]

        let result = TranscriptMerger.merge(mic: mic, system: system, systemSpeech: callSpeech, micHearsCall: true, me: me)

        #expect(result.utterances.map(\.text) == ["Kak-noskt-milp", "Hi. How are you?"])
        #expect(names(result) == ["Speaker 1", "Me"])
    }

    @Test func talkingOverTheCallIsKeptWithHeadphones() {
        let system = [segment(4, 8, "Design is ready on my side.", speaker: 0)]
        let mic = [segment(6, 9, "Great, can you send the assets today?")]

        let result = TranscriptMerger.merge(mic: mic, system: system, systemSpeech: [(4, 8)], micHearsCall: false, me: me)

        #expect(result.utterances.count == 2)
        #expect(names(result).contains("Me"))
    }

    @Test func sameWordsFarApartInTimeAreNotBleed() {
        let system = [segment(4, 6, "Ship it on Friday.")]
        let mic = [segment(60, 62, "Ship it on Friday.")]

        #expect(!TranscriptMerger.isBleed(mic[0], system: system))
    }

    // MARK: In person / lectures (mic only)

    @Test func micOnlyVoicesBecomeNumberedSpeakers() {
        let mic = [
            segment(0, 5, "Today we're talking about recursion.", speaker: 0),
            segment(6, 8, "Is the base case always zero?", speaker: 1),
            segment(9, 14, "Not always.", speaker: 0),
        ]

        let result = TranscriptMerger.merge(mic: mic, system: [], me: me)

        #expect(names(result) == ["Speaker 1", "Speaker 2", "Speaker 1"])
        #expect(!result.speakers.contains { $0.isMe })
    }

    @Test func singleVoiceIsMeInAMeeting() {
        let mic = [segment(0, 5, "Hello, today we're going to talk about…", speaker: 0)]

        #expect(names(TranscriptMerger.merge(mic: mic, system: [], singleVoiceIsMe: true, me: me)) == ["Me"])
    }

    @Test func singleVoiceIsTheSpeakerInALecture() {
        let mic = [segment(0, 5, "Today we're talking about recursion.", speaker: 0)]

        #expect(names(TranscriptMerger.merge(mic: mic, system: [], singleVoiceIsMe: false, me: me)) == ["Speaker 1"])
    }

    @Test func micOnlyWithoutDiarizationIsAllMe() {
        let result = TranscriptMerger.merge(mic: [segment(0, 2, "Note to self.")], system: [], me: me)

        #expect(names(result) == ["Me"])
    }

    @Test func unattributedLinesTakeTheNeighbouringSpeaker() {
        let segments = [segment(0, 1, "Look.", speaker: nil), segment(2, 3, "A", speaker: 2), segment(4, 5, "B", speaker: nil)]

        let (speakers, labels) = TranscriptMerger.label(segments)

        #expect(speakers.count == 1)
        #expect(labels == [speakers[0].id, speakers[0].id, speakers[0].id])
    }

    // MARK: Helpers

    @Test func consecutiveLinesFromOneSpeakerAreGrouped() {
        let system = [segment(0, 3, "First point.", speaker: 0), segment(3.5, 6, "Second point.", speaker: 0), segment(20, 22, "Later.", speaker: 0)]

        let result = TranscriptMerger.merge(mic: [], system: system, me: me)

        #expect(result.utterances.map(\.text) == ["First point. Second point.", "Later."])
        #expect(result.utterances.first?.end == 6)
    }

    @Test func shortWordsNeedAnExactMatch() {
        #expect(TranscriptMerger.sameWordForm("spoke", "spoken"))
        #expect(TranscriptMerger.sameWordForm("kinda", "kind"))
        #expect(!TranscriptMerger.sameWordForm("in", "into"))
        #expect(!TranscriptMerger.sameWordForm("ship", "shipping"))
    }

    @Test func wordsIgnoreCaseAndPunctuation() {
        #expect(TranscriptMerger.words("Friday, it's DONE!") == ["friday", "it's", "done"])
    }
}
