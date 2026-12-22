import Testing
@testable import QuietGPT

struct KeyboardSampleTests {
    @Test func samplesFollowTheRules() {
        let rules = [RulePreset.noEmoji.rule, RulePreset.noExclamation.rule]

        #expect(KeyboardSample.apply(rules, to: "Hi! Thanks 😊 See you!") == "Hi. Thanks See you.")
        #expect(KeyboardSample.apply([], to: "Hi! 😊") == "Hi! 😊")
        #expect(KeyboardSample.apply(rules, to: "Room 12 #3") == "Room 12 #3")
    }

    @Test func ownStylesHaveNoSample() {
        let own = RewriteStyle(title: "Mine", prompt: "My prompt.")
        var edited = RewriteStyle.builtIn[0]
        edited.prompt = "Something else."

        #expect(KeyboardSample.result(for: own, rules: []) == nil)
        #expect(KeyboardSample.result(for: edited, rules: []) == nil)
        #expect(RewriteStyle.builtIn.allSatisfy { KeyboardSample.result(for: $0, rules: []) != nil })
    }

    @Test func presetsMatchTheirRule() {
        #expect(RulePreset.matching("do not use emoji.") == .noEmoji)
        #expect(RulePreset.matching("Sign as Pep") == nil)
    }
}
