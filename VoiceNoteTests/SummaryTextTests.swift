import Testing
@testable import VoiceNote

struct SummaryTextTests {
    @Test func shortTranscriptIsOnePart() {
        let transcript = "[0:01] Me: Hi.\n[0:02] Alex: Hello."
        #expect(SummaryText.chunks(transcript, maxTokens: 1_000) == [transcript])
    }

    @Test func longTranscriptSplitsBetweenLinesOnly() {
        let lines = (0..<100).map { "[0:\(String(format: "%02d", $0 % 60))] Speaker 1: This is sentence number \($0) of the meeting." }
        let transcript = lines.joined(separator: "\n")

        let parts = SummaryText.chunks(transcript, maxTokens: 300)

        #expect(parts.count > 1)
        #expect(parts.joined(separator: "\n") == transcript)
        for part in parts {
            #expect(SummaryText.estimatedTokens(part) <= 300 + 20)
            #expect(part.split(separator: "\n").allSatisfy { lines.contains(String($0)) })
        }
    }

    @Test func overlongLineBecomesItsOwnPart() {
        let long = String(repeating: "word ", count: 400)
        let parts = SummaryText.chunks("short\n\(long)\nshort", maxTokens: 50)
        #expect(parts == ["short", long, "short"])
    }

    @Test func thinkingAndPreambleAreRemoved() {
        let output = "<think>\nLet me figure out the decisions.\n</think>\nSure! Here are your notes:\n# Onboarding launch\n## TL;DR\nShip Friday."
        #expect(SummaryText.cleaned(output) == "# Onboarding launch\n## TL;DR\nShip Friday.")
    }

    @Test func unfinishedThinkingIsHiddenWhileStreaming() {
        #expect(SummaryText.cleaned("<think>\nStill working on it") == "")
    }

    @Test func titleIsSplitFromBody() {
        let (title, body) = SummaryText.splitTitle("# Onboarding v2 launch plan\n\n## TL;DR\nShip Friday.")
        #expect(title == "Onboarding v2 launch plan")
        #expect(body == "## TL;DR\nShip Friday.")
    }

    @Test func missingTitleKeepsBody() {
        let (title, body) = SummaryText.splitTitle("## TL;DR\nShip Friday.")
        #expect(title == nil)
        #expect(body == "## TL;DR\nShip Friday.")
    }

    @Test func defaultTitlesAreRecognised() {
        #expect(Meeting(title: "New meeting").hasDefaultTitle)
        #expect(Meeting(title: "New 1:1").hasDefaultTitle)
        #expect(!Meeting(title: "Weekly sync").hasDefaultTitle)
    }
}
