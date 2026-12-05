import Foundation

enum MeetingTemplate: String, Codable, CaseIterable, Identifiable {
    case meeting, lecture, oneOnOne

    var id: String { rawValue }

    var title: String {
        switch self {
        case .meeting: "Meeting"
        case .lecture: "Lecture"
        case .oneOnOne: "1:1"
        }
    }

    var icon: String {
        switch self {
        case .meeting: "person.3"
        case .lecture: "graduationcap"
        case .oneOnOne: "person.2"
        }
    }
}

enum ProcessingStage: Int, Codable, CaseIterable, Comparable {
    case transcribing, diarizing, summarizing

    var title: String {
        switch self {
        case .transcribing: "Transcribing audio"
        case .diarizing: "Identifying speakers"
        case .summarizing: "Writing summary"
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum MeetingStatus: Codable, Hashable {
    case recording
    case processing(ProcessingStage)
    case ready
    case failed(String)

    var isProcessing: Bool {
        if case .processing = self { return true }
        return false
    }
}

struct Speaker: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var isMe: Bool
    var colorIndex: Int

    init(id: UUID = UUID(), name: String, isMe: Bool = false, colorIndex: Int = 0) {
        self.id = id
        self.name = name
        self.isMe = isMe
        self.colorIndex = colorIndex
    }

    static func me() -> Speaker { Speaker(name: "Me", isMe: true) }

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

struct Utterance: Identifiable, Codable, Hashable {
    let id: UUID
    var speakerID: UUID
    var start: TimeInterval
    var end: TimeInterval
    var text: String
    /// Rough live text shown while recording; replaced by the final pass.
    var isLive: Bool

    init(id: UUID = UUID(), speakerID: UUID, start: TimeInterval, end: TimeInterval, text: String, isLive: Bool = false) {
        self.id = id
        self.speakerID = speakerID
        self.start = start
        self.end = end
        self.text = text
        self.isLive = isLive
    }
}

struct Meeting: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var createdAt: Date
    var duration: TimeInterval
    var template: MeetingTemplate
    var status: MeetingStatus
    var notes: String
    var summary: String
    var speakers: [Speaker]
    var utterances: [Utterance]

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = .now,
        duration: TimeInterval = 0,
        template: MeetingTemplate = .meeting,
        status: MeetingStatus = .ready,
        notes: String = "",
        summary: String = "",
        speakers: [Speaker] = [.me()],
        utterances: [Utterance] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.duration = duration
        self.template = template
        self.status = status
        self.notes = notes
        self.summary = summary
        self.speakers = speakers
        self.utterances = utterances
    }

    func speaker(_ id: UUID) -> Speaker? {
        speakers.first { $0.id == id }
    }

    /// Still called "New meeting" / "New lecture" / "New 1:1", so a generated title may replace it.
    var hasDefaultTitle: Bool {
        MeetingTemplate.allCases.contains { title == "New \($0.title.lowercased())" }
    }

    /// Respells names and terms from the title, notes and speaker names in transcribed text.
    var nameCorrector: NameCorrector {
        let names = speakers
            .filter { !$0.isMe && $0.name != "Others" && $0.name.wholeMatch(of: #/Speaker \d+/#) == nil }
            .map(\.name)
        return NameCorrector(title: hasDefaultTitle ? nil : title, notes: notes, names: names)
    }

    /// First prose line of the summary, for previews.
    var preview: String {
        summary
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("#") }?
            .replacingOccurrences(of: "**", with: "") ?? ""
    }
}
