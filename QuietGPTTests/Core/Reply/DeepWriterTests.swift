import Foundation
import os
import Testing
@testable import QuietGPT

struct DeepIntentTests {
    private func turns(_ texts: String...) -> [ChatTurn] {
        texts.enumerated().map { ChatTurn(role: $0.offset % 2 == 0 ? .user : .assistant, text: $0.element) }
    }

    @Test(arguments: [
        "¿Por qué cayó el Imperio romano?", "Explain how black holes form", "Qué es la inflación", "What is quantum computing?",
        "Compara la energía solar y la nuclear", "Investiga a fondo la historia de Barcelona", "Hazme un informe sobre el cambio climático",
        "Per què va caure l'Imperi romà?",
    ])
    func explanationsAreLong(prompt: String) {
        let request = DeepIntent.request(prompt, history: [], autoSearch: true)
        #expect(request?.kind == .topic)
        #expect(request?.searches == true)
    }

    @Test(arguments: [
        "Hola", "Explain black holes in one sentence", "Translate good morning to Spanish",
        "Write an email to my boss", "Who are you?", "Remind me to call mum tomorrow", "Hazme un plan de 3 días en Roma", "¿Quién es el presidente de Francia?",
    ])
    func otherMessagesStayShort(prompt: String) {
        #expect(DeepIntent.request(prompt, history: [], autoSearch: true) == nil)
    }

    @Test(arguments: ["Investiga a fondo la historia de Barcelona", "Hazme un informe sobre el cambio climático", "Write a report about black holes", "hazme un trabajo sobre la guerra civil", "Escribe un artículo largo sobre Roma"])
    func onlyReportsAreExtended(prompt: String) {
        #expect(DeepIntent.request(prompt, history: [], autoSearch: true)?.extended == true)
    }

    @Test(arguments: ["¿Por qué cayó el Imperio romano?", "¿Qué ha pasado con Milei, cómo está la cosa?", "Explain how black holes form", "Dame las noticias de hoy", "Que es lo mas importante que tengo que saber sobre la IA en mi trabajo de albañil", "¿Qué es un documento notarial?", "¿Cómo se hace un informe?", "Explain what a research paper is"])
    func usualQuestionsAreBrief(prompt: String) {
        #expect(DeepIntent.request(prompt, history: [], autoSearch: true)?.extended == false)
    }

    @Test(arguments: [
        ("Dame el grafico de salario medio españa", "salario medio españa"), ("Dame gráficos de salario medio en España", "salario medio en España"),
        ("Dame el grafico del numero de rinocerontes en el mundo", "numero de rinocerontes en el mundo"),
        ("Show me a chart of unemployment in Spain", "unemployment in Spain"), ("Hazme una gráfica de la inflación en Francia", "inflación en Francia"),
    ])
    func chartsStartWithASearch(prompt: String, question: String) {
        let request = DeepIntent.request(prompt, history: [], autoSearch: true)
        #expect(request?.chart == true)
        #expect(request?.question == question)
        #expect(request?.searches == true)
    }

    @Test(arguments: ["¿Cuánto cuesta un iPhone 18 Pro?", "¿Cuál es el salario medio en España?", "How much does a Tesla Model 3 cost?"])
    func figuresAreSearchedAtOnce(prompt: String) {
        let request = DeepIntent.request(prompt, history: [], autoSearch: true)
        #expect(request?.searches == true)
        #expect(request?.extended == false)
    }

    @Test(arguments: [
        ("2026?", "salario medio españa 2026"), ("¿y en 2024?", "salario medio españa 2024"), ("¿Y en Francia?", "salario medio Francia"),
        ("Alemania?", "salario medio Alemania"), ("y las mujeres?", "salario medio españa mujeres"),
    ])
    func shortFollowUpsKeepTheTopic(prompt: String, question: String) {
        let history = turns("Dame el grafico de salario medio españa", "El salario medio es de 35.125 €.")
        let request = DeepIntent.request(prompt, history: history, autoSearch: true)
        #expect(request?.question == question)
        #expect(request?.chart == true)
        #expect(request?.language == "es")
    }

    @Test func aNewCityReplacesTheOldOne() {
        let history = turns("precio medio del alquiler en Barcelona", "1.140 €.")
        #expect(DeepIntent.request("¿y en Madrid?", history: history, autoSearch: true)?.question == "precio medio del alquiler en Madrid")
    }

    @Test func followUpsAddUp() {
        let history = turns("Dame el grafico de salario medio españa", "35.125 €.", "2024?", "33.508 €.")
        #expect(DeepIntent.request("¿y en Italia?", history: history, autoSearch: true)?.question == "salario medio Italia 2024")
        #expect(DeepIntent.contextual("¿y el Madrid?", history: turns("¿Quién ganó el partido del Barça ayer?", "Ganó 2-1.")) == "Quién ganó el partido del Barça ayer Madrid")
    }

    @Test(arguments: ["gracias", "y tú?", "vale", "ok perfecto", "¿y por qué?", "escribe un correo"])
    func otherShortMessagesAreNotFollowUps(prompt: String) {
        #expect(!DeepIntent.isFragment(prompt))
        #expect(DeepIntent.request("2026?", history: [], autoSearch: true) == nil)
        #expect(DeepIntent.request("y más corto", history: turns("Escribe un poema sobre el mar", "El mar."), autoSearch: true) == nil)
    }

    @Test func aMissingYearIsFound() {
        let chart = "```chart\n{\"note\":\"Fuente: Eurostat (nama_10_fte). Último dato: 2025.\"}\n```"
        #expect(WorldBank.missingYear(in: "salario medio españa 2026", chart: chart)?.last == 2025)
        #expect(WorldBank.missingYear(in: "salario medio españa 2024", chart: chart) == nil)
    }

    @Test func ownNumbersAreNotSearched() {
        #expect(DeepIntent.request("Haz un gráfico con ventas de enero 10, febrero 20 y marzo 35", history: [], autoSearch: true) == nil)
        #expect(DeepIntent.request("Write python code for a chart of unemployment", history: [], autoSearch: true) == nil)
    }

    @Test func aChartOfTheEarlierQuestion() {
        let request = DeepIntent.request("hazme un gráfico", history: turns("salario medio en España", "Es de 35.125 €."), autoSearch: true)
        #expect(request?.question == "salario medio en España")
        #expect(request?.chart == true)
    }

    @Test func moreInfoCarriesTheEarlierAnswer() {
        let history = turns("Explain how black holes form", "A star collapses.")
        let request = DeepIntent.request("tell me more", history: history, autoSearch: true)
        #expect(request?.told == "A star collapses.")
        #expect(request?.extended == false)
    }

    @Test(arguments: [
        ("Cuanta gente vive en Malasya? dame grafico desde el 1900 hasta hoy", "Cuánta gente vive en Malasia desde el 1900 hasta hoy"),
        ("¿Cuál es la inflación de España? Hazme un gráfico", "Cuál es la inflación de España"),
        ("población de Francia en un gráfico", "población de Francia"),
        ("dame un gráfico o una tabla de la población de Italia", "población de Italia"),
    ])
    func chartQuestionsKeepTheTopic(prompt: String, question: String) {
        let request = DeepIntent.request(prompt, history: [], autoSearch: true)
        #expect(request?.chart == true)
        #expect(request?.question == question)
    }

    @Test func malaysiaKeepsItsTopicThroughTheChat() {
        var history = turns("Cuanta gente vive en Malasya? dame grafico desde el 1900 hasta hoy", "No he encontrado datos.")
        let second = DeepIntent.request("he dicho habitantes en Malasia pais!", history: history, autoSearch: true)
        #expect(second?.chart == true)
        #expect(second?.question == "habitantes en Malasia país desde el 1900 hasta hoy")
        history += turns("he dicho habitantes en Malasia pais!", "34 millones")
        for prompt in ["y el grafico?", "pero dame grafico o una tabla de esto"] {
            let request = DeepIntent.request(prompt, history: history, autoSearch: true)
            #expect(request?.question == "habitantes en Malasia país desde el 1900 hasta hoy")
            #expect(request?.chart == true)
            history += turns(prompt, "x")
        }
        #expect(DeepIntent.request("dame una tabla de esto", history: history, autoSearch: true)?.table == true)
        #expect(WorldBank.plan(for: "habitantes en Malasia pais desde el 1900 hasta hoy", earliest: 1000)?.from == 1900)
        #expect(WorldBank.plan(for: "Cuanta gente vive en Malasya?")?.places.map(\.code) == ["MY"])
    }

    @Test(arguments: ["precio de la vivienda en Soria", "universidad de Columbia", "vida en Bolonia", "tiempo en Granada"])
    func otherPlacesAreNotChanged(question: String) {
        #expect(WorldBank.corrected(question) == question)
    }

    @Test func numbersFollowTheLanguage() {
        #expect(DeepText.withLocalNumbers("Son 32,447,385 personas, 26,700 en 2020, 34,4 millones y 1.7 %.", language: "es") == "Son 32.447.385 personas, 26.700 en 2020, 34,4 millones y 1,7 %.")
        #expect(DeepText.withLocalNumbers("93,759 millones", language: "es") == "93,759 millones")
        #expect(DeepText.sentences("Hay sequía en EE. UU. y en Europa. Fin.").first?.hasPrefix("Hay sequía en EE. UU.") == true)
    }

    @Test func moreInfoKeepsTheNewsTopic() {
        let history = turns("Give me the news from NYC from last week", "## One\n\nText", "Give me the most recent news from Chicago from yesterday", "**[First story](https://a.com/1)**\n\n**[Second story](https://a.com/2)**")
        let request = DeepIntent.request("pero dame mas info", history: history, autoSearch: true)
        #expect(request?.kind == .news)
        #expect(request?.question == "Give me the most recent news from Chicago from yesterday")
        #expect(DeepIntent.request("Tell me more about the second one", history: history, autoSearch: true)?.question == "Second story")
    }

    @Test func privateQuestionsAreNotSearched() {
        #expect(DeepIntent.request("¿Qué es la depresión y cuáles son los síntomas?", history: [], autoSearch: true)?.searches == false)
        #expect(DeepIntent.request("Why does my back hurt when I run?", history: [], autoSearch: true)?.searches == false)
        #expect(DeepIntent.request("Explain how black holes form", history: [], autoSearch: false)?.searches == false)
    }
}

struct DeepWriterTests {
    private static let filler = "The senate voted again after a long debate about taxes and grain. Farmers left the northern provinces because of war and hunger. Merchants moved their goods along safer roads near the coast. Generals fought each other for power during many bitter winters. Citizens lost trust in the distant court and its officials."

    private func writer(stories: DeepStories = DeepStories(), pass: @escaping DeepWriter.Pass) -> DeepWriter {
        let source = DeepSource(title: "Rome", url: URL(string: "https://example.com/rome")!, text: Self.filler)
        let research = DeepResearch(search: { _, _ in [source] }, read: { urls in urls.map { DeepSource(title: "Page", url: $0, text: Self.filler + " " + Self.bodies.joined(separator: " ")) } }, stories: { _, _, _ in stories }, charts: { _, _, _ in ["```chart\n{}\n```"] })
        return DeepWriter(research: research, now: Date(timeIntervalSince1970: 1_798_000_000), calendar: Calendar(identifier: .gregorian), pass: pass, onStep: { _ in })
    }

    private static let bodies = [
        "Soldiers guarded distant borders while enemies gathered beyond rivers. Emperors borrowed silver from wealthy families every season. Bakers raised prices because harvests failed across Africa. Engineers abandoned aqueducts that nobody could repair anymore. Priests offered comfort when hospitals and granaries closed their doors.",
        "Teachers wrote letters describing empty markets within famous cities. Sailors avoided pirate waters between Sicily and Greece. Architects reused marble columns from forgotten temples. Judges accepted bribes instead of applying written laws. Shepherds occupied fields where vineyards previously produced excellent wine.",
        "Historians still discuss which reason mattered most overall. Archaeologists measure pollen buried under ancient villas today. Climate records show colder decades around several rebellions. Economists compare coin purity between different mints. Students learn these arguments through maps and museum visits.",
    ]

    @Test func writesOnePassForEachSection() async throws {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let writer = writer { work, _ in
            if work.maxTokens == DeepPrompt.outlineTokens { return "1. Military pressure on borders\n2. Economic trouble and taxes\n3. Modern debate among scholars" }
            if work.maxTokens == DeepPrompt.openingTokens { return "Rome fell because war, hunger and weak leaders damaged the state during a long period of bitter conflict." }
            let index = count.withLock { value in defer { value += 1 }; return value }
            return "- " + Self.bodies[index % 3].replacingOccurrences(of: ". ", with: ".\n- ")
        }
        let text = try await writer.answer(DeepRequest(kind: .topic, question: "Why did Rome fall?", language: "en", searches: true, extended: true)) { _ in }

        #expect(DeepIntent.titles(in: text) == ["Military pressure on borders", "Economic trouble and taxes", "Modern debate among scholars"])
        #expect(!text.contains("\n- "))
        #expect(text.contains("```chart"))
        #expect(text.contains("https://example.com/rome"))
    }

    @Test func aBriefAnswerUsesOnePass() async throws {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let writer = writer { _, _ in
            count.withLock { $0 += 1 }
            return Self.bodies[0] + "\n\n- **Taxes:** Farmers left the northern provinces.\n- **Power:** Generals fought each other for power."
        }
        let text = try await writer.answer(DeepRequest(kind: .topic, question: "Why did Rome fall?", language: "en", searches: true)) { _ in }

        #expect(count.withLock { $0 } == 1)
        #expect(text.contains("\n- **Power:** Generals"))
        #expect(!text.contains("## Mil"))
        #expect(text.contains("```chart"))
        #expect(text.contains("https://example.com/rome"))
    }

    @Test func aRequestedChartComesFirst() async throws {
        let writer = writer { _, _ in Self.bodies[0] }
        let text = try await writer.answer(DeepRequest(kind: .topic, question: "Rome", language: "en", searches: true, chart: true)) { _ in }
        #expect(text.hasPrefix("```chart"))
        #expect(text.components(separatedBy: "```chart").count == 2)
    }

    @Test func generalNewsAreAListWithoutWriting() async throws {
        let stories = (1...7).map { DeepStory(title: "Story number \($0)", url: URL(string: "https://example.com/\($0)")!, detail: "Detail \($0) of the story.") }
        let writer = writer(stories: DeepStories(stories: stories)) { _, _ in
            Issue.record("No pass is necessary")
            return ""
        }
        let text = try await writer.answer(DeepRequest(kind: .news, question: "Give me the news", language: "en", searches: true)) { _ in }

        #expect(DeepIntent.titles(in: text) == (1...5).map { "Story number \($0)" })
        #expect(DeepIntent.stories(in: text).count == 5)
    }

    @Test func aSearchLimitGivesAShorterHonestAnswer() async throws {
        let source = DeepSource(title: "Rome", url: URL(string: "https://example.com/rome")!, text: Self.filler + " " + Self.bodies.joined(separator: " "))
        let other = DeepSource(title: "Biography of a singer", url: URL(string: "https://example.org/singer")!, text: Self.filler)
        let research = DeepResearch(search: { query, _ in query.contains(":") ? [other] : [source] }, read: { _ in [] }, stories: { _, _, _ in DeepStories() }, charts: { _, _, _ in [] }, isLimited: { true })
        let prompts = OSAllocatedUnfairLock(initialState: [String]())
        let count = OSAllocatedUnfairLock(initialState: 0)
        let writer = DeepWriter(research: research, now: .now, calendar: Calendar(identifier: .gregorian), pass: { work, _ in
            prompts.withLock { $0.append(work.prompt) }
            if work.maxTokens == DeepPrompt.outlineTokens { return "1. Military pressure on borders\n2. Economic trouble and taxes\n3. Modern debate among scholars" }
            let index = count.withLock { value in defer { value += 1 }; return value }
            return Self.bodies[index % 3]
        }, onStep: { _ in })
        let text = try await writer.answer(DeepRequest(kind: .topic, question: "Why did Rome fall?", language: "en", searches: true, extended: true)) { _ in }

        #expect(text.contains("reached its limit for today"))
        #expect(!text.contains("example.org"))
        #expect(prompts.withLock { $0.contains { $0.contains("Write exactly 3 section titles") } })
    }

    @Test func aPausedPassRunsAgain() async throws {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let story = DeepStory(title: "Senate votes on grain taxes", url: URL(string: "https://example.com/story")!)
        let writer = writer(stories: DeepStories(stories: [story])) { _, _ in
            let index = count.withLock { value in defer { value += 1 }; return value }
            if index == 0 { throw DeepError.paused }
            return Self.bodies[0]
        }
        let text = try await writer.answer(DeepRequest(kind: .news, question: "News", language: "en", searches: true, extended: true)) { _ in }

        #expect(text.contains("Emperors borrowed silver"))
        #expect(DeepIntent.titles(in: text) == ["Senate votes on grain taxes"])
    }

    @Test func guessesWithoutSourcesAreRemoved() {
        #expect(DeepFacts.withoutGuesses("La IA ayuda a medir. La demanda creció un 38 % en un año. En 2026 cambió la ley.") == "La IA ayuda a medir.")
        #expect(DeepFacts.withoutGuesses("Roma cayó en 476.") == "Roma cayó en 476.")
    }

    @Test func theBoldAnswerStays() {
        let (prose, points) = DeepText.outline("**La respuesta. **\n\n- a **b** c\n- dos\n- tres\n- cuatro\n- cinco", limit: 5)
        #expect(prose == ["**La respuesta.**"])
        #expect(points.count == 5)
        #expect(DeepText.outline("- **Planos**: - Generar cortes.").points == ["**Planos**: Generar cortes."])
        #expect(ToolRouter.needsTools("que tengo que hacer hoy"))
    }

    @Test func priceQuestionsPreferAmounts() {
        let text = "The iPhone has a new camera and a better screen than the iPhone from last year.\nPreorders start on Friday and the phone costs from 1.319 € in every store of the country."
        let source = DeepSource(title: "iPhone", url: URL(string: "https://example.com/iphone")!, text: text)
        let found = DeepText.passages(for: "iPhone cost", question: "iPhone cost", in: [source], used: [], limit: 95, prefersAmounts: true)
        #expect(found.text.contains("1.319 €"))
        #expect(!found.text.contains("camera"))
    }

    @Test func repeatedSentencesAndTalkGoAway() {
        var said: [Set<String>] = []
        let text = DeepText.withoutRepeats("The river flooded several villages during autumn storms.\n\nThe river flooded several villages during autumn storms. Then engineers built stronger wooden bridges upstream.", earlier: &said)
        #expect(text == "The river flooded several villages during autumn storms.\n\nThen engineers built stronger wooden bridges upstream.")
        #expect(DeepText.withoutOrphans("They melt fast. Snow fell on hills.", original: "Flakes are 99 % air. They melt fast. Snow fell on hills.") == "Snow fell on hills.")
        #expect(DeepText.withoutOrphans("Snow fell. It melted.", original: "Snow fell. It melted.") == "Snow fell. It melted.")
        #expect(DeepText.withoutTalk("El alquiler es de 23,5 €/m² (cuarto material) en Madrid.") == "El alquiler es de 23,5 €/m² en Madrid.")
        #expect(DeepText.withoutTalk("The material does not say it. Snow fell.") == "Snow fell.")
    }
}
