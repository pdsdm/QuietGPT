import Testing
@testable import QuietGPT

struct SearchIntentTests {
    @Test(arguments: [
        "What is the price of bitcoin?",
        "How much does a Nintendo Switch cost?",
        "¿Cuánto cuesta el abono de transporte en Barcelona?",
        "Precio de la luz hoy",
        "Quant val el bitcoin?",
        "What's the euro to dollar exchange rate?",
        "¿A cuánto está el euro hoy?",
        "What's the weather in Girona?",
        "¿Qué tiempo hará mañana en Madrid?",
        "Quin temps farà demà a Vic?",
        "El tiempo hoy en Barcelona y qué ropa me pongo",
        "Weather in Barcelona today and what to wear",
        "Quelle météo à Paris ?",
        "Who won the match yesterday?",
        "¿Quién ganó las elecciones en Francia?",
        "Com va quedar el Barça?",
        "Cuando juega el Madrid",
        "Resultado del Barça ayer",
        "¿Qué pasó ayer en Valencia?",
        "Who is the president of the United States?",
        "¿Quién es el alcalde de Valencia?",
        "Qui és el president de la Generalitat?",
        "Wer ist der Bundeskanzler?",
        "When will GTA 6 come out?",
        "¿Cuándo se estrena la nueva de Dune?",
        "¿A qué hora abre el Corte Inglés hoy?",
        "Opening hours of the Prado museum",
        "What is the latest iPhone model?",
        "¿Cuántos habitantes tiene Japón actualmente?",
        "Search for good hiking routes near Olot",
        "Busca en internet cómo se hace el pan",
        "Googlea la receta de la escalivada",
        "Cerca a internet informació de l'eclipsi",
        "Receta de gazpacho, búscalo en internet",
        "Search the web for how to write a cover letter",
    ])
    func searchesCurrentFacts(_ prompt: String) {
        #expect(SearchIntent.needsSearch(prompt))
    }

    @Test(arguments: [
        "What is the capital of France?",
        "Explain how a mortgage works.",
        "Explain how weather works.",
        "Tell me about the history of Rome.",
        "Who was the first president of the United States?",
        "Who won the Second World War?",
        "¿Vale la pena aprender latín?",
        "How are you today?",
        "¿Qué puedo cocinar hoy?",
        "What's on my calendar today?",
        "¿Cuál es el precio de mi casa?",
        "Search the web for my address",
        "Busca en internet mi número de teléfono",
        "What's the weather like for my trip?",
        "Remind me to check the price of bitcoin tomorrow",
        "Pon una alarma a las 7",
        "Write a poem about the price of oil",
        "Escribe un correo preguntando el precio de la sala",
        "Translate: what is the price of this?",
        "How do I get the current time in Swift?",
        "Convert 100 dollars to euros",
        "How much is 15% of 80?",
        "¿Qué día es hoy?",
        "How many days until Christmas?",
        "A shirt costs 20 euros, how much is the price of three?",
        "Resultado del examen de ayer",
        "Qué pasó ayer con mi jefe en la oficina",
        "Noticias de hoy",
        "Give me the latest news about Spain",
        "Look up who ana@example.com is online",
        "Busca un sinónimo de rápido",
    ])
    func keepsPromptOnThePhone(_ prompt: String) {
        #expect(!SearchIntent.needsSearch(prompt))
    }

    @Test func pastedTextStaysOnThePhone() {
        let pasted = "Search the web. " + String(repeating: "The price of bread went up again this week. ", count: 6)
        #expect(!SearchIntent.needsSearch(pasted))
    }

    @Test(arguments: [
        "I don't have access to live news, so I can't tell you.",
        "I'm unable to browse the internet.",
        "I can't provide real-time updates from New York.",
        "My knowledge stops before this date.",
        "No tengo acceso a noticias en tiempo real.",
        "Lo siento, no puedo navegar por internet.",
        "No tinc accés a informació actualitzada.",
    ])
    func noticesAReplyWithoutAccess(_ reply: String) {
        #expect(SearchIntent.saysNoAccess(reply))
    }

    @Test(arguments: [
        "Paris is the capital of France.",
        "You can't live without water.",
        "I can't tell you which one is best.",
        "No tengo una opinión sobre eso.",
        "An insulator cannot carry current.",
    ])
    func otherRepliesStay(_ reply: String) {
        #expect(!SearchIntent.saysNoAccess(reply))
    }

    @Test func personalQuestionsAreNotSearchedAgain() {
        #expect(SearchIntent.maySearch("What is going on in New York"))
        #expect(!SearchIntent.maySearch("What did my doctor say"))
        #expect(!SearchIntent.maySearch(String(repeating: "a ", count: 150)))
    }
}
