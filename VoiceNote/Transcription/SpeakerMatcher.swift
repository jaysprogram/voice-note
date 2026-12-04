import Foundation

/// Math for comparing speakers across the mic and system tracks.
enum SpeakerMatcher {
    /// A mic voice this close to a call voice is the call coming through the speakers.
    /// Measured: echo through MacBook speakers ≈ 0.13; distinct people are typically well above 0.5.
    static let echoVoiceDistance: Float = 0.35
    /// ...and it has to be talking mostly while the call is (echo was 93% in testing).
    static let echoOverlap = 0.5

    struct Voice {
        var centroid: [Float]
        var spans: [(Double, Double)]
    }

    /// True when the mic is picking up the call (no headphones): some mic voice sounds like a
    /// call voice and mostly talks while the call does.
    static func micHearsCall(micVoices: [Voice], callVoices: [[Float]], callSpeech: [(Double, Double)]) -> Bool {
        micVoices.contains { voice in
            overlapFraction(of: voice.spans, with: callSpeech) >= echoOverlap
                && callVoices.contains { cosineDistance(voice.centroid, $0) <= echoVoiceDistance }
        }
    }

    /// 0 = same direction (same voice), 1 = unrelated, 2 = opposite.
    static func cosineDistance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        var dot: Float = 0, normA: Float = 0, normB: Float = 0
        for i in a.indices {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }
        guard normA > 0, normB > 0 else { return 1 }
        return 1 - dot / (normA.squareRoot() * normB.squareRoot())
    }

    /// Share of the time covered by `spans` that also falls inside `other` (time ranges in seconds).
    static func overlapFraction(of spans: [(Double, Double)], with other: [(Double, Double)]) -> Double {
        let total = spans.reduce(0) { $0 + max(0, $1.1 - $1.0) }
        guard total > 0 else { return 0 }
        let merged = merge(other)
        var shared = 0.0
        for (start, end) in spans {
            for (otherStart, otherEnd) in merged {
                shared += max(0, min(end, otherEnd) - max(start, otherStart))
            }
        }
        return min(shared / total, 1)
    }

    /// Sorts and joins overlapping ranges so shared time isn't counted twice.
    static func merge(_ spans: [(Double, Double)]) -> [(Double, Double)] {
        var result: [(Double, Double)] = []
        for span in spans.sorted(by: { $0.0 < $1.0 }) {
            if let last = result.last, span.0 <= last.1 {
                result[result.count - 1].1 = max(last.1, span.1)
            } else {
                result.append(span)
            }
        }
        return result
    }
}
