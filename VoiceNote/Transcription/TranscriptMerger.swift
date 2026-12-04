import Foundation

/// Combines the mic and system-audio transcripts into one conversation with speakers.
enum TranscriptMerger {
    /// How far apart (seconds) a mic segment and a system segment can be and still count as the same moment.
    static let bleedTolerance: TimeInterval = 1.5
    /// Share of a mic segment's words that must also appear in the system track for it to count as bleed.
    static let bleedThreshold = 0.6
    /// When the mic is hearing the call, a mic segment that overlaps call speech this much is treated as echo.
    static let echoOverlapThreshold = 0.5
    /// Consecutive lines from the same speaker closer than this (seconds) are shown as one message.
    static let groupingGap: TimeInterval = 1.5
    static let maxGroupedLength = 400

    struct Result {
        var speakers: [Speaker]
        var utterances: [Utterance]
    }

    /// - Call (system track has speech): mic lines are `me`; each voice on the system track becomes
    ///   "Speaker N". Mic lines that echo the call are dropped: by matching words, and, when
    ///   `micHearsCall` (speakers instead of headphones), by talking at the same time as the call.
    /// - In person / lecture (no system speech): the mic's voices become "Speaker N". A single voice
    ///   is `me` when `singleVoiceIsMe` (a voice memo rather than a lecture). Without diarization
    ///   everything is `me`.
    /// - Parameter systemSpeech: When someone on the call was talking (seconds), from diarization.
    static func merge(
        mic: [TranscriptSegment],
        system: [TranscriptSegment],
        systemSpeech: [(Double, Double)] = [],
        micHearsCall: Bool = false,
        singleVoiceIsMe: Bool = true,
        me: Speaker
    ) -> Result {
        var speakers: [Speaker] = []
        var lines: [(segment: TranscriptSegment, speakerID: UUID)] = []

        if system.isEmpty {
            let (voices, labels) = label(mic)
            if voices.count > 1 || (voices.count == 1 && !singleVoiceIsMe) {
                speakers = voices
                lines = Array(zip(mic, labels))
            } else {
                speakers = mic.isEmpty ? [] : [me]
                lines = mic.map { ($0, me.id) }
            }
        } else {
            let callSpeech = systemSpeech.isEmpty ? system.map { ($0.start, $0.end) } : systemSpeech
            let ownSpeech = mic.filter { segment in
                if isBleed(segment, system: system) { return false }
                let overlap = SpeakerMatcher.overlapFraction(of: [(segment.start, segment.end)], with: callSpeech)
                return !(micHearsCall && overlap >= echoOverlapThreshold)
            }
            let (voices, labels) = label(system)
            speakers = (ownSpeech.isEmpty ? [] : [me]) + voices
            lines = ownSpeech.map { ($0, me.id) } + Array(zip(system, labels))
        }

        return Result(speakers: speakers, utterances: group(lines.sorted { $0.segment.start < $1.segment.start }))
    }

    /// Gives each diarized voice a "Speaker N" in order of first appearance. Segments the
    /// diarizer couldn't attribute take the speaker of the line before them (or after, at the start).
    static func label(_ segments: [TranscriptSegment]) -> (speakers: [Speaker], labels: [UUID]) {
        var speakers: [Speaker] = []
        var byCluster: [Int: UUID] = [:]
        var labels: [UUID?] = segments.map { segment in
            guard let cluster = segment.speaker else { return nil }
            if let id = byCluster[cluster] { return id }
            let speaker = Speaker(name: "Speaker \(speakers.count + 1)", colorIndex: speakers.count)
            speakers.append(speaker)
            byCluster[cluster] = speaker.id
            return speaker.id
        }

        if speakers.isEmpty {
            let speaker = Speaker(name: "Speaker 1", colorIndex: 0)
            return (segments.isEmpty ? [] : [speaker], segments.map { _ in speaker.id })
        }
        var previous = labels.first { $0 != nil } ?? nil
        for index in labels.indices {
            if let label = labels[index] { previous = label } else { labels[index] = previous }
        }
        return (speakers, labels.map { $0! })
    }

    static func group(_ lines: [(segment: TranscriptSegment, speakerID: UUID)]) -> [Utterance] {
        var utterances: [Utterance] = []
        for (segment, speaker) in lines {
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
