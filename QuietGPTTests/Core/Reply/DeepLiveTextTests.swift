import Foundation
import os
import Testing
@testable import QuietGPT

struct DeepLiveTextTests {
    private static let long = "Soldiers guarded distant borders while enemies gathered beyond rivers."
    private static let spanish = "Los soldados guardaban las fronteras mientras los enemigos se reunían."

    private func shown(_ run: (DeepLiveText) -> Void) -> [String] {
        let texts = OSAllocatedUnfairLock(initialState: [String]())
        run(DeepLiveText(language: "en") { text in texts.withLock { $0.append(text) } })
        return texts.withLock { $0 }
    }

    @Test func aSecondAttemptDoesNotEraseTheFirst() {
        let texts = shown { live in
            live.begin(attempt: 0)
            live.show(Self.long)
            live.begin(attempt: 1)
            live.show("Generals fought each other for power.")
            live.show(Self.long + " " + Self.long)
        }
        #expect(texts == [Self.long])
    }

    @Test func aWrongLanguageStaysHiddenAndTheNextAttemptShows() {
        let texts = shown { live in
            live.begin(attempt: 0)
            live.show(Self.spanish)
            live.begin(attempt: 1)
            live.show(Self.long)
        }
        #expect(texts == [Self.long])
    }

    @Test func aPausedPassContinuesWhereItStopped() {
        let texts = shown { live in
            live.begin(attempt: 0)
            live.show(Self.long)
            live.show("Soldiers guarded distant borders")
            live.show(Self.long + " Bakers raised prices.")
        }
        #expect(texts == [Self.long, Self.long + " Bakers raised prices."])
    }

    @Test func aShortBriefAnswerIsWrittenAgainWithoutErasing() async throws {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let texts = OSAllocatedUnfairLock(initialState: [String]())
        let research = DeepResearch(search: { _, _ in [] }, read: { _ in [] }, stories: { _, _, _ in DeepStories() }, charts: { _, _, _ in [] })
        let writer = DeepWriter(research: research, now: .now, calendar: Calendar(identifier: .gregorian), pass: { _, progress in
            let index = count.withLock { value in defer { value += 1 }; return value }
            let raw = index == 0 ? Self.long : Self.long + " Farmers left the northern provinces because of war and hunger. Merchants moved their goods along safer roads near the coast."
            for end in stride(from: 5, through: raw.count, by: 5) { progress(String(raw.prefix(end))) }
            progress(raw)
            return raw
        }, onStep: { _ in })
        let final = try await writer.answer(DeepRequest(kind: .topic, question: "Why did Rome fall?", language: "en", searches: false)) { text in texts.withLock { $0.append(text) } }

        let lengths = texts.withLock { $0.map(\.count) }
        #expect(count.withLock { $0 } == 2)
        #expect(!lengths.isEmpty)
        #expect(lengths == lengths.sorted())
        #expect(final.contains("Farmers left"))
    }
}
