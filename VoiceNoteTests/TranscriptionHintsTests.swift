import Testing
@testable import VoiceNote

struct TranscriptionHintsTests {
    @Test func titleNamesAndCapitalizedNoteWordsBecomeHints() {
        let hints = Transcriber.hints(
            title: "Crowther v. Board of Regents",
            notes: "- cannon v. univ of chicago → Cannon\n- ask Gedge about § 2000d-7\n- follow up w/ Alex",
            names: ["Alex", "Priya"]
        )
        #expect(hints == "Crowther v. Board of Regents. Alex, Priya, Cannon, Gedge, 2000d-7.")
    }

    @Test func plainLowercaseNotesAddNothing() {
        #expect(Transcriber.hints(title: nil, notes: "onboarding friday? alex bug", names: []) == nil)
    }

    @Test func repeatsAreListedOnce() {
        #expect(Transcriber.hints(title: nil, notes: "Cannon. CANNON cannon Cannon's", names: ["cannon"]) == "cannon, Cannon's.")
    }

    @Test func longNotesStayWithinWhispersPromptLimit() {
        let notes = (1...500).map { "Term\($0)" }.joined(separator: " ")
        let hints = Transcriber.hints(title: nil, notes: notes, names: [])!
        #expect(hints.count < 650)
        #expect(hints.hasPrefix("Term1, Term2,"))
    }

    @Test func defaultSpeakerNamesAndDefaultTitleAreNotHints() {
        let meeting = Meeting(
            title: "New meeting",
            speakers: [.me(), Speaker(name: "Speaker 1", colorIndex: 0), Speaker(name: "Others", colorIndex: 1), Speaker(name: "Dana", colorIndex: 2)]
        )
        #expect(meeting.transcriptionHints == "Dana.")
    }
}
