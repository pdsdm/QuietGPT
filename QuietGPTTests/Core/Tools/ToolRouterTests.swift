import Testing
@testable import QuietGPT

struct ToolRouterTests {
    @Test(arguments: [
        "What is 15% of 80?",
        "How many days until Christmas?",
        "What day is next Tuesday?",
        "Convert 10 km to miles",
        "My flight lands at 14:50. What time is that minus 45 minutes?",
        "Split 84.60 euros between 3 people",
        "Remind me to call mum tomorrow at 9",
        "Text Laura that the cinema on Thursday starts at 19:00.",
        "Cancel my dentist appointment today.",
        "¿Qué día es hoy?",
        "Recorda'm demà a les 8 que he de trucar al Pablo.",
        "Pon una alarma a las 7",
    ])
    func routesTasksToTools(_ prompt: String) {
        #expect(ToolRouter.needsTools(prompt))
    }

    @Test(arguments: [
        "Write a message to my landlord saying the heating has been broken for 4 days.",
        "Tell me about the history of Rome.",
        "Make this message more polite: I need the report by Friday at 10:00.",
        "Escríbele un correo a mi jefe: el lunes llego tarde.",
        "What is the capital of France?",
        "Explain how a mortgage works.",
        "Give me a study schedule for exams.",
        "Rewrite this text so it is shorter.",
    ])
    func keepsChatWithoutTools(_ prompt: String) {
        #expect(!ToolRouter.needsTools(prompt))
    }
}
