import Foundation
import Testing
@testable import QuietGPT

struct MarkdownBlocksTests {
    @Test func splitsParagraphsOnBlankLines() {
        let blocks = MarkdownBlocks.parse("First line\nsame paragraph\n\nSecond")
        #expect(blocks.map(\.kind) == [.paragraph, .paragraph])
        #expect(blocks.map(\.text) == ["First line\nsame paragraph", "Second"])
    }

    @Test func readsListsAndHeadings() {
        let blocks = MarkdownBlocks.parse("# Title\n- one\n* two\n3. three")
        #expect(blocks.map(\.kind) == [.heading(1), .bullet, .bullet, .numbered("3")])
        #expect(blocks.map(\.text) == ["Title", "one", "two", "three"])
    }

    @Test func readsFencedCode() {
        let blocks = MarkdownBlocks.parse("Look:\n```swift\nlet a = 1\nprint(a)\n```\nDone")
        #expect(blocks.map(\.kind) == [.paragraph, .code(language: "swift"), .paragraph])
        #expect(blocks[1].text == "let a = 1\nprint(a)")
    }

    @Test func keepsOpenCodeWhileStreaming() {
        let blocks = MarkdownBlocks.parse("```\nlet a")
        #expect(blocks.map(\.kind) == [.code(language: "")])
        #expect(blocks.first?.text == "let a")
    }

    @Test func rendersACompleteChartAndWaitsForItsClosingFence() throws {
        let partial = """
        ```chart
        {"type":"line","title":"Visits","labels":["Jan","Feb","Mar"],"series":[{"name":"Blog","values":[120,155,210]}]}
        """
        #expect(MarkdownBlocks.parse(partial, streaming: true).isEmpty)
        let chart = try #require(MarkdownBlocks.parse(partial + "\n```", streaming: true).first)
        guard case .chart(let data) = chart.kind else {
            Issue.record("Expected a chart")
            return
        }
        #expect(data.series.first?.values == [120, 155, 210])
        #expect(!chart.streamsAsText)
    }

    @Test func invalidChartRemainsReadableAsCode() {
        let blocks = MarkdownBlocks.parse("```chart\n{\"type\":\"bar\"}\n```")
        #expect(blocks.first?.kind == .code(language: "chart"))
    }

    @Test func tracksBlockStartOffsets() {
        let source = "Hello\n\n- item"
        let blocks = MarkdownBlocks.parse(source)
        #expect(blocks.map(\.start) == [0, 7])
        let item = source.index(source.startIndex, offsetBy: blocks[1].start)
        #expect(source[item...] == "- item")
    }

    @Test func readsHeadingLevelsRulesQuotesAndTables() {
        let blocks = MarkdownBlocks.parse("## Plan\n---\n> Note one\n> note two\n| A | B |\n|---|---|\n| 1 | 2 |\n#hashtag")
        #expect(blocks.map(\.kind) == [.heading(2), .rule, .quote, .table, .paragraph])
        #expect(blocks[2].text == "Note one\nnote two")
        #expect(MarkdownBlocks.cells("| 1 | 2 |") == ["1", "2"])
        #expect(MarkdownBlocks.isDivider("|---|:--:|"))
    }

    @Test func ignoresNumbersWithoutSpace() {
        let blocks = MarkdownBlocks.parse("3.14 is pi")
        #expect(blocks.map(\.kind) == [.paragraph])
    }

    @Test func parsesPieChart() throws {
        let chart = try #require(ChatChart.parse(#"{"type":"pie","title":"Mix","labels":["A","B","C"],"series":[{"name":"Share","values":[50,30,20]}]}"#))
        #expect(chart.type == .pie)
        #expect(chart.series == [ChatChart.Series(name: "Share", values: [50, 30, 20])])
    }

    @Test func rejectsPieWithTwoSeriesOrNegativeValues() {
        let twoSeries = #"{"type":"pie","title":"Mix","labels":["A","B"],"series":[{"name":"x","values":[1,2]},{"name":"y","values":[1,2]}]}"#
        let negative = #"{"type":"pie","title":"Mix","labels":["A","B"],"series":[{"name":"x","values":[-1,2]}]}"#
        #expect(ChatChart.parse(twoSeries) == nil)
        #expect(ChatChart.parse(negative) == nil)
    }

    @Test func acceptsCapitalizedTypeAndColumnAndAreaAliases() throws {
        let bar = try #require(ChatChart.parse(#"{"type":"Bar","title":"Users","labels":["2024","2025"],"series":[{"name":"Users","values":[1,2]}]}"#))
        let column = try #require(ChatChart.parse(#"{"type":"column","title":"Users","labels":["2024","2025"],"series":[{"name":"Users","values":[1,2]}]}"#))
        let area = try #require(ChatChart.parse(#"{"type":"area","title":"Users","labels":["2024","2025"],"series":[{"name":"Users","values":[1,2]}]}"#))
        #expect(bar.type == .bar)
        #expect(column.type == .bar)
        #expect(area.type == .line)
    }

    @Test func convertsNumericStringsInValues() throws {
        let chart = try #require(ChatChart.parse(#"{"type":"bar","title":"Users","labels":["2024","2025","2026"],"series":[{"name":"Users","values":["2,1","2.5","2 165 423"]}]}"#))
        #expect(chart.series.first?.values == [2.1, 2.5, 2_165_423])
    }

    @Test func rejectsUnreadableNumericStrings() {
        let text = #"{"type":"bar","title":"Users","labels":["2024","2025"],"series":[{"name":"Users","values":["many",2]}]}"#
        #expect(ChatChart.parse(text) == nil)
    }

    @Test func acceptsTopLevelValuesWithoutSeries() throws {
        let chart = try #require(ChatChart.parse(#"{"type":"line","title":"Visits","labels":["Jan","Feb"],"values":[120,"155"]}"#))
        #expect(chart.type == .line)
        #expect(chart.series == [ChatChart.Series(name: "Visits", values: [120, 155])])
    }

    @Test func usesTitleAsNameWhenSingleSeriesHasNoName() throws {
        let chart = try #require(ChatChart.parse(#"{"type":"bar","title":"Users","labels":["2024","2025"],"series":[{"values":[1,2]}]}"#))
        #expect(chart.series.map(\.name) == ["Users"])
    }

    @Test func drawsAChartFromANumericTable() {
        let answer = "Texto\n\n| Año | Habitantes |\n|---|---|\n| 2002 | 2 145 472 |\n| 2026 | **2.047.602** |"
        guard case .chart(let chart)? = MarkdownBlocks.parse(ChatChart.block(fromTableIn: answer) ?? "").first?.kind else {
            Issue.record("No chart")
            return
        }
        #expect(chart.type == .bar)
        #expect(chart.labels == ["2002", "2026"])
        #expect(chart.series.first?.values == [2145472, 2047602])
        #expect(ChatChart.block(fromTableIn: "| A | B |\n|---|---|\n| x | rojo |\n| y | 3 |") == nil)
        #expect(ChatChart.number("2,5") == 2.5)
        #expect(ChatChart.number("~2 millones") == nil)
    }

    private func chart(in answer: String) -> ChatChart? {
        MarkdownBlocks.parse(answer).lazy.compactMap { block in
            if case .chart(let chart) = block.kind { chart } else { nil }
        }.first
    }

    @Test func drawsALineForMonthsAndKeepsTheTable() throws {
        let answer = AnswerCharts.finished("From your bill:\n\n| Month | Cost (€) |\n|---|---|\n| January | 96 |\n| February | 88 |\n| **March** | **71** |\n\nMarch was low.", documents: "January: 96 € February: 88 € March: 71 €")
        let chart = try #require(chart(in: answer))
        #expect(chart.type == .line)
        #expect(chart.title == "Cost")
        #expect(chart.unit == "€")
        #expect(chart.series.first?.values == [96, 88, 71])
        #expect(answer.hasSuffix("| **March** | **71** |"))
    }

    @Test func drawsAListOfAmounts() throws {
        let answer = AnswerCharts.finished("Based on the contract, your monthly costs were:\n\n- January: 96 €\n- February: 88 €\n- March: 71 €\n- **April:** **54 €**\n\nApril was low.", documents: "96 88 71 54")
        let chart = try #require(chart(in: answer))
        #expect(chart.type == .line)
        #expect(chart.title == "Your monthly costs")
        #expect(chart.unit == "€")
        #expect(chart.labels.last == "April")
        #expect(answer.contains("- January: 96 €"))
        let short = "- Rent: 940 €\n- Food: 460 €\n- Bills: 160 €"
        #expect(AnswerCharts.finished(short, documents: "940 460 160") == short)
    }

    @Test func shortensTheMonthsOfALongChart() {
        let months = ["Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio"]
        let rows = months.enumerated().map { "| \($0.element) | \($0.offset + 10) |" }.joined(separator: "\n")
        let answer = AnswerCharts.finished("| Mes | Costo |\n|---|---|\n" + rows, documents: "10 11 12 13 14 15 16")
        #expect(chart(in: answer)?.labels == ["Ene", "Feb", "Mar", "Abr", "May", "Jun", "Jul"])
        #expect(answer.contains("| Enero | 10 |"))
    }

    @Test func readsUnitsInCellsAndNames() throws {
        let runs = AnswerCharts.finished("| Week | Long run |\n|---|---|\n| 1 | 8 km |\n| 2 | 10 km |\n| 3 | 12 km |", documents: "8 10 12")
        #expect(chart(in: runs)?.unit == "km")
        let sales = AnswerCharts.finished("**Sales**\n\n| Product | Q1 (€1.000) | Q2 (€1.000) |\n|---|---|---|\n| Machines | 120 | 135 |\n| Subscriptions | 40 | 62 |", documents: "120 135 40 62")
        #expect(chart(in: sales)?.labels == ["Q1", "Q2"])
        #expect(chart(in: sales)?.unit == "€1.000")
    }

    @Test func drawsAPieForShares() throws {
        let answer = AnswerCharts.finished("**Budget:**\n\n| Category | Amount (€) | Share (%) |\n|---|---|---|\n| Rent | 940 | 67.1% |\n| Food | 460 | 32.9% |\n\nSave on food.", documents: "Rent: 940 € Food: 460 €")
        let chart = try #require(chart(in: answer))
        #expect(chart.type == .pie)
        #expect(chart.title == "Budget")
        #expect(chart.series.first?.values == [940, 460])
        #expect(!answer.contains("|"))
        #expect(!answer.contains("**Budget"))
    }

    @Test func drawsOneSeriesForEachRow() throws {
        let table = "| Product | Q1 | Q2 |\n|---|---|---|\n| Machines | 120 | 135 |\n| Subscriptions | 40 | 62 |"
        let chart = try #require(chart(in: AnswerCharts.finished("**Sales**\n\n" + table, documents: "120 135 40 62")))
        #expect(chart.labels == ["Q1", "Q2"])
        #expect(chart.series.map(\.name) == ["Machines", "Subscriptions"])
        #expect(chart.series.map(\.values) == [[120, 135], [40, 62]])
    }

    @Test func readsAChartWrittenAsCode() throws {
        let code = "```json\n{\"type\":\"bar\",\"title\":\"Sales\",\"labels\":[\"Q1\",\"Q2\"],\"data\":[{\"category\":\"Machines\",\"values\":[120,135]}],\"note\":\"Total 999\"}\n```"
        let answer = AnswerCharts.finished("Sales:\n\n| Product | Q1 | Q2 |\n|---|---|---|\n| Machines | 120 | 135 |\n\n\(code)\n\nMore.", documents: "120 and 135")
        #expect(chart(in: answer)?.series.first?.name == "Machines")
        #expect(!answer.contains("999"))
        #expect(answer.hasSuffix("More."))
        #expect(AnswerCharts.marked("```json\n{\"type\":\"bar\"") == "```chart\n{\"type\":\"bar\"")
        #expect(AnswerCharts.marked("```json\n{\"name\":\"bar\"") == "```json\n{\"name\":\"bar\"")
    }

    @Test func drawsNoChartWithNumbersThatAreNotInTheFiles() {
        let table = "| Month | Cost |\n|---|---|\n| January | 96 |\n| February | 12 |"
        #expect(AnswerCharts.finished(table, documents: "January: 96 €") == table)
        let offers = "| Attribute | Northwind | Alba |\n|---|---|---|\n| Salary | €52,000 / year | €47,000 / year |\n| Holidays | 23 days | 30 days |"
        #expect(AnswerCharts.finished(offers, documents: "52,000 47,000 23 30") == offers)
        #expect(AnswerCharts.finished("Just text.", documents: "1") == "Just text.")
    }

    @Test func removesOnlyBrokenCharts() {
        let good = "```chart\n{\"type\":\"bar\",\"title\":\"T\",\"labels\":[\"a\",\"b\"],\"values\":[1,2]}\n```"
        let bad = "```chart\n{\"type\":\"bar\",\"value\":1}\n```"
        #expect(ChatChart.withoutBrokenBlocks("Uno\n\n\(bad)\n\nDos\n\n\(good)") == "Uno\n\nDos\n\n\(good)")
        #expect(ChatChart.withoutBrokenBlocks("Uno\n\n```chart\n{") == "Uno")
    }

    @Test func closesOpenMarksWhileStreaming() {
        #expect(MarkdownBlocks.closingMarks("Keep **one wake") == "Keep **one wake**")
        #expect(MarkdownBlocks.closingMarks("Keep **one ") == "Keep **one** ")
        #expect(MarkdownBlocks.closingMarks("Keep **one time*") == "Keep **one time**")
        #expect(MarkdownBlocks.closingMarks("Keep **one time**") == "Keep **one time**")
        #expect(MarkdownBlocks.closingMarks("Run `swift bu") == "Run `swift bu`")
        #expect(MarkdownBlocks.closingMarks("See [the page](https://exa") == "See the page")
        #expect(MarkdownBlocks.closingMarks("2 * 3 = 6") == "2 * 3 = 6")
    }

    @Test func visibleTextOnlyGrowsWhileStreaming() {
        let answer = "Keep **one wake time**, *also* on `weekends` and 2 * 3 days."
        var before = ""
        for length in 1...answer.count {
            let shown = String(AttributedString.inlineMarkdown(MarkdownBlocks.closingMarks(String(answer.prefix(length)))).characters)
            #expect(shown.hasPrefix(before.trimmingCharacters(in: .whitespaces)), "\(length): \(shown)")
            before = shown
        }
        #expect(before == "Keep one wake time, also on weekends and 2 * 3 days.")
    }

    @Test func holdsBackALonelyMarkWhileStreaming() {
        #expect(MarkdownBlocks.parse("Hello\n\n-", streaming: true).map(\.text) == ["Hello"])
        #expect(MarkdownBlocks.parse("Hello\n\n2.", streaming: true).map(\.text) == ["Hello"])
        #expect(MarkdownBlocks.parse("Hello\n\n- a", streaming: true).map(\.text) == ["Hello", "a"])
    }

    @Test func tableRowsDropDividersAndEmptyRows() {
        #expect(MarkdownBlocks.rows("| A | B |\n|---|---|\n| 1 | 2 |\n|") == [["A", "B"], ["1", "2"]])
    }

    @Test func tableGivesTheRoomToTheLongColumn() {
        #expect(TableLayout.share([80, 90], available: 300) == [80, 220])
        #expect(TableLayout.share([100, 900], available: 360) == [100, 260])
        #expect(TableLayout.share([900, 900, 900, 900], available: 360) == [124, 124, 124, 124])
    }
}
