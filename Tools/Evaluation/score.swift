import Foundation
// Scores a VoiceNote result.json against reference.json (speaker turns):
// word error rate from a full word alignment, and speaker attribution on aligned words.
// Usage: score <reference.json> <result.json>

struct RefTurn: Decodable { let speaker: String; let text: String }
struct Speaker: Decodable { let id: String; let name: String }
struct Utterance: Decodable { let speakerID: String; let text: String }
struct Meeting: Decodable { let speakers: [Speaker]; let utterances: [Utterance] }

let fillers: Set<String> = ["uh", "um", "er", "ah", "hmm", "mm", "mhm"]
func words(_ text: String) -> [String] {
    text.lowercased()
        .replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "--", with: " ")
        .replacingOccurrences(of: "-", with: " ")
        .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
        .filter { !$0.isEmpty && !fillers.contains($0) }
}

let args = CommandLine.arguments
let refTurns = try JSONDecoder().decode([RefTurn].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let result = try JSONDecoder().decode(Meeting.self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
let names = Dictionary(uniqueKeysWithValues: result.speakers.map { ($0.id, $0.name) })

let ref = refTurns.flatMap { turn in words(turn.text).map { ($0, turn.speaker) } }
let hyp = result.utterances.flatMap { u in words(u.text).map { ($0, names[u.speakerID] ?? "?") } }
let n = ref.count, m = hyp.count

// Edit-distance alignment with a full backtrace (0 = match/sub, 1 = deletion, 2 = insertion).
var trace = [UInt8](repeating: 0, count: (n + 1) * (m + 1))
var previous = [Int32](0...Int32(m)), current = [Int32](repeating: 0, count: m + 1)
for j in 1...m { trace[j] = 2 }
for i in 1...n {
    current[0] = Int32(i)
    trace[i * (m + 1)] = 1
    for j in 1...m {
        let sub = previous[j - 1] + (ref[i - 1].0 == hyp[j - 1].0 ? 0 : 1)
        let del = previous[j] + 1, ins = current[j - 1] + 1
        if sub <= del && sub <= ins { current[j] = sub; trace[i * (m + 1) + j] = 0 }
        else if del <= ins { current[j] = del; trace[i * (m + 1) + j] = 1 }
        else { current[j] = ins; trace[i * (m + 1) + j] = 2 }
    }
    swap(&previous, &current)
}

var (i, j) = (n, m)
var subs = 0, dels = 0, ins = 0, hits = 0
var pairs: [(ref: String, hyp: String)] = [] // speaker labels of aligned words
var deletedBy: [String: Int] = [:]
var stutterDeletions = 0
var deletedWords: [String: Int] = [:]
var substituted: [String: Int] = [:]
while i > 0 || j > 0 {
    let step = trace[i * (m + 1) + j]
    if i > 0 && j > 0 && step == 0 {
        if ref[i - 1].0 == hyp[j - 1].0 { hits += 1 } else { subs += 1; substituted["\(ref[i - 1].0) → \(hyp[j - 1].0)", default: 0] += 1 }
        pairs.append((ref[i - 1].1, hyp[j - 1].1))
        i -= 1; j -= 1
    } else if i > 0 && (j == 0 || step == 1) {
        dels += 1; deletedBy[ref[i - 1].1, default: 0] += 1
        // A stutter: the reference repeats the word right before or after ("of -- of").
        let word = ref[i - 1].0
        if (i >= 2 && ref[i - 2].0 == word) || (i < n && ref[i].0 == word) { stutterDeletions += 1 }
        deletedWords[word, default: 0] += 1
        i -= 1
    } else {
        ins += 1; j -= 1
    }
}

func pct(_ a: Int, _ b: Int) -> String { String(format: "%.1f%%", 100 * Double(a) / Double(max(b, 1))) }
print("Reference \(n) words, transcript \(m) words")
print("WER \(pct(subs + dels + ins, n))  (substitutions \(pct(subs, n)), deletions \(pct(dels, n)), insertions \(pct(ins, n)))")
print("Missed words that were stutters/repeats in the reference: \(stutterDeletions) of \(dels) (\(pct(stutterDeletions, dels)))")
print("Most missed words:", deletedWords.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key)×\($0.value)" }.joined(separator: " "))
print("Most common substitutions:", substituted.sorted { $0.value > $1.value }.prefix(Int(ProcessInfo.processInfo.environment["SCORE_TOP"] ?? "12") ?? 12).map { "\($0.key)×\($0.value)" }.joined(separator: ", "))
let werWithoutStutters = Double(subs + dels - stutterDeletions + ins) / Double(n - stutterDeletions)
print(String(format: "WER if repeated words in the reference are not counted: %.1f%%", werWithoutStutters * 100))
print("Missed words by speaker:", deletedBy.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) \($0.value)" }.joined(separator: ", "))

// Speaker attribution: map each detected speaker to the real person it overlaps most.
var counts: [String: [String: Int]] = [:]
for pair in pairs { counts[pair.hyp, default: [:]][pair.ref, default: 0] += 1 }
let majority = counts.mapValues { $0.max { $0.value < $1.value }!.key }
let correctMany = pairs.filter { majority[$0.hyp] == $0.ref }.count

// Stricter: each real person may be claimed by only one detected speaker (greedy by overlap).
var claimed: Set<String> = [], oneToOne: [String: String] = [:]
for (h, r, _) in counts.flatMap({ h, refs in refs.map { (h, $0.key, $0.value) } }).sorted(by: { $0.2 > $1.2 }) {
    if oneToOne[h] == nil && !claimed.contains(r) { oneToOne[h] = r; claimed.insert(r) }
}
let correctOne = pairs.filter { oneToOne[$0.hyp] == $0.ref }.count
print("Detected \(counts.count) speakers for \(Set(ref.map(\.1)).count) real ones")
print("Speaker attribution (each detected speaker → its best real person): \(pct(correctMany, pairs.count))")
print("Speaker attribution (one detected speaker per real person): \(pct(correctOne, pairs.count))")
print("\nDetected speaker → real person (share of its words):")
for (h, refs) in counts.sorted(by: { $0.value.values.reduce(0, +) > $1.value.values.reduce(0, +) }) {
    let total = refs.values.reduce(0, +)
    let top = refs.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key) \(pct($0.value, total))" }
    print(String(format: "  %-11@ %5d words: ", h, total) + top.joined(separator: ", "))
}
