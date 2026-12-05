import Foundation

/// Fixes how Whisper spells names and terms the user has written down. Whisper spells an
/// unfamiliar name by its sound ("canon" for Cannon, "Shulman" for Schulman); a transcribed word
/// that sounds the same as a term from the meeting's title, notes or speaker names takes the
/// user's spelling. Only exact sound matches count: looser matching also "fixed" everyday words
/// (Justice → Justices, Council → Counsel) in testing.
///
/// (Giving Whisper the terms as a prompt would be the textbook fix, but WhisperKit 1.1.1 then
/// collapses word timings and repeats passages, so the correction is done afterwards instead.)
struct NameCorrector {
    /// Terms as the user spelled them.
    let terms: [String]
    private let termsBySound: [String: String]

    var isEmpty: Bool { terms.isEmpty }

    /// Terms are the capitalized words of the title and notes (names, places, case names,
    /// acronyms) and the words of the speakers' names. Lowercase note words are left out:
    /// Whisper already spells everyday words correctly.
    init(title: String?, notes: String, names: [String]) {
        var terms: [String] = []
        var seen: Set<String> = []
        let candidates = names.flatMap(Self.words) + Self.words(title ?? "") + Self.words(notes)
        for word in candidates where word.count >= 4 && word.first!.isUppercase && seen.insert(word.lowercased()).inserted {
            terms.append(word)
        }
        self.terms = terms
        // If two terms sound alike, the first one wins.
        termsBySound = Dictionary(terms.map { (Self.soundKey($0), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// `text` with each word that sounds like a term, but is spelled differently, respelled.
    func correct(_ text: String) -> String {
        guard !terms.isEmpty else { return text }
        var result = ""
        var rest = text[...]
        while let match = rest.firstMatch(of: #/\p{L}[\p{L}'’]*/#) {
            result += rest[..<match.range.lowerBound]
            result += replacement(for: String(match.output))
            rest = rest[match.range.upperBound...]
        }
        return result + rest
    }

    private func replacement(for word: String) -> String {
        // Keep a possessive: "canon's" → "Cannon's".
        var stem = word, suffix = ""
        for possessive in ["'s", "’s"] where word.lowercased().hasSuffix(possessive) {
            stem = String(word.dropLast(2))
            suffix = String(word.suffix(2))
        }
        guard stem.count >= 3, let term = termsBySound[Self.soundKey(stem)],
              term.lowercased() != stem.lowercased() else { return word }
        return term + suffix
    }

    /// Words of `text`, without possessives or edge punctuation ("Cannon's" → "Cannon").
    private static func words(_ text: String) -> [String] {
        text.split { !$0.isLetter && $0 != "'" && $0 != "’" }.map { word in
            var word = String(word).trimmingCharacters(in: CharacterSet(charactersIn: "'’"))
            if word.lowercased().hasSuffix("'s") || word.hasSuffix("’s") { word = String(word.dropLast(2)) }
            return word
        }
    }

    /// A rough spelling of how a word sounds, so spellings of the same sound compare equal:
    /// "Cannon" and "canon" → "kanon", "Schulman" and "Shulman" → "shulman", "Dubinsky" and
    /// "Dubinski" → "dubinski". Vowels are kept, so different words rarely collide
    /// ("Harris" ≠ "hers", "Brown" ≠ "brow").
    static func soundKey(_ word: String) -> String {
        var text = word.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for (spelling, sound) in [("x", "ks"), ("sch", "sh"), ("ch", "x"), ("ck", "k"), ("ph", "f"), ("qu", "kw"), ("z", "s")] {
            text = text.replacingOccurrences(of: spelling, with: sound)
        }
        let letters = Array(text)
        var key = ""
        for (index, letter) in letters.enumerated() {
            var sound = letter
            if letter == "c" { sound = index + 1 < letters.count && "eiy".contains(letters[index + 1]) ? "s" : "k" }
            if letter == "y", index > 0 { sound = "i" }
            if key.last == sound { continue } // doubled letters sound like one
            key.append(sound)
        }
        return key
    }
}
