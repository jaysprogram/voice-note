import Foundation

/// Sample meetings so the UI has something to show before recording is wired up.
enum MockData {
    static var meetings: [Meeting] {
        [productSync, lecture, oneOnOne, designCrit]
    }

    private static func ago(days: Int = 0, hours: Double = 0) -> Date {
        Calendar.current.date(byAdding: .day, value: -days, to: .now)!.addingTimeInterval(-hours * 3600)
    }

    private static var productSync: Meeting {
        let me = Speaker.me()
        let alex = Speaker(name: "Alex", colorIndex: 0)
        let jordan = Speaker(name: "Speaker 2", colorIndex: 1)
        return Meeting(
            title: "Weekly Product Sync",
            createdAt: ago(hours: 1.5),
            duration: 42 * 60,
            template: .meeting,
            notes: "onboarding friday?\nalex signup bug\npricing page — next week",
            summary: """
            ## TL;DR
            The team agreed to ship the **v2 onboarding flow on Friday**, as long as Alex fixes the signup bug by Thursday. Pricing page work moves to next sprint.

            ## Key points
            - Onboarding v2 is feature-complete; design sign-off came in Monday.
            - A signup bug affects Google sign-in for about 3% of new users.
            - The pricing page needs legal review before it can go out.

            ## Decisions
            - Ship onboarding v2 on **Friday, Dec 5**.
            - Push the pricing page to next sprint.

            ## Action items
            - [ ] **Alex**: fix the Google sign-in bug (Thu)
            - [ ] **Me**: write the release notes for onboarding v2
            - [x] **Speaker 2**: send final assets to engineering

            ## Open questions
            - Do we feature-flag onboarding v2 for existing users?
            """,
            speakers: [me, alex, jordan],
            utterances: [
                Utterance(speakerID: me.id, start: 1, end: 9, text: "Okay, let's start with onboarding. Where are we on v2?"),
                Utterance(speakerID: alex.id, start: 10, end: 24, text: "It's basically done. I think we can ship it Friday if I get the signup bug sorted. It's only hitting Google sign-in, but it's about three percent of new users."),
                Utterance(speakerID: jordan.id, start: 25, end: 36, text: "Design is ready on my side. I'll send the final assets over to engineering today."),
                Utterance(speakerID: me.id, start: 37, end: 45, text: "Great. Alex, can you have the fix in by Thursday so we have a day of buffer?"),
                Utterance(speakerID: alex.id, start: 46, end: 50, text: "Yeah, Thursday works."),
                Utterance(speakerID: me.id, start: 51, end: 63, text: "And the pricing page: legal still hasn't reviewed it, so let's push that to next sprint. I'll write the release notes for onboarding."),
                Utterance(speakerID: jordan.id, start: 64, end: 72, text: "Should we feature-flag it for existing users, or just new signups?"),
                Utterance(speakerID: me.id, start: 73, end: 79, text: "Good question. Let's take that offline."),
            ]
        )
    }

    private static var lecture: Meeting {
        let me = Speaker.me()
        let prof = Speaker(name: "Professor", colorIndex: 2)
        return Meeting(
            title: "CS 101 · Lecture 12: Recursion",
            createdAt: ago(hours: 5),
            duration: 74 * 60,
            template: .lecture,
            notes: "base case!!\nfactorial example\ncall stack diagram, exam?",
            summary: """
            ## Overview
            An introduction to **recursion**: functions that solve a problem by calling themselves on smaller inputs, and how the call stack makes that work.

            ## Main concepts
            - **Base case**: the input small enough to answer directly. Without one, recursion never stops.
            - **Recursive case**: break the problem into a smaller version of itself.
            - **Call stack**: each call gets its own frame; frames unwind in reverse order.

            ## Examples
            1. `factorial(n) = n * factorial(n - 1)`, with `factorial(0) = 1`
            2. Fibonacci, and why the naive version is exponential

            ## Possible exam questions
            - Trace the call stack for `factorial(4)`.
            - What happens if the base case is missing?
            """,
            speakers: [me, prof],
            utterances: [
                Utterance(speakerID: prof.id, start: 3, end: 20, text: "Today we're talking about recursion. A recursive function is one that calls itself on a smaller version of the same problem."),
                Utterance(speakerID: prof.id, start: 21, end: 40, text: "Every recursive function needs a base case. If you forget it, you'll keep calling forever until the stack overflows. This will be on the exam."),
                Utterance(speakerID: me.id, start: 41, end: 46, text: "Is the base case always zero?"),
                Utterance(speakerID: prof.id, start: 47, end: 60, text: "Not always. It's whatever input is small enough to answer directly. For factorial it's zero, for a list it might be the empty list."),
            ]
        )
    }

    private static var oneOnOne: Meeting {
        let me = Speaker.me()
        let sam = Speaker(name: "Sam", colorIndex: 3)
        return Meeting(
            title: "1:1 with Sam",
            createdAt: ago(days: 1, hours: 2),
            duration: 28 * 60,
            template: .oneOnOne,
            summary: """
            ## TL;DR
            Sam wants to take on more backend work next quarter and asked for feedback on the API design doc.

            ## Action items
            - [ ] **Me**: review Sam's API design doc by Wednesday
            - [ ] **Sam**: draft a growth plan for Q1
            """,
            speakers: [me, sam],
            utterances: [
                Utterance(speakerID: me.id, start: 2, end: 8, text: "How are things going this week?"),
                Utterance(speakerID: sam.id, start: 9, end: 25, text: "Pretty good. I've been thinking I'd like to do more backend work next quarter. Could you look at my API design doc?"),
            ]
        )
    }

    private static var designCrit: Meeting {
        let me = Speaker.me()
        let a = Speaker(name: "Speaker 1", colorIndex: 4)
        return Meeting(
            title: "Design critique: settings page",
            createdAt: ago(days: 3),
            duration: 35 * 60,
            summary: """
            ## TL;DR
            The settings page redesign is close. Group related toggles and cut the number of sections from 9 to 5.
            """,
            speakers: [me, a],
            utterances: [
                Utterance(speakerID: a.id, start: 4, end: 15, text: "I think nine sections is too many. Can we group the notification toggles?"),
            ]
        )
    }
}
