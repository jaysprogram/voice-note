import Foundation

/// Instructions and inputs for the summary model.
enum Prompts {
    static func system(for template: MeetingTemplate) -> String {
        """
        You turn transcripts into clear, accurate notes. \(sections(for: template))

        Rules:
        - Start with one title line: `# <title>`, at most 6 words, specific to this conversation.
        - Use only what is in the transcript and the user's notes. Never invent names, numbers, dates or decisions.
        - Keep certainty and tense as spoken: something someone will do is a plan, not a result. Never write that something is done, confirmed, booked or approved unless the transcript says so.
        - The person who recorded this is "Me". Keep speaker names exactly as written in the transcript.
        - Write tight bullets, not paragraphs. Bold the few words that matter most in a bullet.
        - If the user wrote notes, treat them as the outline of what matters: cover every note, adding detail from the transcript.
        - If a section has nothing to report, write "None." under it.
        - Write in the same language as the transcript.
        """
    }

    private static func sections(for template: MeetingTemplate) -> String {
        switch template {
        case .meeting:
            """
            Write meeting notes in Markdown with exactly these sections:
            ## TL;DR
            2–3 sentences: what this meeting was about and the outcome.
            ## Key points
            ## Decisions
            Only what the group settled or agreed on. Tasks someone will do belong in Action items, not here.
            ## Action items
            Each as `- [ ] **Owner**: task (due date if one was mentioned)`.
            ## Open questions
            """
        case .oneOnOne:
            """
            Write notes for a 1:1 conversation in Markdown with exactly these sections:
            ## TL;DR
            2–3 sentences.
            ## Discussed
            ## Feedback
            ## Action items
            Each as `- [ ] **Owner**: task (due date if one was mentioned)`.
            ## Follow up next time
            """
        case .lecture:
            """
            Write study notes for a lecture in Markdown with exactly these sections:
            ## Overview
            2–3 sentences on what the lecture covered.
            ## Main concepts
            Each as `- **Term**: explanation in plain words`.
            ## Examples
            ## To review
            ## Possible exam questions
            """
        }
    }

    /// The transcript as the model sees it: `[mm:ss] Speaker: text`, one line per message.
    static func transcript(_ meeting: Meeting) -> String {
        meeting.utterances.map { utterance in
            let name = meeting.speaker(utterance.speakerID)?.name ?? "Unknown"
            return "[\(utterance.start.clockString)] \(name): \(utterance.text)"
        }
        .joined(separator: "\n")
    }

    static func summaryRequest(transcript: String, notes: String) -> String {
        var request = ""
        let notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            request += "My notes:\n\(notes)\n\n"
        }
        request += "Transcript:\n\(transcript)"
        return request
    }

    // MARK: Long recordings (summarized in parts, then combined)

    static let partSystem = """
        You take notes on one part of a longer transcript. Write terse Markdown bullets covering \
        every topic, decision, action item (with owner and due date), number and open question in \
        this part. Use only what is in the transcript. Keep speaker names exactly as written. \
        The person who recorded this is "Me". No title, no introduction.
        """

    static func partRequest(_ part: String, index: Int, of count: Int) -> String {
        "Part \(index + 1) of \(count) of the transcript:\n\(part)"
    }

    static func combineRequest(partNotes: [String], notes: String) -> String {
        let parts = partNotes.enumerated()
            .map { "### Part \($0.offset + 1)\n\($0.element)" }
            .joined(separator: "\n\n")
        return summaryRequest(
            transcript: "(Too long to include in full. Notes taken on each part, in order:)\n\n\(parts)",
            notes: notes
        )
    }
}
