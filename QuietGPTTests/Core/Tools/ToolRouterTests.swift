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

    private func names(_ prompt: String) -> Set<String> {
        Set(ToolRouter.tools(for: prompt).map(\.name))
    }

    @Test func picksPhoneToolGroups() {
        #expect(names("What do I have tomorrow?").contains("calendar_list_events"))
        #expect(names("¿Qué tengo el viernes?").contains("calendar_list_events"))
        #expect(names("Am I free on Monday afternoon?").contains("calendar_free_slots"))
        #expect(names("Move my dentist appointment to Tuesday at 10").contains("calendar_move_event"))
        #expect(names("Cancel the padel on Saturday").contains("calendar_delete_event"))
        #expect(names("Remind me to call mum tomorrow at 9").contains("reminders_create"))
        #expect(names("What are my reminders?").contains("reminders_list"))
        #expect(names("Pon una alarma a las 7").contains("alarm_set"))
        #expect(names("Set a timer for 10 minutes").contains("timer_start"))
        #expect(names("What is Marc's phone number?").contains("contacts_find"))
        #expect(names("When is my dentist appointment?").contains("calendar_find_event"))
        #expect(names("Quan tinc pàdel aquesta setmana?").contains("calendar_find_event"))
        #expect(!names("Remind me to call mum tomorrow at 9").contains("alarm_set"))
        #expect(!names("What is 15% of 80?").contains("calendar_list_events"))
    }
}
