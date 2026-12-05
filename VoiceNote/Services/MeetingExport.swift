import Foundation

/// A meeting as a Markdown or plain-text document, and its action items for the clipboard.
enum MeetingExport {
    enum Format: String, CaseIterable, Identifiable {
        case markdown, plainText

        var id: String { rawValue }
        var fileExtension: String { self == .markdown ? "md" : "txt" }
        var title: String { self == .markdown ? "Markdown (.md)" : "Plain Text (.txt)" }
    }

    static func document(_ meeting: Meeting, format: Format) -> String {
        format == .markdown ? markdown(meeting) : plainText(meeting)
    }

    /// Title, date, summary, notes and the transcript with speaker names and times.
    static func markdown(_ meeting: Meeting) -> String {
        var parts = ["# \(meeting.title)", details(meeting)]
        if !meeting.summary.isEmpty { parts.append(meeting.summary.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if !meeting.notes.isEmpty { parts.append("## My notes\n\n\(meeting.notes.trimmingCharacters(in: .whitespacesAndNewlines))") }
        if !meeting.utterances.isEmpty {
            let lines = meeting.utterances.map { utterance in
                "**\(speakerName(utterance, in: meeting))** [\(utterance.start.clockString)]  \n\(utterance.text)"
            }
            parts.append("## Transcript\n\n" + lines.joined(separator: "\n\n"))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// The same content without Markdown: headings become plain lines, tasks become ☐ / ☑.
    static func plainText(_ meeting: Meeting) -> String {
        var parts = [meeting.title, details(meeting)]
        if !meeting.summary.isEmpty { parts.append(stripMarkdown(meeting.summary)) }
        if !meeting.notes.isEmpty { parts.append("MY NOTES\n\n" + stripMarkdown(meeting.notes)) }
        if !meeting.utterances.isEmpty {
            let lines = meeting.utterances.map { "[\($0.start.clockString)] \(speakerName($0, in: meeting)): \($0.text)" }
            parts.append("TRANSCRIPT\n\n" + lines.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// The summary's tasks ("- [ ] Send the deck"), or failing that the bullets under an
    /// "Action items" / "Next steps" heading.
    static func actionItems(in summary: String) -> [String] {
        let lines = summary.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let tasks = lines.compactMap { line in
            line.firstMatch(of: #/^[-*]\s+\[[ xX]\]\s+(.+)$/#).map { String($0.1) }
        }
        if !tasks.isEmpty { return tasks }

        var items: [String] = []
        var inSection = false
        for line in lines {
            if line.hasPrefix("#") {
                let heading = line.drop { $0 == "#" }.lowercased()
                inSection = heading.contains("action") || heading.contains("next step") || heading.contains("to do") || heading.contains("todo")
            } else if inSection, let match = line.firstMatch(of: #/^(?:[-*]|\d+\.)\s+(.+)$/#) {
                items.append(String(match.1))
            }
        }
        return items
    }

    private static func details(_ meeting: Meeting) -> String {
        let date = meeting.createdAt.formatted(date: .long, time: .shortened)
        let speakers = meeting.speakers.count > 1 ? " · " + meeting.speakers.map(\.name).joined(separator: ", ") : ""
        return "\(date) · \(meeting.duration.durationString)\(speakers)"
    }

    private static func speakerName(_ utterance: Utterance, in meeting: Meeting) -> String {
        meeting.speaker(utterance.speakerID)?.name ?? "Unknown"
    }

    static func stripMarkdown(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .map { line in
                var line = line
                    .replacingOccurrences(of: #"^(\s*)[-*]\s+\[ \]\s+"#, with: "$1☐ ", options: .regularExpression)
                    .replacingOccurrences(of: #"^(\s*)[-*]\s+\[[xX]\]\s+"#, with: "$1☑ ", options: .regularExpression)
                    .replacingOccurrences(of: #"^(\s*)[-*]\s+"#, with: "$1• ", options: .regularExpression)
                    .replacingOccurrences(of: #"\*\*(.+?)\*\*|__(.+?)__"#, with: "$1$2", options: .regularExpression)
                    .replacingOccurrences(of: #"(?<![\w*])\*(?!\s)(.+?)\*(?!\w)"#, with: "$1", options: .regularExpression)
                    .replacingOccurrences(of: #"`([^`]+)`"#, with: "$1", options: .regularExpression)
                if let heading = line.firstMatch(of: #/^#{1,6}\s+(.+)$/#) { line = heading.1.uppercased() }
                return line
            }
            .joined(separator: "\n")
    }
}
