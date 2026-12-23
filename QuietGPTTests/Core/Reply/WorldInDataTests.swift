import Foundation
import Testing
@testable import QuietGPT

struct WorldInDataTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)

    private static func item(_ title: String, _ slug: String, _ entities: [String]) -> String {
        let names = entities.map { "\"\($0)\"" }.joined(separator: ",")
        return "{\"title\":\"\(title)\",\"slug\":\"\(slug)\",\"source\":\"S\",\"availableEntities\":[\(names)],\"availableTabs\":[\"LineChart\"],\"url\":\"https://ourworldindata.org/grapher/\(slug)\"}"
    }

    private func data(topic: String, results: [String], csv: @escaping @Sendable (URL) -> String, asked: String = "0") -> WorldInData {
        WorldInData(fetch: { request in
            let url = request.url!
            let text = url.path() == "/api/search" ? "{\"results\":[\(results.joined(separator: ","))]}" : url.path().hasSuffix(".csv") ? csv(url) : "{}"
            return (Data(text.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, ask: { prompt, _ in
            if prompt.contains("Write the statistic") { return topic }
            if prompt.hasPrefix("Translate") { return prompt.contains("white") ? "Rinoceronte blanco del sur" : "Rinoceronte negro" }
            return asked
        }, now: Self.now)
    }

    @Test func similarChartsAreDrawnTogether() async throws {
        let found = await data(topic: "rhino population", results: [Self.item("Black rhino population", "black-rhinos", ["World"]), Self.item("Southern white rhino population", "southern-white-rhinos", ["World"])]) { url in
            let factor = url.path().contains("white") ? 3 : 1
            return "entity,code,year,a\n" + [2007, 2010, 2012, 2015, 2017, 2021].map { "World,OWID_WRL,\($0),\(5000 * factor)" }.joined(separator: "\n")
        }.chart(for: "numero de rinocerontes en el mundo", language: "es")
        let chart = try #require(found?.chart)
        #expect(chart.contains("Numero de rinocerontes en el mundo, 2007–2021"))
        #expect(chart.contains("\"Rinoceronte blanco del sur\",\"values\":[15000"))
        #expect(chart.contains("Último dato: 2021."))
        #expect(found?.page.url.absoluteString == "https://ourworldindata.org/grapher/southern-white-rhinos")
    }

    @Test func populationStartsIn1900() async throws {
        let found = await data(topic: "x", results: [], csv: { _ in "entity,code,year,a\n" + (1900...2023).map { "Malaysia,MYS,\($0),\($0 * 1000)" }.joined(separator: "\n") }).chart(for: "habitantes en Malasia desde el 1900 hasta hoy", language: "es")
        let chart = try #require(found?.chart)
        #expect(chart.contains("Población: Malasia, 1900–2023"))
        #expect(DeepCharts.table(chart, language: "es")?.contains("| 1900 | 1.900.000 |") == true)
        let text = try #require(DeepSummary.text(chart, language: "es"))
        #expect(text.hasPrefix("**Malasia: 2.023.000 habitantes en 2023.**"))
        #expect(text.contains("- **Desde 1900**: de 1.900.000 a 2.023.000 habitantes (+6 %)."))
    }

    @Test func aWrongTopicGivesNoChart() async {
        let found = await data(topic: "smartphone sales", results: [Self.item("Mobile phone subscriptions", "mobile", ["World"])], csv: { _ in "" }).chart(for: "smartphones vendidos", language: "en")
        #expect(found == nil)
    }

    @Test func theClosestTitleWins() throws {
        let titles = ["Share of new cars sold that are electric", "Share of cars currently in use that are electric", "Electric car stocks", "Number of new electric cars sold"]
        let list = titles.map { WorldInData.Candidate(title: $0, slug: "a", availableEntities: ["World"], availableTabs: ["LineChart"], url: URL(string: "https://ourworldindata.org/grapher/a")!) }
        let wanted = WorldInData.keys("electric car sales")
        let fitting = list.filter { wanted.isSubset(of: WorldInData.keys($0.title)) }
        #expect(WorldInData.best(of: fitting, wanted: wanted, question: "ventas de coches eléctricos en el mundo")?.title == "Number of new electric cars sold")
        #expect(WorldInData.keys("number of rhinos") == WorldInData.keys("Rhino population"))
    }

    @Test(arguments: [("rhinos in the world", "rhinos"), ("olive = olive oil production", "olive oil production"), ("solar energy in Germany", "solar energy"), ("CO2 emissions in aviation", "co2 emissions in aviation")])
    func theTopicHasNoPlace(line: String, topic: String) {
        #expect(WorldInData.subject(line) == topic)
    }

    @Test func tablesAreRead() {
        let table = WorldInData.parse("entity,code,year,a\n\"Korea, South\",KOR,2020,5\nAfrica,,2020,9\n", countriesOnly: true)
        #expect(table?.values["Korea, South"]?[2020] == [5])
        #expect(table?.values["Africa"] == nil)
        #expect(WorldInData.address(URL(string: "https://example.com/grapher/a")!, entities: [], time: nil) == nil)
    }

    @Test(arguments: ["Dame el grafico del numero de rinocerontes en el mundo", "número de turistas en España", "number of cars in the world"])
    func amountsAreNotPhoneNumbers(prompt: String) {
        #expect(!ToolRouter.needsTools(prompt))
    }

    @Test(arguments: ["dame el numero de Juan", "número de Carlos", "dame el número de teléfono de Ana", "what is the number of the dentist"])
    func contactsStillWork(prompt: String) {
        #expect(ToolRouter.needsTools(prompt))
    }

    @Test func theRhinoQuestionIsSpanish() {
        #expect(ReplyEngine.language(of: "Dame el grafico del numero de rinocerontes en el mundo", after: [], likely: ["en", "es"]) == "es")
    }
}
