import Foundation
import Testing
@testable import QuietGPT

struct EncyclopediaTests {
    @Test(arguments: [
        ("¿Quién fue Cleopatra?", "Cleopatra"), ("¿Qué es un agujero negro?", "agujero negro"), ("¿De qué trata Don Quijote?", "Don Quijote"),
        ("¿Qué significa pienso, luego existo?", "pienso, luego existo"), ("Who was Ada Lovelace?", "Ada Lovelace"), ("Qui va ser Antoni Gaudí?", "Antoni Gaudí"),
    ])
    func readsTheTitleInTheQuestion(question: String, title: String) {
        #expect(Encyclopedia.stated(in: question) == title)
    }

    @Test func rejectsASubjectThatIsNotInTheQuestion() {
        #expect(Encyclopedia.subject("Hueso humano", question: "¿Cuántos huesos tiene el cuerpo humano?") == "Hueso humano")
        #expect(Encyclopedia.subject("100°C", question: "¿A qué temperatura hierve el agua?") == nil)
        #expect(Encyclopedia.subject("María Esquivel", question: "¿Quién escribió Como agua para chocolate?") == nil)
    }

    @Test func findsTheSentenceWithTheCount() {
        let source = DeepSource(title: "Octopoda", url: URL(string: "https://es.wikipedia.org/wiki/Octopoda")!, text: "Los pulpos arrastran sus ocho apéndices. Tienen tres corazones y sangre azul. Viven en el mar.")
        #expect(Encyclopedia.answers(to: "¿Cuántos corazones tiene un pulpo?", in: source) == ["Tienen tres corazones y sangre azul."])
    }

    @Test(arguments: [
        ("ke es la fotosintesis", "que es la fotosíntesis"), ("cuanta jente bive en Colonbia", "cuánta gente vive en Colombia"), ("cuantos avitantes tiene arjentina", "cuantos habitantes tiene Argentina"),
        ("What is the capital of France?", "What is the capital of France?"), ("¿Quién fue Napoleón?", "¿Quién fue Napoleón?"),
    ])
    func correctsTheSpelling(prompt: String, text: String) {
        #expect(WorldBank.corrected(Spelling.corrected(prompt)) == text)
    }

    @Test(arguments: ["¿Quién fue Napoleón?", "¿Qué es un agujero negro?", "¿Por qué hay mareas?", "Resume la Guerra Civil española en pocas palabras"])
    func settledFactsUseTheEncyclopedia(prompt: String) {
        #expect(DeepIntent.request(prompt, history: [], autoSearch: true)?.reference == true)
    }

    @Test(arguments: ["¿Cuál es el animal más rápido del mundo?", "¿Por qué empezó la Primera Guerra Mundial?", "Diferencia entre virus y bacteria", "¿Cómo quito una mancha de vino?", "¿Qué móvil me compro por 300 euros?", "¿Quién ganó el último Mundial de fútbol?"])
    func otherQuestionsUseTheWeb(prompt: String) {
        let request = DeepIntent.request(prompt, history: [], autoSearch: true)
        #expect(request?.searches == true)
        #expect(request?.reference == false)
        #expect(SearchIntent.changesOften(prompt))
    }

    @Test func aShortFollowUpKeepsTheTopic() {
        let history = [ChatTurn(role: .user, text: "¿Quién fue Napoleón?"), ChatTurn(role: .assistant, text: "Un emperador francés.")]
        let request = DeepIntent.request("¿y cómo murió?", history: history, autoSearch: true)
        #expect(request?.question.contains("Napoleón") == true)
        #expect(request?.reference == true)
    }

    @Test func theSecondStoryComesFromTheSources() {
        let answer = "La economía crece.\n\n### Fuentes\n\n1. [Primera noticia](https://a.test/1) · a.test\n2. [Segunda noticia](https://b.test/2) · b.test"
        let history = [ChatTurn(role: .user, text: "Noticias de economía de hoy"), ChatTurn(role: .assistant, text: answer)]
        let request = DeepIntent.request("cuéntame más de la segunda", history: history, autoSearch: true)
        #expect(request?.kind == .news)
        #expect(request?.stories.map(\.url.absoluteString) == ["https://b.test/2"])
    }

    @Test func missingNamesRejectAPage() {
        let water = DeepSource(title: "Agua", url: URL(string: "https://es.wikipedia.org/wiki/Agua")!, text: "El agua hierve a 100 °C. En el Everest hierve antes.")
        #expect(WikipediaSearchTool.misses("¿A qué temperatura hierve el agua en el Everest?", in: [water]))
        #expect(!WikipediaSearchTool.misses("¿A qué temperatura hierve el agua?", in: [water]))
    }

    @Test func barcaIsAClubAndNotABoat() {
        let topics = NewsFeedTool.topics(in: "noticias del Barça")
        #expect(topics == ["fcbarcelona"])
        #expect(NewsFeedTool.matches(NewsFeedTool.Headline(title: "El Barça gana en Vigo", detail: ""), topics: topics))
        #expect(!NewsFeedTool.matches(NewsFeedTool.Headline(title: "Una barca naufraga en Lampedusa", detail: ""), topics: topics))
    }

    @Test func aShortFactKeepsItsFirstLine() {
        #expect(DeepText.outline("**Diego Velázquez**\n\n- **Fecha:** 1656.", keepsLead: true).prose == ["**Diego Velázquez**"])
        #expect(DeepText.outline("**Datos clave**\n\n- **Fecha:** 1656.").prose.isEmpty)
    }

    @Test func largeAmountsAreShort() {
        #expect(DeepSummary.large(3_379_842_729_587, language: "es") == "3,38 billones")
        #expect(DeepSummary.large(3_379_842_729_587, language: "en") == "3.38 trillion")
        #expect(DeepSummary.large(8_142_000_000, language: "es") == "8142 millones" || DeepSummary.large(8_142_000_000, language: "es") == "8.142 millones")
    }
}
