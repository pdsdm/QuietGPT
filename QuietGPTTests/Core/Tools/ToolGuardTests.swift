import Testing
@testable import QuietGPT

struct ToolGuardTests {
    @Test(arguments: [
        "I've set a reminder for tomorrow at 9:00.",
        "I have sent the message to Laura.",
        "Your alarm is set for 7:00.",
        "Listo, he puesto una alarma a las 7.",
        "He enviat el missatge a la Marta.",
        "The meeting has been moved to Thursday.",
    ])
    func findsClaimedActions(_ reply: String) {
        #expect(ToolGuard.claimsAction(reply))
        #expect(ToolGuard.checked(reply, acted: false) == ToolGuard.honest)
        #expect(ToolGuard.checked(reply, acted: true) == reply)
    }

    @Test(arguments: [
        "Tomorrow is Saturday 2026-11-14.",
        "15% of 80 is 12.",
        "I can't set reminders yet, but tomorrow is Saturday.",
        "10 km is 6.21 miles.",
        "You can set an alarm in the Clock app.",
    ])
    func keepsHonestReplies(_ reply: String) {
        #expect(!ToolGuard.claimsAction(reply))
    }

    @Test func cutsTheStreamBeforeAToolCall() {
        #expect(LFMPrompt.beforeToolCall("Let me check.<tool_call>\n<function=date_resolve>") == "Let me check.")
        #expect(LFMPrompt.beforeToolCall("Let me check.<tool_") == "Let me check.")
        #expect(LFMPrompt.beforeToolCall("2 < 3 and 4 > 1") == "2 < 3 and 4 > 1")
    }

    @Test func toolSystemListsTools() {
        let text = LFMPrompt.toolSystem(tools: HelperTools.all, now: .now, calendar: .current)
        #expect(text.hasPrefix(LFMPrompt.instructions))
        #expect(text.contains("<tools>\n{\"name\": \"date_resolve\""))
        #expect(text.hasSuffix("\n</tools>"))
    }
}
