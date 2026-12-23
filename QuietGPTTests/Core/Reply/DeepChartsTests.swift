import Foundation
import os
import Testing
@testable import QuietGPT

struct DeepChartsTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func plan(_ question: String) -> WorldBank.Plan? {
        WorldBank.plan(for: question, now: Self.now)
    }

    private func chart(_ block: String?) throws -> ChatChart {
        let text = try #require(block)
        let blocks = MarkdownBlocks.parse(text)
        guard blocks.count == 1, case .chart(let chart)? = blocks.first?.kind else { throw URLError(.cannotParseResponse) }
        return chart
    }

    private static func reply(_ values: [String: [Int: Double]], for request: URLRequest) -> (Data, URLResponse) {
        let indicator = request.url?.lastPathComponent ?? ""
        let points = values.flatMap { code, years in
            years.map { #"{"indicator":{"id":"\#(indicator)","value":"x"},"country":{"id":"\#(code)","value":"x"},"date":"\#($0.key)","value":\#($0.value)}"# }
        } + [#"{"indicator":{"id":"\#(indicator)","value":"x"},"country":{"id":"ES","value":"x"},"date":"2026","value":null}"#]
        let json = #"[{"page":1,"total":9},[\#(points.joined(separator: ","))]]"#
        return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    @Test(arguments: [
        ("How has the population of Spain changed?", ["SP.POP.TOTL"], ["ES"]),
        ("¿Cómo ha evolucionado la población de España desde 1990?", ["SP.POP.TOTL"], ["ES"]),
        ("Compara el PIB per cápita de EEUU, México y Francia", ["NY.GDP.PCAP.CD"], ["US", "MX", "FR"]),
        ("Why is inflation so high in Argentina and Turkey?", ["FP.CPI.TOTL.ZG"], ["AR", "TR"]),
        ("Explain unemployment in the UK", ["SL.UEM.TOTL.ZS"], ["GB"]),
        ("Explica el paro juvenil en España e Italia", ["SL.UEM.1524.ZS"], ["ES", "IT"]),
        ("Explain the Spanish GDP", ["NY.GDP.MKTP.CD"], ["ES"]),
        ("Military spending as a share of GDP in Poland and Germany", ["MS.MIL.XPND.GD.ZS"], ["PL", "DE"]),
        ("How has the world population changed?", ["SP.POP.TOTL"], ["1W"]),
        ("CO2 emissions per capita in China vs the US", ["EN.GHG.CO2.PC.CE.AR5"], ["CN", "US"]),
        ("Compare poverty in India and Brazil", ["SI.POV.DDAY"], ["IN", "BR"]),
        ("Explica la economía de España", ["NY.GDP.MKTP.CD"], ["ES"]),
        ("Explain inflation and unemployment in South Korea", ["SL.UEM.TOTL.ZS", "FP.CPI.TOTL.ZG"], ["KR"]),
    ])
    func findsIndicatorsAndCountries(question: String, codes: [String], places: [String]) {
        let plan = plan(question)
        #expect(plan?.indicators.map(\.code) == codes)
        #expect(plan?.places.map(\.code) == places)
    }

    @Test(arguments: [
        "How do black holes form?", "Explain the history of Spain", "What is inflation?", "¿Qué es el PIB?", "Explain the wolf population in Spain",
        "¿Cómo ha cambiado la población de lobos en España?", "¿Cómo ha crecido la población de Barcelona, España?", "Why did inflation explode in Germany in 1923?",
        "How do I claim unemployment benefits in Spain?", "Explain cosmic inflation to us", "Which country in the world has the highest inflation?",
        "Explain the Roman population in Italy", "¿Cómo cobrar el paro en España?", "Explain unemployment among women in France", "Inflation in Mexico City",
        "La población musulmana de Francia", "What did French economists say about inflation?", "Best places to visit in Japan", "Explain unemployment in Andalusia, Spain",
        "What will the population of India be in 2050?", "Tell us how the internet works", "Cómo se usa el gerundio",
    ])
    func givesNoPlanWithoutAClearQuestion(question: String) {
        #expect(plan(question) == nil)
    }

    @Test func readsTheYearsInTheQuestion() {
        #expect(plan("Population of Spain since 1975")?.from == 1975)
        #expect(plan("Inflation in Spain between 1980 and 1995")?.from == 1980)
        #expect(plan("Inflation in Spain between 1980 and 1995")?.to == 1995)
        #expect(plan("History of the population of Spain")?.from == 1960)
        #expect(plan("How has the population of Spain changed?")?.from == 2000)
    }

    @Test func drawsOneCountryOverTime() async throws {
        let sent = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let values = Dictionary(uniqueKeysWithValues: (2000...2025).map { ($0, 40_000_000 + Double($0)) })
        let blocks = await DeepCharts.charts(for: "¿Cómo ha cambiado la población de España?", language: "es", sources: []) { request in
            sent.withLock { $0.append(request) }
            return Self.reply(["ES": values], for: request)
        }
        #expect(blocks.count == 1)
        let chart = try chart(blocks.first)
        #expect(chart.type == .line)
        #expect(chart.title == "Población: España, 2000–2025")
        #expect(chart.labels.first == "2000")
        #expect(chart.series.first?.values.last == 40_002_025)
        #expect(chart.note == "Fuente: Banco Mundial (SP.POP.TOTL). Último dato: 2025.")
        let urls = sent.withLock { $0.compactMap(\.url?.absoluteString) }
        #expect(urls.count == 1)
        #expect(urls.first?.hasPrefix("https://api.worldbank.org/v2/country/ES/indicator/SP.POP.TOTL?format=json&date=2000:") == true)
    }

    @Test func comparesCountries() throws {
        let plan = try #require(plan("Compare unemployment in Spain, Italy and France"))
        let years = Dictionary(uniqueKeysWithValues: (2010...2025).map { ($0, Double($0 - 2000)) })
        let line = try chart(WorldBank.chart(plan.indicators[0], plan: plan, values: ["ES": years, "IT": years.filter { $0.key < 2025 }, "FR": years], language: "en", now: Self.now))
        #expect(line.type == .line)
        #expect(line.labels.last == "2024")
        #expect(line.series.map(\.name) == ["Spain", "Italy", "France"])
        let bar = try chart(WorldBank.chart(plan.indicators[0], plan: plan, values: ["ES": [2024: 11.4], "IT": [2024: 6.5], "FR": [2024: 7.4]], language: "en", now: Self.now))
        #expect(bar.type == .bar)
        #expect(bar.labels == ["Spain", "France", "Italy"])
        #expect(WorldBank.chart(plan.indicators[0], plan: plan, values: ["ES": years, "IT": years], language: "en", now: Self.now) == nil)
    }

    @Test func givesNothingWhenTheServiceFails() async {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let blocks = await DeepCharts.charts(for: "Population of Spain", language: "en", sources: []) { _ in
            calls.withLock { $0 += 1 }
            throw URLError(.timedOut)
        }
        #expect(blocks.isEmpty)
        #expect(calls.withLock { $0 } == 2)
    }

    private func raw(_ text: String, _ question: String, title: String = "Coffee report", language: String = "en") -> [String] {
        DeepCharts.charts(inRaw: text, title: title, host: "example.org", question: question, language: language)
    }

    @Test func drawsATable() throws {
        let text = "## Coffee production by country\n\n| Country | Production (million bags) | Note |\n|---|---|---|\n| Brazil | 66.4 | big |\n| Vietnam | 30.1[1] | mid |\n| Colombia | **12.9** | small |\n| Total | 109.4 | |"
        let chart = try chart(raw(text, "Explain coffee production").first)
        #expect(chart.type == .bar)
        #expect(chart.labels == ["Brazil", "Vietnam", "Colombia"])
        #expect(chart.series.first?.values == [66.4, 30.1, 12.9])
        #expect(chart.unit == "million bags")
        #expect(chart.note == "Source: example.org")
        #expect(raw(text, "Explain how tea ceremonies work").isEmpty)
    }

    @Test func drawsYearsInOrder() throws {
        let text = "## Ventas de coches eléctricos\n\n| Año | Ventas |\n|---|---|\n| 2024 | 1.234 |\n| 2023 | 1.100 |\n| 2022 | 987 |"
        let chart = try chart(raw(text, "¿Cómo han cambiado las ventas de coches eléctricos?", language: "es").first)
        #expect(chart.type == .line)
        #expect(chart.labels == ["2022", "2023", "2024"])
        #expect(chart.series.first?.values == [987, 1100, 1234])
    }

    @Test func drawsListsAndSeries() throws {
        let list = "Coffee production by country:\n- Brazil: 66.4 million bags\n- Vietnam: 30.1 million bags\n- Colombia: 12.9 million bags"
        #expect(try chart(raw(list, "Explain coffee production").first).unit == "million bags")
        let series = "Coffee production in million bags: 2020: 60.1, 2021: 58.2, 2022: 62.6, 2023: 66.4."
        #expect(try chart(raw(series, "Explain coffee production").first).labels == ["2020", "2021", "2022", "2023"])
    }

    @Test func rejectsUnclearTables() {
        let head = "## Coffee production\n\n| Country | Production |\n|---|---|\n"
        #expect(raw(head + "| Brazil | 66 million |\n| Vietnam | 30 thousand |\n| Colombia | 12 million |", "Explain coffee production").isEmpty)
        #expect(raw(head + "| Brazil | 66 |\n| Vietnam | n/a |\n| Colombia | 12 |", "Explain coffee production").isEmpty)
        #expect(raw(head + "| Brazil | 60–66 |\n| Vietnam | 30 |\n| Colombia | 12 |", "Explain coffee production").isEmpty)
        #expect(raw(head + "| Brazil | 66 |\n| Brazil | 30 |\n| Colombia | 12 |", "Explain coffee production").isEmpty)
        #expect(raw(head + "| Brazil | 66 |\n| Vietnam | 30 |\n| Colombia | 12 |", "Explain coffee production in Kenya").isEmpty)
    }

    @Test func keepsLongSeries() throws {
        let labels = (1960...2025).map(String.init)
        #expect(DeepCharts.block(type: "line", title: "Long", unit: nil, labels: labels, series: [("Long", labels.map { Double($0) ?? 0 })], note: nil) != nil)
        #expect(DeepCharts.block(type: "bar", title: "Long", unit: nil, labels: labels, series: [("Long", labels.map { Double($0) ?? 0 })], note: nil) == nil)
    }

    @Test func salariesComeFromEurostat() async throws {
        let data = Data(#"{"value":{"0":27062,"1":29383,"2":32298,"3":33508,"4":35125},"id":["freq","unit","geo","time"],"size":[1,1,1,5],"dimension":{"freq":{"category":{"index":{"A":0}}},"unit":{"category":{"index":{"EUR":0}}},"geo":{"category":{"index":{"ES":0}}},"time":{"category":{"index":{"2017":0,"2021":1,"2023":2,"2024":3,"2025":4}}}}}"#.utf8)
        let charts = await WorldBank.charts(for: "salario medio españa", language: "es", now: Date(timeIntervalSince1970: 1_798_000_000)) { request in
            #expect(request.url?.host() == "ec.europa.eu")
            #expect(request.url?.query()?.contains("geo=ES") == true)
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let chart = try #require(charts.first)
        #expect(chart.contains("35125"))
        #expect(chart.contains("Eurostat (nama_10_fte). Último dato: 2025."))
        #expect(WorldBank.page(for: chart, question: "salario medio españa", language: "es")?.url.absoluteString == "https://ec.europa.eu/eurostat/databrowser/view/nama_10_fte/default/table")
        #expect(WorldBank.plan(for: "salario mínimo en España") == nil)
    }
}
