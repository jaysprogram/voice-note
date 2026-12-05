import Foundation
import Observation
import SwiftUI

/// The meeting list the UI observes. Changes are saved to the `MeetingLibrary` shortly
/// after they happen; with no library (demo mode) everything stays in memory.
/// Used from the main thread only.
@Observable
final class MeetingStore {
    var meetings: [Meeting]
    var selectedID: Meeting.ID?
    var searchText = ""

    @ObservationIgnored private let library: MeetingLibrary?
    @ObservationIgnored private var pendingSaves: Set<Meeting.ID> = []

    /// Persistent store backed by `library`.
    init(library: MeetingLibrary) {
        self.library = library
        meetings = library.loadAll().sorted { $0.createdAt > $1.createdAt }
        recoverInterrupted()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flushSaves()
        }
    }

    /// In-memory store with fixed content (demo mode and screenshots).
    init(meetings: [Meeting]) {
        library = nil
        self.meetings = meetings.sorted { $0.createdAt > $1.createdAt }
    }

    var selectedMeeting: Meeting? {
        selectedID.flatMap(meeting)
    }

    func meeting(_ id: Meeting.ID) -> Meeting? {
        meetings.first { $0.id == id }
    }

    /// Where this meeting's audio and metadata live.
    func folder(for id: Meeting.ID) -> URL {
        library?.folder(for: id) ?? URL.temporaryDirectory.appendingPathComponent("VoiceNote-\(id.uuidString)", isDirectory: true)
    }

    func update(_ id: Meeting.ID, _ change: (inout Meeting) -> Void) {
        guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
        change(&meetings[index])
        scheduleSave(id)
    }

    private func scheduleSave(_ id: Meeting.ID) {
        guard library != nil else { return }
        let isFirstPending = pendingSaves.isEmpty
        pendingSaves.insert(id)
        if isFirstPending {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.flushSaves() }
        }
    }

    private func flushSaves() {
        guard let library else { return }
        for id in pendingSaves {
            if let meeting = meeting(id) { library.save(meeting) }
        }
        pendingSaves.removeAll()
    }

    /// A meeting left recording or processing means the app quit mid-way; the audio on disk is intact.
    private func recoverInterrupted() {
        for index in meetings.indices where meetings[index].status == .recording || meetings[index].status.isProcessing {
            meetings[index].status = .failed("VoiceNote closed before this recording finished processing. The audio is saved.")
            library?.save(meetings[index])
        }
        // Early versions saved a "Summary coming soon" placeholder; clear it so a real summary can be written.
        for index in meetings.indices where meetings[index].summary.hasPrefix("## Summary coming soon") {
            meetings[index].summary = ""
            library?.save(meetings[index])
        }
    }

    func binding<Value>(_ id: Meeting.ID, _ keyPath: WritableKeyPath<Meeting, Value>, default value: Value) -> Binding<Value> {
        Binding(
            get: { self.meeting(id)?[keyPath: keyPath] ?? value },
            set: { newValue in self.update(id) { $0[keyPath: keyPath] = newValue } }
        )
    }

    @discardableResult
    func create(template: MeetingTemplate, title: String? = nil) -> Meeting.ID {
        let title = title.flatMap { $0.isEmpty ? nil : $0 } ?? "New \(template.title.lowercased())"
        let meeting = Meeting(title: title, template: template, status: .recording)
        meetings.insert(meeting, at: 0)
        selectedID = meeting.id
        library?.save(meeting)
        return meeting.id
    }

    func delete(_ id: Meeting.ID) {
        meetings.removeAll { $0.id == id }
        pendingSaves.remove(id)
        library?.delete(id)
        if selectedID == id { selectedID = nil }
    }

    /// Renames a speaker. Giving them the name of another speaker in the meeting merges the two:
    /// the speaker model sometimes splits one voice in two, and this is how to put it back.
    func renameSpeaker(_ speakerID: UUID, to name: String, in meetingID: Meeting.ID) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        update(meetingID) { meeting in
            guard let index = meeting.speakers.firstIndex(where: { $0.id == speakerID }) else { return }
            if let other = meeting.speakers.first(where: { $0.id != speakerID && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                for line in meeting.utterances.indices where meeting.utterances[line].speakerID == speakerID {
                    meeting.utterances[line].speakerID = other.id
                }
                meeting.speakers.remove(at: index)
            } else {
                meeting.speakers[index].name = trimmed
            }
        }
    }

    /// Marks which speaker is the person recording; their lines move to the right like your own messages.
    /// Name and side always agree: whoever stops being "Me" gets a numbered name instead.
    func setIsMe(_ speakerID: UUID, _ isMe: Bool, in meetingID: Meeting.ID) {
        update(meetingID) { meeting in
            for index in meeting.speakers.indices {
                let isTarget = meeting.speakers[index].id == speakerID
                guard isTarget || isMe else { continue }
                meeting.speakers[index].isMe = isTarget && isMe
                if !meeting.speakers[index].isMe && meeting.speakers[index].name == "Me" {
                    meeting.speakers[index].name = Self.unusedSpeakerName(in: meeting)
                }
            }
        }
    }

    private static func unusedSpeakerName(in meeting: Meeting) -> String {
        let names = Set(meeting.speakers.map(\.name))
        return (1...).lazy.map { "Speaker \($0)" }.first { !names.contains($0) }!
    }

    struct Section: Identifiable {
        let title: String
        var meetings: [Meeting]
        var id: String { title }
    }

    /// Meetings matching the search, grouped like ChatGPT's sidebar (Today, Yesterday, …).
    var sections: [Section] {
        let query = searchQuery
        let matches = query.isEmpty ? meetings : meetings.filter { meeting in
            Self.contains(meeting.title, query) || Self.contains(meeting.summary, query)
                || Self.contains(meeting.notes, query) || meeting.utterances.contains { Self.contains($0.text, query) }
        }

        var result: [Section] = []
        for meeting in matches {
            let title = Self.sectionTitle(for: meeting.createdAt)
            if let last = result.indices.last, result[last].title == title {
                result[last].meetings.append(meeting)
            } else {
                result.append(Section(title: title, meetings: [meeting]))
            }
        }
        return result
    }

    var searchQuery: String { searchText.trimmingCharacters(in: .whitespaces) }

    /// Where the search matched, when it wasn't the title: a short excerpt around the first
    /// match in the summary, notes or transcript.
    func searchSnippet(for meeting: Meeting) -> String? {
        let query = searchQuery
        guard !query.isEmpty, !Self.contains(meeting.title, query) else { return nil }
        let texts = [meeting.summary, meeting.notes] + meeting.utterances.map(\.text)
        for text in texts {
            guard let range = text.range(of: query, options: Self.searchOptions) else { continue }
            let start = text.index(range.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
            let end = text.index(range.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
            // Flatten Markdown (headings, bullets, emphasis) into one line of plain text.
            let excerpt = text[start..<end]
                .replacingOccurrences(of: #"(?m)^\s*(#+|[-*•]|\d+\.|[-*] \[[ xX]\])\s+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[*_`]+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            return (start > text.startIndex ? "…" : "") + excerpt + (end < text.endIndex ? "…" : "")
        }
        return nil
    }

    static let searchOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    private static func contains(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: searchOptions) != nil
    }

    private static func sectionTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: .now)).day ?? 0
        if days < 7 { return "Previous 7 days" }
        if days < 30 { return "Previous 30 days" }
        return date.formatted(.dateTime.month(.wide).year())
    }
}
