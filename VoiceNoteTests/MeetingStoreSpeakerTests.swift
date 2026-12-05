import Foundation
import Testing
@testable import VoiceNote

@MainActor
struct MeetingStoreSpeakerTests {
    let me = Speaker.me()
    let reader = Speaker(name: "Library reader", colorIndex: 0)
    let other = Speaker(name: "Speaker 2", colorIndex: 1)

    func store() -> (MeetingStore, Meeting.ID) {
        let meeting = Meeting(
            title: "Test",
            speakers: [me, reader, other],
            utterances: [
                Utterance(speakerID: me.id, start: 0, end: 1, text: "Hi."),
                Utterance(speakerID: reader.id, start: 1, end: 2, text: "Today we plan."),
                Utterance(speakerID: other.id, start: 2, end: 3, text: "and the room."),
            ]
        )
        return (MeetingStore(meetings: [meeting]), meeting.id)
    }

    @Test func choosingSomeoneElseAsMeRenamesTheOldMe() {
        let (store, id) = store()
        store.setIsMe(reader.id, true, in: id)
        let speakers = store.meeting(id)!.speakers
        #expect(speakers.first { $0.id == reader.id }?.isMe == true)
        let oldMe = speakers.first { $0.id == me.id }!
        #expect(!oldMe.isMe)
        #expect(oldMe.name == "Speaker 1")
    }

    @Test func undoingMeKeepsNamesAndSidesConsistent() {
        let (store, id) = store()
        store.setIsMe(reader.id, true, in: id)
        store.setIsMe(reader.id, false, in: id)
        let speakers = store.meeting(id)!.speakers
        #expect(speakers.allSatisfy { !$0.isMe })
        #expect(!speakers.contains { $0.name == "Me" })
        #expect(speakers.first { $0.id == reader.id }?.name == "Library reader")
    }

    @Test func renamingToAnExistingNameMergesTheSpeakers() {
        let (store, id) = store()
        store.renameSpeaker(other.id, to: "library READER", in: id)
        let meeting = store.meeting(id)!
        #expect(!meeting.speakers.contains { $0.id == other.id })
        #expect(meeting.utterances.filter { $0.speakerID == reader.id }.count == 2)
    }

    @Test func renamingToANewNameJustRenames() {
        let (store, id) = store()
        store.renameSpeaker(other.id, to: "Luis", in: id)
        #expect(store.meeting(id)!.speakers.first { $0.id == other.id }?.name == "Luis")
    }
}
