import Foundation

/// Combines the mic and system-audio transcripts into one conversation.
enum TranscriptMerger {
    /// How far apart (seconds) a mic segment and a system segment can be and still count as the same moment.
    static let bleedTolerance: TimeInterval = 1.5
    /// Share of a mic segment's words that must also appear in the system track for it to count as bleed.
    static let bleedThreshold = 0.6
    /// Consecutive lines from the same speaker closer than this (seconds) are shown as one message.
    static let groupingGap: TimeInterval = 1.5
    static let maxGroupedLength = 400

    /// Mic lines become `me`, system lines become `others`. Without headphones the mic also hears
    /// the call, so a mic segment that mostly repeats what the system track said at the same
    /// time is dropped. Consecutive lines by the same speaker are joined.
    static func merge(mic: [TranscriptSegment], system: [TranscriptSegment], me: UUID, others: UUID) -> [Utterance] {
        let ownSpeech = mic.filter { !isBleed($0, system: system) }
        let lines = ownSpeech.map { ($0, me) } + system.map { ($0, others) }
        let sorted = lines.sorted { $0.0.start < $1.0.start }

        var utterances: [Utterance] = []
        for (segment, speaker) in sorted {
            if var last = utterances.last,
               last.speakerID == speaker,
               segment.start - last.end <= groupingGap,
               last.text.count + segment.text.count <= maxGroupedLength {
                last.end = max(last.end, segment.end)
                last.text += " " + segment.text
                utterances[utterances.count - 1] = last
            } else {
                utterances.append(Utterance(speakerID: speaker, start: segment.start, end: segment.end, text: segment.text))
            }
        }
        return utterances
    }

    static func isBleed(_ segment: TranscriptSegment, system: [TranscriptSegment]) -> Bool {
        let micWords = words(segment.text)
        guard !micWords.isEmpty else { return false }

        let nearby = system.filter {
            $0.start <= segment.end + bleedTolerance && $0.end >= segment.start - bleedTolerance
        }
        let systemWords = Set(nearby.flatMap { words($0.text) })
        guard !systemWords.isEmpty else { return false }

        let shared = micWords.filter { word in
            systemWords.contains(word) || systemWords.contains { sameWordForm(word, $0) }
        }.count
        return Double(shared) / Double(micWords.count) >= bleedThreshold
    }

    /// The two tracks are transcribed separately, so the same word can come out in a different
    /// form ("spoke" / "spoken", "kind" / "kinda"). Treat a shared stem of 4+ letters as a match.
    static func sameWordForm(_ a: String, _ b: String) -> Bool {
        let (shorter, longer) = a.count <= b.count ? (a, b) : (b, a)
        return shorter.count >= 4 && longer.hasPrefix(shorter) && longer.count - shorter.count <= 2
    }

    /// Lowercased words with punctuation stripped, so "Friday," matches "friday".
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map(String.init)
    }
}
