import Foundation
import Testing
@testable import QuietGPT

struct DeepFactsTests {
    private func facts(_ material: String, strict: Bool = true) -> DeepFacts {
        DeepFacts(material: material, strict: strict, now: Date(timeIntervalSince1970: 1_798_000_000), calendar: Calendar(identifier: .gregorian))
    }

    private static let crash = "Un peatón murió temprano el domingo por la mañana después de ser atropellado por un vehículo en la autopista Interestatal 57 en dirección sur cerca de la calle 111 en el extremo sur de Chicago. La víctima fue transportada a un hospital. La policía cerró varios carriles de la carretera durante varias horas para investigar el accidente antes de reabrirlos alrededor de las 7 a.m., aunque se desconoce la causa."
    private static let charges = "Así lo informó la oficina de la fiscal estatal del Condado de Cook, Eileen O’Neill Burke, que anunció la noticia el viernes por la mañana. Funcionarios electos han presionado a O’Neill Burke para que presente cargos penales contra los agentes. La Policía de Chicago también investiga el tiroteo contra Marimar Martínez. Villegas González recibió un disparo a corta distancia. Alex Pretti murió en Minneapolis."

    @Test(arguments: [
        "Testigos cercanos describieron cómo el vehículo entró en la carretera sin detenerse y golpeó al transeúnte, causando lesiones graves antes de morir.",
        "La familia del fallecido expresó su dolor y pidió una investigación exhaustiva para evitar que otros sufran el mismo destino.",
        "Se cree que el accidente pudo deberse a una falla en la señalización o a un error de conducción por parte del motorista.",
    ])
    func inventedDetailsGoAway(sentence: String) {
        #expect(facts(Self.crash).checked(sentence).isEmpty)
    }

    @Test func supportedSentencesStay() {
        let text = "La policía cerró varios carriles de la carretera durante varias horas para investigar el accidente, aunque se desconoce la causa."
        #expect(facts(Self.crash).checked(text) == text)
    }

    @Test func aNameIsNotAccusedWithoutASource() {
        #expect(facts(Self.charges, strict: false).checked("El agente de inmigración O’Neill Burke disparó a él mismo mientras intentaba escapar.").isEmpty)
        let shot = "Villegas González recibió un disparo a corta distancia."
        #expect(facts(Self.charges, strict: false).checked(shot) == shot)
        let guilty = "Eric Ulrich was found guilty of two counts of bribery."
        #expect(facts("Former commissioner Eric Ulrich was found guilty on Tuesday of two counts of bribery.").checked(guilty) == guilty)
    }

    @Test func aVictimIsNotTheConvict() {
        let source = "Leopoldo Luque, el neurocirujano que trataba a Maradona, fue condenado este martes a diez años de prisión. Agustina Cosachov recibió una condena de nueve años. La muerte de Diego Maradona ocurrió en 2020."
        #expect(facts(source, strict: false).checked("Las penas para Maradona son las más altas: diez años de cárcel.").isEmpty)
        let right = "Leopoldo Luque fue condenado a diez años de prisión."
        #expect(facts(source, strict: false).checked(right) == right)
        #expect(facts(source, strict: false).checked("A partir de ahora.").isEmpty)
    }

    @Test func aVictimDoesNotConfess() {
        let source = "Police are looking for a man who met Joanne Young. She was drugged and raped by her then husband, Philip Young, 50, a former Conservative local councillor. Philip Young admitted 56 sexual offences, 48 of them against his former wife. The BBC spoke to Joanne on Tuesday."
        #expect(facts(source).checked("Joanne, a former Conservative local councillor, admitted 56 sexual offences, 48 against her former husband.").isEmpty)
        let right = "Philip Young admitted 56 sexual offences, most of them against his former wife."
        #expect(facts(source).checked(right) == right)
    }

    @Test func unknownNamesGoAwayInNews() {
        #expect(facts(Self.crash).checked("La policía de Chicago dijo que Rolando Vasquez vio el accidente en la carretera.").isEmpty)
    }

    @Test func wrongWeekdaysAreRepaired() {
        #expect(facts("A fire broke out on Sunday.", strict: false).checked("On Tuesday, December 21, 2026, a fire broke out.") == "On December 21, 2026, a fire broke out.")
        #expect(facts("The pipe burst Friday.", strict: false).checked("On Friday, December 20, the pipe burst.") == "On Friday, the pipe burst.")
        #expect(facts("Un choque.", strict: false).checked("En la madrugada del domingo 22 de diciembre de 2026 hubo un choque.") == "En la madrugada del 22 de diciembre de 2026 hubo un choque.")
        #expect(facts("A vote.", strict: false).checked("On Monday, December 21, 2026, the council voted.") == "On Monday, December 21, 2026, the council voted.")
    }

    @Test func websitesFiguresAndSummariesGoAway() {
        #expect(DeepText.withoutTalk("En epe.es se destaca que los precios suben más que los salarios. El Gráfico 12 muestra otra cosa.") == "Los precios suben más que los salarios.")
        #expect(DeepText.withoutTalk("Según el estudio de apce.es, esta falta de suelo frena la vivienda. En resumen, falta suelo.") == "Esta falta de suelo frena la vivienda.")
        let plain = "Según el Banco de España, comprar una vivienda exige 7,78 años de ingresos. The price of tables rose."
        #expect(DeepText.withoutTalk(plain) == plain)
    }

    @Test func tablesOfAPageStayForTheCharts() {
        let page = "# Precio de la vivienda en España\nURL: https://example.com/a\n\nEl precio de la vivienda sube cada año en casi todas las provincias del país, y los salarios suben menos que los precios en ese mismo tiempo.\n\n| Año | Precio |\n|---|---|\n| 2021 | 1650 |\n| 2022 | 1740 |\n| 2023 | 1820 |\n| 2024 | 2050 |"
        let source = DeepText.sources(in: page).first
        #expect(source?.tables.contains("| 2024 | 2050 |") == true)
        #expect(source?.text.contains("2050") == false)
    }

    @Test func aChartGivesItsFactsToTheText() {
        let block = DeepCharts.block(type: "line", title: "Población de España", unit: nil, labels: ["1960", "1990", "2025"], series: [("España", [30_455_000, 38_867_322, 49_359_198])], note: nil)
        let facts = DeepCharts.facts(in: [block ?? ""])
        #expect(facts.contains("1960: 30455000"))
        #expect(facts.contains("2025: 49359198"))
        #expect(facts.contains("higher at the end"))
        #expect(SourceCheck(sources: facts, question: "").supports("La población llegó a 49,4 millones en 2025."))
    }

    @Test func thinMaterialAsksForAShortText() {
        #expect(DeepPrompt.storySize(Self.crash).words.contains("one short paragraph"))
        #expect(DeepPrompt.storySize(String(repeating: "a", count: 3000)).words.contains("four paragraphs"))
    }
}
