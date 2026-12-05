import Foundation
import os

/// On-disk layout: one folder per meeting under
/// `~/Library/Application Support/VoiceNote/Meetings/<id>/` holding
/// `meeting.json`, `mic.caf` and (when available) `system.caf`.
struct MeetingLibrary {
    let root: URL

    static let standard = MeetingLibrary(
        root: URL.applicationSupportDirectory
            .appendingPathComponent("VoiceNote", isDirectory: true)
            .appendingPathComponent("Meetings", isDirectory: true)
    )

    private static let log = Logger(subsystem: "VoiceNote", category: "MeetingLibrary")

    func folder(for id: Meeting.ID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func loadAll() -> [Meeting] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return folders.compactMap { folder in
            let url = folder.appendingPathComponent("meeting.json")
            guard let data = try? Data(contentsOf: url) else { return nil }
            do {
                return try decoder.decode(Meeting.self, from: data)
            } catch {
                Self.log.error("Skipping unreadable \(url.path): \(error.localizedDescription)")
                return nil
            }
        }
    }

    func save(_ meeting: Meeting) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let folder = folder(for: meeting.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try encoder.encode(meeting).write(to: folder.appendingPathComponent("meeting.json"), options: .atomic)
        } catch {
            Self.log.error("Failed to save meeting \(meeting.id): \(error.localizedDescription)")
        }
    }

    /// Moves the meeting's folder (audio included) to the Trash, so a mistaken delete can be undone in Finder.
    func delete(_ id: Meeting.ID) {
        let folder = folder(for: id)
        if (try? FileManager.default.trashItem(at: folder, resultingItemURL: nil)) == nil {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
