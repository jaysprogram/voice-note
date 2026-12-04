import Testing
@testable import VoiceNote

struct TranscriberTextTests {
    @Test(arguments: ["*Piggy noises*", "*laughs*", "[Music]", "(applause)", "...", "<|endoftext|>", "*Bangal", "*AHHHHH"])
    func annotationOnlyLinesAreRemoved(_ raw: String) {
        #expect(Transcriber.cleanText(raw) == "")
    }

    @Test func annotationsInsideSpeechAreRemoved() {
        #expect(Transcriber.cleanText("*Piggy noises* But also I wanted the mission to start.") == "But also I wanted the mission to start.")
    }

    @Test func wrappingQuotesAreRemoved() {
        #expect(Transcriber.cleanText("\"I clearly have some talent.\"") == "I clearly have some talent.")
    }

    @Test func quotesInsideALineAreKept() {
        #expect(Transcriber.cleanText("He said \"ship it\" and \"go\"") == "He said \"ship it\" and \"go\"")
    }

    @Test func leadingDialogueDashIsRemoved() {
        #expect(Transcriber.cleanText("- Oh, true, it's my birthday.") == "Oh, true, it's my birthday.")
        #expect(Transcriber.cleanText("well-known co-op") == "well-known co-op")
    }

    @Test func speechIsUnchanged() {
        #expect(Transcriber.cleanText(" Hi. How are you? ") == "Hi. How are you?")
    }
}
