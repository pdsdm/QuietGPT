import Foundation

nonisolated struct NewsWindow: Equatable, Sendable {
    let interval: DateInterval
    let explicit: Bool
    let topicText: String

    private static let months: [[String]] = [
        ["january", "jan", "enero", "ene", "gener", "janvier", "januar"],
        ["february", "feb", "febrero", "febrer", "fevrier", "februar"],
        ["march", "mar", "marzo", "marc", "mars", "marz"],
        ["april", "apr", "abril", "abr", "avril"],
        ["may", "mayo", "maig", "mai"],
        ["june", "jun", "junio", "juny", "juin", "juni"],
        ["july", "jul", "julio", "juliol", "juillet", "juli"],
        ["august", "aug", "agosto", "ago", "agost", "aout"],
        ["september", "sept", "sep", "septiembre", "setiembre", "setembre", "septembre"],
        ["october", "oct", "octubre", "octobre", "oktober", "okt"],
        ["november", "nov", "noviembre", "novembre"],
        ["december", "dec", "diciembre", "dic", "desembre", "decembre", "dezember", "dez"],
    ]
    private static let weekdays: [[String]] = [
        ["sunday", "domingo", "diumenge", "dimanche", "sonntag"],
        ["monday", "lunes", "dilluns", "lundi", "montag"],
        ["tuesday", "martes", "dimarts", "mardi", "dienstag"],
        ["wednesday", "miercoles", "dimecres", "mercredi", "mittwoch"],
        ["thursday", "jueves", "dijous", "jeudi", "donnerstag"],
        ["friday", "viernes", "divendres", "vendredi", "freitag"],
        ["saturday", "sabado", "dissabte", "samedi", "samstag"],
    ]
    private static let monthNames = months.flatMap(\.self).joined(separator: "|")
    private static let fullMonthNames = months.flatMap(\.self).filter { ($0.count > 3 && $0 != "marc" && $0 != "sept") || $0 == "may" }.joined(separator: "|")
    private static let dayNames = weekdays.flatMap(\.self).joined(separator: "|")
    private static let joiner = "(?: (?:de|del|d|of))?"

    private struct Match {
        let groups: [String?]
    }

    static func read(_ question: String, now: Date, calendar source: Calendar) -> Self {
        var calendar = source
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let english = question.range(of: #"(?i)\b(news|headlines|the|from|what)\b"#, options: .regularExpression) != nil
        var text = " " + ToolRouter.normalized(question).replacingOccurrences(of: #"[^\p{L}\p{N}/-]+"#, with: " ", options: .regularExpression) + " "
        var used: [String] = []
        func take(_ pattern: String) -> Match? {
            guard let expression = try? NSRegularExpression(pattern: #"(?<= )(?:"# + pattern + #")(?= )"#),
                  let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let whole = Range(match.range, in: text) else { return nil }
            let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            used += text[whole].split { !$0.isLetter && !$0.isNumber }.map(String.init)
            text.replaceSubrange(whole, with: "|")
            return Match(groups: groups)
        }
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int, from date: Date? = nil) -> Date { calendar.date(byAdding: .day, value: offset, to: date ?? today) ?? today }
        func one(_ start: Date) -> DateInterval { DateInterval(start: start, end: max(day(1, from: start), start)) }
        func span(_ start: Date, _ end: Date) -> DateInterval { DateInterval(start: min(start, end), end: max(start, end)) }
        func dated(year: Int?, month: Int, day number: Int) -> Date? {
            let current = calendar.component(.year, from: now)
            var parts = DateComponents(year: year ?? current, month: month, day: number)
            guard var date = calendar.date(from: parts), calendar.component(.day, from: date) == number, calendar.component(.month, from: date) == month else { return nil }
            if year == nil, date > now {
                parts.year = current - 1
                date = calendar.date(from: parts) ?? date
            }
            return date
        }
        func month(_ name: String?) -> Int? { months.firstIndex { $0.contains(name ?? "") }.map { $0 + 1 } }
        var found: [DateInterval] = []

        if let match = take(#"(20\d\d)-(\d{1,2})-(\d{1,2})"#), let date = dated(year: match.groups[1].flatMap { Int($0) }, month: Int(match.groups[2] ?? "") ?? 0, day: Int(match.groups[3] ?? "") ?? 0) {
            found.append(one(date))
        }
        if let match = take(#"(\d{1,2})/(\d{1,2})(?:/(20\d\d|\d\d))?"#), let first = Int(match.groups[1] ?? ""), let second = Int(match.groups[2] ?? "") {
            let year = match.groups[3].flatMap { Int($0) }.map { $0 < 100 ? $0 + 2000 : $0 }
            let monthFirst = second > 12 || (english && first <= 12)
            if let date = dated(year: year, month: monthFirst ? first : second, day: monthFirst ? second : first) { found.append(one(date)) }
        }
        if let match = take(#"(?:(?:del|desde el|from|between|entre el|du|vom) )?(\d{1,2}) (?:al?|to|and|y el|i el|au|bis) (\d{1,2})\#(joiner) (\#(monthNames))(?:\#(joiner) (20\d\d))?"#), let number = month(match.groups[3]),
           let start = dated(year: match.groups[4].flatMap { Int($0) }, month: number, day: Int(match.groups[1] ?? "") ?? 0),
           let end = dated(year: match.groups[4].flatMap { Int($0) }, month: number, day: Int(match.groups[2] ?? "") ?? 0) {
            found.append(span(start, day(1, from: end)))
        }
        if let match = take(#"(\d{1,2})(?:st|nd|rd|th)?\#(joiner) (\#(monthNames))(?:\#(joiner) (20\d\d))?"#), let number = month(match.groups[2]),
           let date = dated(year: match.groups[3].flatMap { Int($0) }, month: number, day: Int(match.groups[1] ?? "") ?? 0) {
            found.append(one(date))
        }
        if let match = take(#"(\#(monthNames)) (\d{1,2})(?:st|nd|rd|th)?(?: (20\d\d))?"#), let number = month(match.groups[1]),
           let date = dated(year: match.groups[3].flatMap { Int($0) }, month: number, day: Int(match.groups[2] ?? "") ?? 0) {
            found.append(one(date))
        }
        if take("(?:the )?day before yesterday|anteayer|antes de ayer|antier|abans d ahir|avant-hier|avant hier|vorgestern") != nil { found.append(one(day(-2))) }
        if take("yesterday s|yesterday|last night|ayer|anoche|ahir|anit|hier|gestern") != nil { found.append(one(day(-1))) }
        if let match = take(#"(?:the )?(?:last|past|ultim[oa]s|darrer[es]+s?|ultims|derniere?s|letzten)(?: (\d{1,3}))? (hours|horas|hores|heures|stunden|days|dias|dies|jours|tage|weeks|semanas|setmanes|semaines|wochen)"#) {
            let unit = match.groups[2] ?? ""
            let hours = ["hours", "horas", "hores", "heures", "stunden"].contains(unit)
            let weeks = ["weeks", "semanas", "setmanes", "semaines", "wochen"].contains(unit)
            let amount = min(match.groups[1].flatMap { Int($0) } ?? (hours ? 24 : weeks ? 2 : 3), hours ? 720 : 60)
            found.append(hours ? span(now.addingTimeInterval(-Double(amount) * 3600), day(1)) : span(day(-amount * (weeks ? 7 : 1)), day(1)))
        }
        if take("(?:the )?past week|(?:la )?ultima semana|(?:l )?ultima setmana|(?:la )?darrera setmana") != nil { found.append(span(day(-7), day(1))) }
        let week = calendar.dateInterval(of: .weekOfYear, for: now) ?? one(today)
        if take("(?:the )?(?:last|previous) week s?|(?:the )?(?:last|previous) week|(?:la )?semana (?:pasada|anterior)|(?:la )?pasada semana|(?:la )?setmana (?:passada|anterior)|(?:la )?semaine (?:derniere|passee)|letzten? woche|vorige woche") != nil {
            found.append(span(day(-7, from: week.start), week.start))
        }
        if take("this week s|this week|(?:de )?esta semana|(?:d )?aquesta setmana|cette semaine|diese[rn]? woche") != nil { found.append(span(week.start, day(1))) }
        if take("(?:the )?(?:last |this |past )?weekend|(?:el |este )?(?:pasado )?fin de semana(?: pasado)?|(?:el |aquest )?cap de setmana(?: passat)?|(?:ce |le )?week-end(?: dernier)?|wochenende") != nil {
            let behind = calendar.component(.weekday, from: today) % 7
            let saturday = day(-behind)
            found.append(span(saturday, min(day(2, from: saturday), day(1))))
        }
        let current = calendar.dateInterval(of: .month, for: now) ?? one(today)
        if take("(?:the )?last month s?|(?:the )?last month|(?:el )?mes pasado|(?:el )?mes passat|(?:le )?mois dernier|letzten monat") != nil {
            found.append(span(calendar.date(byAdding: .month, value: -1, to: current.start) ?? current.start, current.start))
        }
        if take("this month s|this month|este mes|aquest mes|ce mois(?:-ci| ci)?|diese[nmrs]? monats?") != nil { found.append(span(current.start, day(1))) }
        if let match = take(#"(?:in|from|en|de|del|d|au|im|vom) (\#(fullMonthNames))(?:\#(joiner) (20\d\d))?"#), let number = month(match.groups[1]),
           let start = dated(year: match.groups[2].flatMap { Int($0) }, month: number, day: 1) {
            found.append(span(start, min(calendar.date(byAdding: .month, value: 1, to: start) ?? start, day(1))))
        }
        if let match = take(#"(?:(last|past) |(?:on|from|this|of|for|el|del|al|de|este|aquest|le|du|ce|am|vom) )?(?<!black )(?<!cyber )(\#(dayNames))(?: (s|pasado|passat|dernier))?"#),
           let index = weekdays.firstIndex(where: { $0.contains(match.groups[2] ?? "") }) {
            let behind = (calendar.component(.weekday, from: today) - 1 - index + 7) % 7
            let previous = match.groups[1] != nil || ["pasado", "passat", "dernier"].contains(match.groups[3] ?? "")
            found.append(one(day(behind == 0 && previous ? -7 : -behind)))
        }
        if take("today s|today|tonight|this morning|this afternoon|hoy|avui|aujourd hui|heute|esta manana|esta tarde|esta noche|aquest mati") != nil { found.append(one(today)) }

        let consumed = Set(used)
        var rest = question
        if !consumed.isEmpty, let expression = try? NSRegularExpression(pattern: #"[\p{L}\p{N}]+"#) {
            for match in expression.matches(in: question, range: NSRange(question.startIndex..., in: question)).reversed() {
                guard let range = Range(match.range, in: rest), consumed.contains(ToolRouter.normalized(String(rest[range]))),
                      !["de", "del", "d", "of", "the", "el", "la", "in", "from", "en"].contains(rest[range].lowercased()) else { continue }
                rest.removeSubrange(range)
            }
        }
        return Self(interval: found.first ?? span(day(-2), day(1)), explicit: !found.isEmpty, topicText: rest)
    }

    func contains(_ date: Date) -> Bool {
        date >= interval.start && date < interval.end
    }

    func distance(to date: Date) -> TimeInterval {
        date < interval.start ? interval.start.timeIntervalSince(date) : max(0, date.timeIntervalSince(interval.end))
    }

    func phrase(language: String, calendar: Calendar) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: interval.start, to: max(interval.start, interval.end.addingTimeInterval(-1)))
    }

    func halves(calendar: Calendar) -> [Self] {
        guard interval.duration > 2.5 * 86400 else { return [self] }
        let middle = calendar.startOfDay(for: interval.start.addingTimeInterval(interval.duration / 2))
        guard middle > interval.start, middle < interval.end else { return [self] }
        return [DateInterval(start: middle, end: interval.end), DateInterval(start: interval.start, end: middle)].map { Self(interval: $0, explicit: explicit, topicText: topicText) }
    }
}
