import Testing
@testable import QuietGPT

struct RuleBookTests {
    @Test func oldRulesAreAllOn() {
        let book = RuleBook(active: ["One", "Two"])

        #expect(book.active == ["One", "Two"])
        #expect(book.paused.isEmpty)
    }

    @Test func pausedRuleKeepsItsPlace() {
        var book = RuleBook(active: ["One", "Two", "Three"])

        book.set("Two", on: false)

        #expect(book.active == ["One", "Three"])
        #expect(book.paused == ["Two"])
        #expect(RuleBook(active: book.active, paused: book.paused, order: book.order) == book)

        book.set("Two", on: true)

        #expect(book.active == ["One", "Two", "Three"])
    }

    @Test func orderIgnoresRulesThatAreGone() {
        let book = RuleBook(active: ["Two", "New"], paused: ["One"], order: ["One", "Gone", "Two"])

        #expect(book.order == ["One", "Two", "New"])
        #expect(book.active == ["Two", "New"])
    }

    @Test func activeWinsOverPaused() {
        let book = RuleBook(active: ["One"], paused: ["One"])

        #expect(book.rules == [RuleBook.Rule(text: "One", isOn: true)])
    }

    @Test func newRuleStartsOffWhenTheLimitIsFull() {
        var book = RuleBook(active: (0..<StyleStore.maxRules).map { "Rule \($0)" })

        book.add("Extra")
        book.set("Extra", on: true)

        #expect(book.paused == ["Extra"])
        #expect(book.active.count == StyleStore.maxRules)
    }

    @Test func renameAndRemove() {
        var book = RuleBook(active: ["One"], paused: ["Two"], order: ["One", "Two"])

        book.rename("Two", to: " Second ")
        #expect(book.order == ["One", "Second"])
        #expect(book.paused == ["Second"])

        book.rename("Second", to: "One")
        #expect(book.order == ["One"])

        book.remove("One")
        #expect(book.rules.isEmpty)
    }

    @Test func packCarriesOnlyActiveRules() throws {
        var book = RuleBook(active: ["One", "Two"])
        book.set("Two", on: false)

        let pack = try StylePack.decode(StylePack(name: "Team", rules: book.active, styles: []).encoded())

        #expect(pack.rules == ["One"])
    }

    @Test func packTurnsOnAPausedRule() {
        let book = RuleBook(active: ["One"], paused: ["Two"], order: ["Two", "One"])
        let merged = StylePack(name: "Team", rules: ["Two"], styles: []).merged(styles: [], rules: book.active)

        let after = RuleBook(active: merged.rules, paused: book.paused, order: book.order)

        #expect(after.order == ["Two", "One"])
        #expect(after.paused.isEmpty)
    }
}
