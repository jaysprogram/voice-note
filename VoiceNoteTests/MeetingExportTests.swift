import Foundation
import Testing
@testable import VoiceNote

struct MeetingExportTests {
    let summary = """
    ## TL;DR
    We ship **Friday**.

    ## Action items
    - [ ] Alex — fix the signup bug
    - [x] Me — write release notes
    """

    @Test func tasksAreActionItems() {
        #expect(MeetingExport.actionItems(in: summary) == ["Alex — fix the signup bug", "Me — write release notes"])
    }

    @Test func bulletsUnderAnActionHeadingAreActionItems() {
        let summary = "## Decisions\n- Ship it\n\n## Next steps\n- Book the room\n1. Email Sam\n\n## Open questions\n- Budget?"
        #expect(MeetingExport.actionItems(in: summary) == ["Book the room", "Email Sam"])
    }

    @Test func noActionItems() {
        #expect(MeetingExport.actionItems(in: "## Overview\nRecursion.").isEmpty)
    }

    @Test func plainTextDropsMarkdown() {
        #expect(MeetingExport.stripMarkdown(summary) == "TL;DR\nWe ship Friday.\n\nACTION ITEMS\n☐ Alex — fix the signup bug\n☑ Me — write release notes")
        #expect(MeetingExport.stripMarkdown("- *Base case*: use `n == 0`") == "• Base case: use n == 0")
    }

    @Test func markdownHasSummaryNotesAndTranscript() {
        let me = Speaker.me(), sam = Speaker(name: "Sam", colorIndex: 0)
        let meeting = Meeting(
            title: "1:1 with Sam",
            duration: 90,
            notes: "- promo?",
            summary: summary,
            speakers: [me, sam],
            utterances: [Utterance(speakerID: sam.id, start: 65, end: 70, text: "Let's talk promo.")]
        )
        let markdown = MeetingExport.markdown(meeting)
        #expect(markdown.hasPrefix("# 1:1 with Sam\n\n"))
        #expect(markdown.contains("\n\n## Action items\n- [ ] Alex"))
        #expect(markdown.contains("## My notes\n\n- promo?"))
        #expect(markdown.contains("## Transcript\n\n**Sam** [1:05]  \nLet's talk promo."))
        #expect(MeetingExport.plainText(meeting).contains("TRANSCRIPT\n\n[1:05] Sam: Let's talk promo."))
    }
}
