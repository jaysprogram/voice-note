import SwiftUI

/// Text with every occurrence of a search query marked, for search results.
enum HighlightedText {
    static func attributed(_ text: String, matching query: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard !query.isEmpty else { return attributed }
        var searchStart = text.startIndex
        while let range = text.range(of: query, options: MeetingStore.searchOptions, range: searchStart..<text.endIndex) {
            if let lower = AttributedString.Index(range.lowerBound, within: attributed),
               let upper = AttributedString.Index(range.upperBound, within: attributed) {
                attributed[lower..<upper].backgroundColor = Theme.accent.opacity(0.22)
                attributed[lower..<upper].foregroundColor = Theme.textPrimary
            }
            searchStart = range.upperBound
        }
        return attributed
    }
}
