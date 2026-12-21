import Foundation
import Testing
@testable import QuietGPT

struct LFMPromptTests {
    @Test func rendersTheChatTemplateWithThinkingOff() {
        let history = [ChatTurn(role: .user, text: "Hi"), ChatTurn(role: .assistant, text: "Hello!")]
        let text = LFMPrompt.text(history: history, prompt: "Q2", thinking: false)

        #expect(text.hasPrefix("<|startoftext|><|im_start|>system\nYou are QuietGPT, a private assistant on the user's iPhone."))
        #expect(text.hasSuffix("<|im_end|>\n<|im_start|>user\nHi<|im_end|>\n<|im_start|>assistant\n<think></think>Hello!<|im_end|>\n<|im_start|>user\nQ2<|im_end|>\n<|im_start|>assistant\n<think></think>"))
    }

    @Test func opensTheThinkingBlockWhenThinkingIsOn() {
        #expect(LFMPrompt.text(history: [], prompt: "Q", thinking: true).hasSuffix("<|im_start|>assistant\n<think>"))
    }

    @Test func givesThinkingItsOwnAnswerInstructionsAndPreservesChartData() {
        let direct = LFMPrompt.chatSystem(prompt: "Compare this", thinking: false)
        let detailed = LFMPrompt.chatSystem(prompt: "Compare this", thinking: true)
        #expect(!direct.contains(LFMPrompt.analysisInstructions))
        #expect(detailed.contains(LFMPrompt.analysisInstructions))
        #expect(LFMPrompt.chatSystem(prompt: "Haz un gráfico", thinking: false).contains("```chart"))
        let response = """
        ```chart
        {"type":"bar","title":"LFM3","labels":["A"],"series":[{"name":"QuietGPT","values":[1]}]}
        ```
        """
        #expect(LFMPrompt.clean(response, thinking: false, final: true) == response)
    }

    @Test func nextTurnContinuesTheSameText() {
        let history = [ChatTurn(role: .user, text: "Hi"), ChatTurn(role: .assistant, text: "Hello!")]
        let first = LFMPrompt.text(history: history, prompt: "Q2", thinking: false)
        let continued = first + "A2" + LFMPrompt.next(prompt: "Q3", thinking: false)
        let full = LFMPrompt.text(history: history + [ChatTurn(role: .user, text: "Q2"), ChatTurn(role: .assistant, text: "A2")], prompt: "Q3", thinking: false)

        #expect(continued == full)
    }

    @Test func removesAThinkingLeak() {
        let reply = "The user wants a short answer.</think>Paris is the capital of France."

        #expect(LFMPrompt.clean(reply, thinking: false, final: true) == "Paris is the capital of France.")
    }

    @Test func showsNothingWhileItThinks() {
        #expect(LFMPrompt.clean("Let me plan the steps", thinking: true, final: false) == "")
        #expect(LFMPrompt.clean("Plan.</think>Done.", thinking: true, final: false) == "Done.")
    }

    @Test func removesASignature() {
        #expect(LFMPrompt.clean("See you at six.\n\nQuietGPT", thinking: false, final: true) == "See you at six.")
        #expect(LFMPrompt.clean("See you at six. QuietGPT", thinking: false, final: true) == "See you at six.")
    }

    @Test func removesAClosingOffer() {
        let reply = "Keep one wake time.\n\nDim the lights an hour before bed. Would you like more tips?"

        #expect(LFMPrompt.clean(reply, thinking: false, final: true) == "Keep one wake time.\n\nDim the lights an hour before bed.")
        #expect(LFMPrompt.clean("Bed by ten.\n\n¿Quieres más ideas?", thinking: false, final: true) == "Bed by ten.")
    }

    @Test func keepsARealQuestionAndTheIdentityAnswer() {
        #expect(LFMPrompt.clean("Is it today or tomorrow?", thinking: false, final: true) == "Is it today or tomorrow?")
        #expect(LFMPrompt.clean("I'm QuietGPT, a private assistant that runs on your iPhone.", thinking: false, final: true) == "I'm QuietGPT, a private assistant that runs on your iPhone.")
    }

    @Test func removesTheIdentityLineWhenNotAsked() {
        let reply = "Water boils at 100 °C at sea level.\n\nI'm QuietGPT, a private assistant that runs on your iPhone."

        #expect(LFMPrompt.clean(reply, thinking: false, final: true, prompt: "When does water boil?") == "Water boils at 100 °C at sea level.")
        #expect(LFMPrompt.clean("Soy QuietGPT, una asistente privada que funciona en tu iPhone. El IVA es del 21 %.", thinking: false, final: true, prompt: "¿Cuál es el IVA?") == "El IVA es del 21 %.")
    }

    @Test func keepsTheIdentityLineWhenAsked() {
        let reply = "I'm QuietGPT, a private assistant that runs on your iPhone. I am not ChatGPT."

        #expect(LFMPrompt.clean(reply, thinking: false, final: true, prompt: "Who are you?") == reply)
    }

    @Test func removesTheTechnology() {
        let reply = "I'm QuietGPT, a private assistant that runs on your iPhone. I'm an LFM, built by Liquid AI. My design uses gated short convolutions."

        #expect(LFMPrompt.clean(reply, thinking: false, final: true, prompt: "What are you?") == "I'm QuietGPT, a private assistant that runs on your iPhone.")
    }

    @Test func removesADashSignature() {
        #expect(LFMPrompt.clean("Thanks for watering my plants!\n\n— QuietGPT", thinking: false, final: true) == "Thanks for watering my plants!")
    }

    @Test func readsTheThoughtWhileItThinks() {
        #expect(LFMPrompt.thought("The user asks about Berlin") == "The user asks about Berlin")
        #expect(LFMPrompt.thought("The wall fell in 1989.</think>It fell in 1989.") == "The wall fell in 1989.")
    }

    @Test func removesPlaceholders() {
        let reply = "Dear [Teacher's Name],\n\nMy son will miss school on Monday.\n\nBest regards,\n[Your Name]"

        #expect(LFMPrompt.clean(reply, thinking: false, final: true) == "Dear,\n\nMy son will miss school on Monday.\n\nBest regards,")
    }

    @Test func removesLoneTopHeading() {
        #expect(LFMPrompt.clean("## Muro de Berlín\n\nCayó en **1989**.", thinking: false, final: true) == "Cayó en **1989**.")
        #expect(LFMPrompt.clean("## Mu", thinking: false, final: false) == "")
        let parts = "## Batería\n- 8 horas\n\n## Memoria\n- 16 GB"
        #expect(LFMPrompt.clean(parts, thinking: false, final: true) == parts)
        let later = "Intro.\n\n## Detalle\nTexto."
        #expect(LFMPrompt.clean(later, thinking: false, final: true) == later)
        let code = "## Script\n```\n# run\n```"
        #expect(LFMPrompt.clean(code, thinking: false, final: true) == "```\n# run\n```")
    }

    @Test func addsTheToolListToTheSystemText() {
        #expect(LFMPrompt.system("Rules.", tools: []) == "Rules.")
        #expect(LFMPrompt.system("Rules.", tools: ["{\"name\": \"a\"}", "{\"name\": \"b\"}"]) == "Rules.\n\n<tools>\n{\"name\": \"a\"}\n{\"name\": \"b\"}\n</tools>")
    }

    @Test func readsToolCallsAfterTheThought() {
        let reply = "Check <tool_call>\n<function=no>\n</function>\n</tool_call></think>Let me look.<tool_call>\n<function=calendar_list_events>\n<parameter=date>\n2026-11-16\n</parameter>\n</function>\n</tool_call>\n\n<tool_call>\n<function=get_current_datetime>\n</function>\n</tool_call>"
        let calls = LFMPrompt.toolCalls(in: reply)

        #expect(calls == [LFMToolCall(name: "calendar_list_events", arguments: ["date": "2026-11-16"]), LFMToolCall(name: "get_current_datetime", arguments: [:])])
        #expect(LFMPrompt.withoutToolCalls(reply) == "Let me look.")
    }

    @Test func toolResultsContinueTheTemplate() {
        let next = LFMPrompt.toolResults(["Monday 2026-11-16", "No event matches."], thinking: true)

        #expect(next == "<|im_end|>\n<|im_start|>tool\n<tool_response>\nMonday 2026-11-16\n</tool_response><|im_end|>\n<|im_start|>tool\n<tool_response>\nNo event matches.\n</tool_response><|im_end|>\n<|im_start|>assistant\n<think>")
    }

    private func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func statesTodayInTheChatSystem() {
        let calendar = utcCalendar()
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
        let text = LFMPrompt.chatSystem(prompt: "Hola", thinking: false, now: now, calendar: calendar)

        #expect(text.contains("Today is Monday 21 December 2026."))
        #expect(text.contains("Never treat an older year as the current year."))
    }

    @Test func addsChartInstructionsWithoutTheChartWord() {
        let text = LFMPrompt.chatSystem(prompt: "Cuántos habitantes tenía París en 2002 vs ahora", thinking: false)

        #expect(text.contains("add one chart block after the text"))
        #expect(text.contains("```chart"))
    }

    @Test func statesTheDateOnceInTheToolSystem() {
        let calendar = utcCalendar()
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
        let text = LFMPrompt.toolSystem(tools: [], now: now, calendar: calendar)

        #expect(text.components(separatedBy: "21 December 2026").count == 2)
        #expect(text.contains("The time now is 12:00."))
    }

    @Test func dropsTheClosingOfferAfterAChart() {
        let reply = "París tiene menos habitantes.\n\n```chart\n{\"type\":\"bar\",\"title\":\"París\",\"labels\":[\"2002\",\"2026\"],\"series\":[{\"name\":\"Habitantes\",\"values\":[2145472,2047602]}]}\n```\n\n¿Te interesa saber la densidad?"
        let clean = LFMPrompt.clean(reply, thinking: false, final: true)
        #expect(clean.hasSuffix("```"))
        #expect(clean.contains("\"values\":[2145472,2047602]"))
    }
}
