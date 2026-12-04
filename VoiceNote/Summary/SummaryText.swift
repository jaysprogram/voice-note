import Foundation

/// Pure text helpers around the summary model's input and output.
enum SummaryText {
    /// Rough token count for English text (about 4 characters per token). Good enough to decide
    /// whether a transcript fits in one pass; it errs on the side of splitting.
    static func estimatedTokens(_ text: String) -> Int {
        (text.count + 3) / 4
    }

    /// Splits a transcript into parts of at most `maxTokens`, breaking only between lines
    /// so no message is cut in half (a single over-long line becomes its own part).
    static func chunks(_ transcript: String, maxTokens: Int) -> [String] {
        var parts: [String] = []
        var current: [Substring] = []
        var currentTokens = 0
        for line in transcript.split(separator: "\n", omittingEmptySubsequences: false) {
            let tokens = estimatedTokens(String(line)) + 1
            if currentTokens + tokens > maxTokens, !current.isEmpty {
                parts.append(current.joined(separator: "\n"))
                current = []
                currentTokens = 0
            }
            current.append(line)
            currentTokens += tokens
        }
        if !current.isEmpty {
            parts.append(current.joined(separator: "\n"))
        }
        return parts
    }

    /// Removes a reasoning block some models emit before the answer, and anything before the
    /// first heading (models sometimes add "Here are the notes:").
    static func cleaned(_ output: String) -> String {
        var text = output.replacingOccurrences(of: #"(?s)<think>.*?(</think>|$)"#, with: "", options: .regularExpression)
        if let firstHeading = text.range(of: #"(?m)^#{1,3} "#, options: .regularExpression) {
            text = String(text[firstHeading.lowerBound...])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits the model's `# Title` line off the summary body.
    static func splitTitle(_ summary: String) -> (title: String?, body: String) {
        let lines = summary.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first, first.hasPrefix("# ") else { return (nil, summary) }
        let title = first.dropFirst(2)
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"*`"))
        let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (title.isEmpty ? nil : title, body)
    }
}
