import Foundation
import Testing
@testable import QuietGPT

struct HelperToolsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 10, minute: 0))!
    }

    private func run(_ tool: any AssistantTool, _ arguments: [String: String]) async -> ToolResult {
        await tool.run(arguments, now: now, calendar: calendar)
    }

    @Test func schemaLinesMatchTheTestedFormat() {
        #expect(DateResolveTool().schemaLine == #"{"name": "date_resolve", "description": "Turn a day word into a date. Examples: today, tomorrow, Monday, next Tuesday, this weekend, next week, mañana, dilluns.", "parameters": {"type": "object", "properties": {"text": {"type": "string", "description": "The day word"}}, "required": ["text"]}}"#)
        #expect(ClockAddTool().schemaLine == #"{"name": "clock_add", "description": "Add or subtract minutes from a time. Example: time 14:00 and minutes -15 gives 13:45.", "parameters": {"type": "object", "properties": {"time": {"type": "string", "description": "Time as HH:MM"}, "minutes": {"type": "integer", "description": "Minutes to add, negative to subtract"}}, "required": ["time", "minutes"]}}"#)
        #expect(CurrentTimeTool().schemaLine == #"{"name": "get_current_datetime", "description": "Get today's date, the weekday and the time now.", "parameters": {"type": "object", "properties": {}, "required": []}}"#)
        #expect(CalculatorTool().schemaLine == #"{"name": "calculator", "description": "Calculate an arithmetic expression with + - * / and parentheses.", "parameters": {"type": "object", "properties": {"expression": {"type": "string", "description": "For example (64.5*18)/100"}}, "required": ["expression"]}}"#)
    }

    @Test func escapesJSONText() {
        #expect(ToolJSON.string("a \"b\" \\ c\nd") == #""a \"b\" \\ c\nd""#)
    }

    @Test func resolvesDayWords() async {
        #expect(await run(DateResolveTool(), ["text": "tomorrow"]).text == "Saturday 2026-11-14")
        #expect(await run(DateResolveTool(), ["text": "Monday"]).text == "Monday 2026-11-16")
        #expect(await run(DateResolveTool(), ["text": "Friday"]).text == "Friday 2026-11-20")
        #expect(await run(DateResolveTool(), ["text": "next week"]).text == "Monday 2026-11-16")
        #expect(await run(DateResolveTool(), ["text": "this weekend"]).text == "Saturday 2026-11-14")
        #expect(await run(DateResolveTool(), ["text": "pasado mañana"]).text == "Sunday 2026-11-15")
        #expect(await run(DateResolveTool(), ["text": "dimecres"]).text == "Wednesday 2026-11-18")
        #expect(await run(DateResolveTool(), ["text": "in 3 weeks"]).text == "Friday 2026-12-04")
        #expect(await run(DateResolveTool(), ["text": "yesterday"]).text == "Thursday 2026-11-12")
        #expect(await run(DateResolveTool(), ["text": "2026-12-25"]).text == "Friday 2026-12-25")
        #expect(await run(DateResolveTool(), ["text": "soon"]).ok == false)
    }

    @Test func addsMinutesToATime() async {
        #expect(await run(ClockAddTool(), ["time": "14:00", "minutes": "-15"]).text == "13:45")
        #expect(await run(ClockAddTool(), ["time": "23:30", "minutes": "45"]).text == "00:15")
        #expect(await run(ClockAddTool(), ["time": "9.05", "minutes": "90"]).text == "10:35")
        #expect(await run(ClockAddTool(), ["time": "noon", "minutes": "5"]).ok == false)
    }

    @Test func countsDays() async {
        #expect(await run(DaysBetweenTool(), ["from": "2026-11-13", "to": "2026-12-25"]).text == "42 days from Friday 2026-11-13 to Friday 2026-12-25")
        #expect(await run(DaysBetweenTool(), ["from": "2027-03-28", "to": "2027-03-29"]).text.hasPrefix("1 day from"))
    }

    @Test func calculates() async {
        #expect(await run(CalculatorTool(), ["expression": "(64.5*18)/100"]).text == "11.61")
        #expect(await run(CalculatorTool(), ["expression": "400 - 54,20 - 23,90"]).text == "321.9")
        #expect(await run(CalculatorTool(), ["expression": "12 × 3 ÷ 4"]).text == "9")
        #expect(await run(CalculatorTool(), ["expression": "1/0"]).ok == false)
        #expect(await run(CalculatorTool(), ["expression": "sqrt(2)"]).ok == false)
    }

    @Test func convertsUnits() async {
        #expect(await run(UnitTool(), ["value": "10", "from": "km", "to": "miles"]).text == "10 km = 6.21 miles")
        #expect(await run(UnitTool(), ["value": "180", "from": "°C", "to": "F"]).text == "180 °C = 356 F")
        #expect(await run(UnitTool(), ["value": "2,5", "from": "kg", "to": "lbs"]).text == "2.5 kg = 5.51 lbs")
        #expect(await run(UnitTool(), ["value": "5", "from": "km", "to": "kg"]).ok == false)
    }

    @Test func findsDayWordsInAMessage() {
        #expect(ToolText.dayHints(in: "¿Qué fecha es pasado mañana?", now: now, calendar: calendar) == ["pasado manana = Sunday 2026-11-15"])
        #expect(ToolText.dayHints(in: "Dinner on Monday or tomorrow?", now: now, calendar: calendar) == ["tomorrow = Saturday 2026-11-14", "monday = Monday 2026-11-16"])
        #expect(ToolText.dayHints(in: "What is 15% of 80?", now: now, calendar: calendar).isEmpty)
    }

    @Test func tellsTheTimeNow() async {
        #expect(await run(CurrentTimeTool(), [:]).text == "Friday 2026-11-13, 10:00")
    }
}
