import Testing
@testable import VoiceNote

struct NameCorrectorTests {
    let corrector = NameCorrector(
        title: "Crowther v. Board of Regents",
        notes: "- ask about Cannon's holding\n- Schulman for the US\n- follow up",
        names: ["Gregory Dubinsky"]
    )

    @Test func termsComeFromNamesTitleAndCapitalizedNoteWords() {
        #expect(corrector.terms == ["Gregory", "Dubinsky", "Crowther", "Board", "Regents", "Cannon", "Schulman"])
    }

    @Test func soundAlikeSpellingsTakeTheUsersSpelling() {
        #expect(corrector.correct("As canon held, Mr. Shulman said.") == "As Cannon held, Mr. Schulman said.")
        #expect(corrector.correct("Mr. Dubinski, canon's reasoning") == "Mr. Dubinsky, Cannon's reasoning")
    }

    @Test func differentSoundingWordsAreLeftAlone() {
        let text = "The board heard regents and a cannonball, then the bored crowd left."
        #expect(corrector.correct(text) == text)
    }

    @Test func spellingsThatDifferOnlyInCaseAreLeftAlone() {
        #expect(corrector.correct("cannon fire") == "cannon fire")
    }

    @Test func vowelsKeepSimilarWordsApart() {
        let corrector = NameCorrector(title: nil, notes: "Harris, Brown, Thomas", names: [])
        let text = "It was hers, a brow raised, many times."
        #expect(corrector.correct(text) == text)
    }

    @Test func soundKeys() {
        #expect(NameCorrector.soundKey("Cannon") == NameCorrector.soundKey("canon"))
        #expect(NameCorrector.soundKey("Schulman") == NameCorrector.soundKey("Shulman"))
        #expect(NameCorrector.soundKey("Dubinsky") == NameCorrector.soundKey("Dubinski"))
        #expect(NameCorrector.soundKey("Gorsuch") != NameCorrector.soundKey("Gorsuk"))
    }

    @Test func defaultSpeakerNamesAndTitleAreNotTerms() {
        let meeting = Meeting(
            title: "New meeting",
            speakers: [.me(), Speaker(name: "Speaker 1", colorIndex: 0), Speaker(name: "Others", colorIndex: 1), Speaker(name: "Dana Whitfield", colorIndex: 2)]
        )
        #expect(meeting.nameCorrector.terms == ["Dana", "Whitfield"])
    }
}
