import Foundation

nonisolated enum ToolText {
    static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    static let dayWords: [[String]] = [
        ["monday", "lunes", "dilluns"], ["tuesday", "martes", "dimarts"], ["wednesday", "miercoles", "dimecres"],
        ["thursday", "jueves", "dijous"], ["friday", "viernes", "divendres"], ["saturday", "sabado", "dissabte"],
        ["sunday", "domingo", "diumenge"],
    ]

    static func fold(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        return String(plain.unicodeScalars.filter { ($0.value >= 97 && $0.value <= 122) || ($0.value >= 48 && $0.value <= 57) || $0 == " " }.map(Character.init))
    }

    static func weekday(_ date: Date, calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func label(_ date: Date, calendar: Calendar) -> String {
        "\(weekdays[weekday(date, calendar: calendar)]) \(day(date, calendar: calendar))"
    }

    static func date(_ text: String, calendar: Calendar) -> Date? {
        guard let range = text.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) else { return nil }
        let parts = text[range].split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == ":" || $0 == "." }).compactMap { Int($0) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    static func clock(_ total: Int) -> String {
        let value = ((total % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    static func number(_ value: Double) -> String {
        var text = String(format: "%.4f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    static func integer(_ text: String?) -> Int? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return Int(trimmed) ?? Double(trimmed).flatMap { $0.rounded() == $0 ? Int($0) : nil }
    }

    static let dayPhrases = [
        "day after tomorrow", "pasado manana", "dema passat", "day before yesterday", "abans d ahir", "next week", "proxima semana", "semana que viene", "setmana que ve", "propera setmana",
        "this weekend", "weekend", "fin de semana", "cap de setmana", "tomorrow", "manana", "dema", "yesterday", "anteayer", "ayer", "ahir", "today", "tonight", "hoy", "avui",
    ] + dayWords.flatMap { $0 }

    static func dayHints(in prompt: String, now: Date, calendar: Calendar) -> [String] {
        var text = " " + fold(prompt) + " "
        var hints: [String] = []
        for phrase in dayPhrases where text.contains(" \(phrase) ") {
            guard let date = resolve(phrase, now: now, calendar: calendar) else { continue }
            hints.append("\(phrase) = \(label(date, calendar: calendar))")
            text = text.replacingOccurrences(of: " \(phrase) ", with: " | ")
        }
        return hints
    }

    static func resolve(_ input: String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let folded = fold(input)
        let tokens = Set(folded.split(separator: " ").map(String.init))
        func has(_ phrases: [String]) -> Bool { phrases.contains { folded.contains($0) } }
        func add(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: today) }
        let weekday = weekday(today, calendar: calendar)
        if let date = date(input, calendar: calendar) {
            return date
        }
        if let match = folded.range(of: #"(in|en|dins de|d aqui a) (\d+) (days|day|dias|dia|dies|weeks|week|semanas|semana|setmanes|setmana)"#, options: .regularExpression) {
            let words = folded[match].split(separator: " ")
            guard let count = words.compactMap({ Int($0) }).first else { return nil }
            let unit = String(words.last ?? "")
            return add(unit.hasPrefix("w") || unit.hasPrefix("seman") || unit.hasPrefix("setman") ? count * 7 : count)
        }
        if has(["day after tomorrow", "pasado manana", "dema passat"]) { return add(2) }
        if has(["day before yesterday", "anteayer", "abans d ahir"]) { return add(-2) }
        if has(["tomorrow", "manana", "dema"]) { return add(1) }
        if has(["yesterday", "ayer", "ahir"]) { return add(-1) }
        if has(["today", "hoy", "avui", "tonight", "esta noche", "aquesta nit"]) { return today }
        if has(["next week", "proxima semana", "semana que viene", "setmana que ve", "propera setmana"]) { return add(7 - weekday) }
        if has(["weekend", "fin de semana", "cap de setmana"]) {
            let offset = (5 - weekday + 7) % 7
            return add(offset == 0 ? 7 : offset)
        }
        if let index = dayWords.firstIndex(where: { $0.contains { tokens.contains($0) } }) {
            let offset = (index - weekday + 7) % 7
            return add(offset == 0 ? 7 : offset)
        }
        return nil
    }
}

nonisolated struct CurrentTimeTool: HelperTool {
    let name = "get_current_datetime"
    let description = "Get today's date, the weekday and the time now."
    let parameters: [ToolParameter] = []
    let tier = ToolTier.helper

    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult {
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let text = "\(ToolText.label(now, calendar: calendar)), \(ToolText.clock((c.hour ?? 0) * 60 + (c.minute ?? 0)))"
        return ToolResult(text: text, summary: text)
    }
}

nonisolated struct DateResolveTool: HelperTool {
    let name = "date_resolve"
    let description = "Turn a day word into a date. Examples: today, tomorrow, Monday, next Tuesday, this weekend, next week, mañana, dilluns."
    let parameters = [ToolParameter(name: "text", type: "string", description: "The day word")]
    let tier = ToolTier.helper

    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult {
        let input = arguments["text"] ?? ""
        guard let date = ToolText.resolve(input, now: now, calendar: calendar) else {
            return ToolResult(text: "Write a day word such as tomorrow, Monday or next week", summary: "\(input): not a day word", ok: false)
        }
        let label = ToolText.label(date, calendar: calendar)
        return ToolResult(text: label, summary: "\(input) = \(label)")
    }
}

nonisolated struct ClockAddTool: HelperTool {
    let name = "clock_add"
    let description = "Add or subtract minutes from a time. Example: time 14:00 and minutes -15 gives 13:45."
    let parameters = [
        ToolParameter(name: "time", type: "string", description: "Time as HH:MM"),
        ToolParameter(name: "minutes", type: "integer", description: "Minutes to add, negative to subtract"),
    ]
    let tier = ToolTier.helper

    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult {
        guard let time = ToolText.minutes(arguments["time"] ?? ""), let add = ToolText.integer(arguments["minutes"]) else {
            return ToolResult(text: "Use time as HH:MM and minutes as a number", summary: "time not clear", ok: false)
        }
        let result = ToolText.clock(time + add)
        let sign = add < 0 ? "-" : "+"
        return ToolResult(text: result, summary: "\(ToolText.clock(time)) \(sign) \(abs(add)) min = \(result)")
    }
}

nonisolated struct DaysBetweenTool: HelperTool {
    let name = "days_between"
    let description = "Count the days from one date to another."
    let parameters = [
        ToolParameter(name: "from", type: "string", description: "First day as YYYY-MM-DD"),
        ToolParameter(name: "to", type: "string", description: "Last day as YYYY-MM-DD"),
    ]
    let tier = ToolTier.helper

    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult {
        guard let from = ToolText.date(arguments["from"] ?? "", calendar: calendar), let to = ToolText.date(arguments["to"] ?? "", calendar: calendar),
              let days = calendar.dateComponents([.day], from: from, to: to).day else {
            return ToolResult(text: "Use both dates as YYYY-MM-DD", summary: "dates not clear", ok: false)
        }
        let text = "\(days) \(abs(days) == 1 ? "day" : "days") from \(ToolText.label(from, calendar: calendar)) to \(ToolText.label(to, calendar: calendar))"
        return ToolResult(text: text, summary: text)
    }
}

nonisolated struct CalculatorTool: HelperTool {
    let name = "calculator"
    let description = "Calculate an arithmetic expression with + - * / and parentheses."
    let parameters = [ToolParameter(name: "expression", type: "string", description: "For example (64.5*18)/100")]
    let tier = ToolTier.helper

    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult {
        let expression = arguments["expression"] ?? ""
        guard let value = Arithmetic.evaluate(expression), value.isFinite else {
            return ToolResult(text: "Use only numbers, + - * / and parentheses", summary: "\(expression): not a sum", ok: false)
        }
        let result = ToolText.number(value)
        return ToolResult(text: result, summary: "\(expression.trimmingCharacters(in: .whitespaces)) = \(result)")
    }
}

nonisolated struct UnitTool: HelperTool {
    let name = "unit_convert"
    let description = "Convert a value from one unit to another. Examples: km to mi, kg to lb, C to F, cm to in, l to gal."
    let parameters = [
        ToolParameter(name: "value", type: "number", description: "The value to convert"),
        ToolParameter(name: "from", type: "string", description: "Unit of the value"),
        ToolParameter(name: "to", type: "string", description: "Unit to convert to"),
    ]
    let tier = ToolTier.helper

    private static let units: [String: Dimension] = [
        "mm": UnitLength.millimeters, "millimeter": UnitLength.millimeters, "cm": UnitLength.centimeters, "centimeter": UnitLength.centimeters,
        "m": UnitLength.meters, "meter": UnitLength.meters, "metre": UnitLength.meters, "metro": UnitLength.meters,
        "km": UnitLength.kilometers, "kilometer": UnitLength.kilometers, "kilometre": UnitLength.kilometers, "kilometro": UnitLength.kilometers,
        "in": UnitLength.inches, "inch": UnitLength.inches, "pulgada": UnitLength.inches, "ft": UnitLength.feet, "foot": UnitLength.feet, "feet": UnitLength.feet, "pie": UnitLength.feet,
        "yd": UnitLength.yards, "yard": UnitLength.yards, "mi": UnitLength.miles, "mile": UnitLength.miles, "milla": UnitLength.miles,
        "g": UnitMass.grams, "gram": UnitMass.grams, "gramo": UnitMass.grams, "kg": UnitMass.kilograms, "kilogram": UnitMass.kilograms, "kilo": UnitMass.kilograms,
        "oz": UnitMass.ounces, "ounce": UnitMass.ounces, "onza": UnitMass.ounces, "lb": UnitMass.pounds, "pound": UnitMass.pounds, "libra": UnitMass.pounds,
        "ml": UnitVolume.milliliters, "milliliter": UnitVolume.milliliters, "l": UnitVolume.liters, "liter": UnitVolume.liters, "litre": UnitVolume.liters, "litro": UnitVolume.liters,
        "gal": UnitVolume.gallons, "gallon": UnitVolume.gallons, "galon": UnitVolume.gallons, "cup": UnitVolume.cups, "taza": UnitVolume.cups, "floz": UnitVolume.fluidOunces,
        "c": UnitTemperature.celsius, "celsius": UnitTemperature.celsius, "f": UnitTemperature.fahrenheit, "fahrenheit": UnitTemperature.fahrenheit, "k": UnitTemperature.kelvin, "kelvin": UnitTemperature.kelvin,
        "kmh": UnitSpeed.kilometersPerHour, "kph": UnitSpeed.kilometersPerHour, "mph": UnitSpeed.milesPerHour, "ms": UnitSpeed.metersPerSecond,
    ]

    static func unit(_ text: String) -> Dimension? {
        var key = ToolText.fold(text.replacingOccurrences(of: "°", with: "").replacingOccurrences(of: "/", with: "")).replacingOccurrences(of: " ", with: "")
        if key.hasPrefix("degree") || key.hasPrefix("grado") { key = String(key.drop { $0 != "c" && $0 != "f" && $0 != "k" }) }
        if let unit = units[key] { return unit }
        if key.hasSuffix("es"), let unit = units[String(key.dropLast(2))] { return unit }
        if key.hasSuffix("s"), let unit = units[String(key.dropLast())] { return unit }
        return nil
    }

    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult {
        let fromText = arguments["from"] ?? ""
        let toText = arguments["to"] ?? ""
        guard let value = Double((arguments["value"] ?? "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) else {
            return ToolResult(text: "Use the value as a number", summary: "value not clear", ok: false)
        }
        guard let from = Self.unit(fromText), let to = Self.unit(toText), type(of: from) == type(of: to) else {
            return ToolResult(text: "These units can't be converted. Use units such as km, mi, kg, lb, C, F, cm, in, l, gal.", summary: "\(fromText) to \(toText): not possible", ok: false)
        }
        let result = Measurement(value: value, unit: from).converted(to: to).value
        let rounded = (result * 100).rounded() / 100
        let text = "\(ToolText.number(value)) \(fromText) = \(ToolText.number(rounded)) \(toText)"
        return ToolResult(text: text, summary: text)
    }
}

nonisolated struct Arithmetic {
    private let chars: [Character]
    private var index = 0

    private init(_ text: String) {
        chars = Array(text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/").filter { $0 != " " })
    }

    static func evaluate(_ text: String) -> Double? {
        var parser = Arithmetic(text)
        guard let value = parser.expression(), parser.index == parser.chars.count else { return nil }
        return value
    }

    private mutating func expression() -> Double? {
        guard var value = term() else { return nil }
        while index < chars.count, chars[index] == "+" || chars[index] == "-" {
            let op = chars[index]
            index += 1
            guard let right = term() else { return nil }
            value = op == "+" ? value + right : value - right
        }
        return value
    }

    private mutating func term() -> Double? {
        guard var value = factor() else { return nil }
        while index < chars.count, chars[index] == "*" || chars[index] == "/" {
            let op = chars[index]
            index += 1
            guard let right = factor() else { return nil }
            value = op == "*" ? value * right : value / right
        }
        return value
    }

    private mutating func factor() -> Double? {
        guard index < chars.count else { return nil }
        if chars[index] == "-" {
            index += 1
            return factor().map { -$0 }
        }
        if chars[index] == "(" {
            index += 1
            let value = expression()
            guard index < chars.count, chars[index] == ")" else { return nil }
            index += 1
            return value
        }
        let start = index
        while index < chars.count, chars[index].isNumber || chars[index] == "." { index += 1 }
        return Double(String(chars[start..<index]))
    }
}

nonisolated enum HelperTools {
    static let all: [any AssistantTool] = [DateResolveTool(), ClockAddTool(), DaysBetweenTool(), CalculatorTool(), UnitTool(), CurrentTimeTool()]
    static let dates: [any AssistantTool] = [DateResolveTool(), ClockAddTool()]
}
