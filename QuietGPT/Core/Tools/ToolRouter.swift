import Foundation

nonisolated enum ToolRouter {
    private static let days = "today|tomorrow|yesterday|tonight|weekend|next week|monday|tuesday|wednesday|thursday|friday|saturday|sunday|hoy|manana|ayer|esta noche|fin de semana|semana que viene|proxima semana|lunes|martes|miercoles|jueves|viernes|sabado|domingo|avui|dema|ahir|aquesta nit|cap de setmana|setmana que ve|propera setmana|dilluns|dimarts|dimecres|dijous|divendres|dissabte|diumenge"
    private static let dayQuestion = "what day|which day|what date|what time|when is|when are|how many days|how long until|days until|days left|que dia|que fecha|cuando es|cuantos dias|cuanto falta|dias faltan|que hora|quin dia|quina data|quan es|quants dies|quant falta|quina hora"
    private static let action = "remind me (to|at|in|on|tomorrow|today|tonight|that|about|when|before|after)|set a reminder|set an alarm|set alarm|alarm for|wake me|set a timer|timer for|add to my calendar|to my calendar|in my calendar|schedule (a|an|my|the) (meeting|call|appointment)|book a|book the|text (him|her|them|my|mum|mom|dad|back)|send a text|send a message|send him|send her|message to|email to|call (him|her|them|my|mum|mom|dad)|recuerdame|recordatorio|pon una alarma|alarma|despiertame|temporizador|al calendario|en mi calendario|agendame|apuntame|reservame|envia a|envia un|manda un mensaje|mandale|llama a|recordam|recordatori|posa una alarma|desperta m|calendari|envia un missatge|truca"

    private static let patterns: [NSRegularExpression] = [
        #"\b(\#(days))\b.*\b(\#(dayQuestion))\b|\b(\#(dayQuestion))\b.*\b(\#(days))\b"#,
        #"\b(what day is it|what s the date|what is the date|what time is it|que dia es hoy|que hora es|quin dia es avui|quina hora es)\b"#,
        #"\b(how many days|how long until|days until|days left|cuantos dias|cuanto falta|quants dies|quant falta)\b"#,
        #"\b(in|en|within|dins de) \d+ (days|weeks|minutes|hours|mins|dias|semanas|minutos|horas|dies|setmanes|minuts|hores)\b"#,
        #"\b\d{1,2}[:.h]\d{2}\b.*\b(minutes|minute|mins|hours|hour|before|after|later|earlier|minutos|horas|antes|despues|minuts|hores|abans|despres)\b"#,
        #"\b\d+ (minutes|minute|mins|hours|hour|minutos|horas|minuts|hores) (before|after|later|from now|antes|despues|abans|despres)\b"#,
        #"\d\s*[+*/×÷]\s*\d|\d\s+-\s+\d|\d\s*x\s*\d"#,
        #"\d+([.,]\d+)?\s*(%|percent|por ciento|per cent)"#,
        #"\b(split|divide|share|tip|dividir|repartir|propina|entre \d+ personas|between \d+ people)\b.*\d|\d.*\b(split|divide|tip|dividir|repartir|propina)\b"#,
        #"\b(how much|cuanto|cuanta|quant|quanta)\b.*\d+([.,]\d+)?\s*(eur|euros|dollars|usd|€|\$)|\d+([.,]\d+)?\s*(eur|euros|dollars|€).*\b(how much|left|total|cuanto|queda|quant|queda)\b"#,
        #"\b\d+([.,]\d+)?\s*(km|kms|kilometers|kilometres|kilometros|miles|millas|mi|kg|kgs|kilos|lb|lbs|pounds|libras|oz|ounces|onzas|grams|gramos|cm|mm|inches|pulgadas|feet|ft|pies|celsius|fahrenheit|c|f|liters|litres|litros|gallons|galones|cups|tazas|mph|kmh|km h)\b.*\b(to|in|into|a|en|how many|cuantos|cuantas|quants|quantes|is|son|es)\b"#,
        #"\b(how many|cuantos|cuantas|quants|quantes) (km|kilometers|kilometres|kilometros|quilometres|miles|millas|milles|kg|kilos|pounds|libras|lliures|ounces|onzas|grams|gramos|grams|cm|inches|pulgadas|feet|pies|liters|litres|litros|gallons|galones|cups|tazas|degrees|grados|graus)\b.*\d"#,
        #"\b(weekday|day of the week|dia de la semana|dia de la setmana)\b|\b(what|which|que|quin|quina)\b.*\b\d{4}-\d{2}-\d{2}\b"#,
        #"\b(convert|conversion|convierte|convertir|pasar a|converteix)\b"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let actions: [NSRegularExpression] = [
        #"\b(\#(action))"#,
        #"^\W*(text|tell (?!me\b|us\b)|send|cancel|delete|book|remind|move|reschedule|call|message|email|summarize my|read my|dile|envia|manda|cancela|borra|elimina|mueve|reserva|avisa a|contesta a|lee mis|digues a|cancel la|esborra)\b"#,
        #"\b(my|mis|mi|els meus|el meu) (messages|inbox|calendar|reminders|notes|mensajes|calendario|recordatorios|notas|missatges|calendari|notes)\b"#,
        #"\b(spent|gastado|gastat|from my calendar|del calendario|del calendari)\b"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let phone: [NSRegularExpression] = [
        #"\b(what do i have|what have i got|do i have (anything|any|a|an|plans|meetings|something)|am i (free|busy)|what s on|que tengo|tengo algo|tengo (alguna|algun)|estoy (libre|ocupad)|que tinc|tinc (algo|alguna|algun|res)|estic (lliure|ocupat))\b"#,
        #"\b(free (time|slot|slots|hour|hours|afternoon|morning)|hueco|rato libre|hora libre|tarde libre|forat|estona lliure|hora lliure)\b"#,
        #"\b(my|mis|mi|el meu|els meus|les meves|la meva) (day|week|agenda|schedule|meetings|appointments|events|alarms|dia|semana|agenda|reuniones|citas|eventos|alarmas|setmana|reunions|cites|esdeveniments|alarmes)\b"#,
        #"\b(add|put|create|schedule|move|reschedule|push|cancel|delete|remove|clear|mark|complete|tick off)\b.*\b(event|events|meeting|appointment|dentist|doctor|dinner|lunch|reminder|reminders|alarm|timer|calendar)\b"#,
        #"\b(anade|anademe|agrega|pon|ponme|crea|mueve|cambia|pasa|cancela|borra|elimina|quita|marca|afegeix|posa|posam|mou|canvia|passa|anul la|esborra|treu)\b.*\b(evento|reunion|cita|recordatorio|alarma|temporizador|calendario|dentista|medico|cena|comida|esdeveniment|reunio|recordatori|temporitzador|calendari|metge|sopar|dinar)\b"#,
        #"\b(phone number|number for|number of|contact for|telefono de|numero de|contacto de|telefon de|contacte de)\b"#,
        #"\b(wake me|alarm at|alarm for|timer|alarma a las|alarma para|temporizador|despiertame|alarma a les|temporitzador|desperta m)\b"#,
        #"\b(plan my|organize my|organise my|planifica|organiza|organitza)\b"#,
        #"\b(when is my|when s my|when do i have|when am i|cuando es mi|cuando tengo|cuando juego|quan es el meu|quan es la meva|quan tinc|quan jugo)\b"#,
        #"\b(my|mi|el meu|la meva) (appointment|meeting|event|cita|reunion|evento|reunio|esdeveniment)\b"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static func group(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let calendarWords = group(#"\b(calendar|agenda|schedule|event|events|meeting|meetings|appointment|appointments|free|busy|what do i have|do i have|what have i got|what s on|my day|my week|plan|book|move|reschedule|push|cancel|delete|remove|dentist|doctor|dinner|lunch|calendario|evento|eventos|reunion|reuniones|cita|citas|libre|ocupad|que tengo|tengo|hueco|reserva|mueve|cambia|cancela|borra|elimina|quita|anul|esborra|treu|planifica|organiza|dentista|medico|cena|comida|calendari|esdeveniment|reunio|reunions|cites|lliure|ocupat|que tinc|tinc|forat|mou|canvia|organitza|metge|sopar|dinar)"#)
    private static let reminderWords = group(#"\b(remind(?! me\W*(what|of|who|how|where|which|why))|reminder|reminders|to do|todo|task|tasks|my day|brief|resumen|resum|recuerda|recordatorio|recordatorios|pendiente|pendientes|tarea|tareas|recorda|recordatori|recordatoris|tasca|tasques)"#)
    private static let alarmWords = group(#"\b(alarm|alarms|wake|timer|alarma|alarmas|despiert|temporizador|alarmes|desperta|temporitzador)"#)
    private static let contactWords = group(#"\b(contact|contacts|phone number|number for|number of|telefono|numero de|contacto|contacte|telefon)"#)

    private static let writing = try? NSRegularExpression(pattern: #"\b(write|rewrite|draft|shorten|polish|translate|make this|make it|escribe|escribeme|escribele|redacta|reescribe|traduce|acorta|escriu|reescriu|tradueix)\b"#, options: [.caseInsensitive])

    static func normalized(_ prompt: String) -> String {
        let folded = prompt.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        return folded.replacingOccurrences(of: "[’'`]", with: " ", options: .regularExpression).replacingOccurrences(of: "°", with: " ")
    }

    private static let personalNumber = group(#"\b(my|mi|mis|meu|meva|contact|contacts|contacto|contactos|agenda|phone|telefono|telefon|mobile|movil|call|llama|llamar|text)\b"#)
    private static let amount = group(#"\b(charts?|graphs?|grafic[oa]?s?|estadisticas?|statistics|evolucion|world|worldwide|mundo|mundial|mon|total|average|medio|promedio|per|por|poblacion|population|especies|species|hay|exist\w*|are there|cada|every|each)\b|\b(numero de|number of) \w+s (en|in|que|per|por)\b"#)

    private static let need = #"\b(que tengo que|que tinc que|que he de|what do i have to|what i have to) (saber|aprender|conocer|entender|estudiar|coneixer|entendre|know|learn|understand|study)\b"#

    private static func withoutAmounts(_ prompt: String) -> String {
        let text = prompt.replacingOccurrences(of: need, with: "que debo $2", options: .regularExpression)
        let range = NSRange(text.startIndex..., in: text)
        guard personalNumber?.firstMatch(in: text, range: range) == nil, amount?.firstMatch(in: text, range: range) != nil else { return text }
        return text.replacingOccurrences(of: #"\b(numero de|number of|number for)\b"#, with: "amount", options: .regularExpression)
    }

    static func needsTools(_ prompt: String) -> Bool {
        let text = withoutAmounts(normalized(prompt))
        let range = NSRange(text.startIndex..., in: text)
        guard writing?.firstMatch(in: text, range: range) == nil else { return false }
        return (patterns + actions + phone).contains { $0.firstMatch(in: text, range: range) != nil }
    }

    static func tools(for prompt: String) -> [any AssistantTool] {
        guard needsTools(prompt) else { return [] }
        let text = withoutAmounts(normalized(prompt))
        let range = NSRange(text.startIndex..., in: text)
        func has(_ regex: NSRegularExpression?) -> Bool { regex?.firstMatch(in: text, range: range) != nil }
        var phone: [any AssistantTool] = []
        if has(calendarWords) { phone += PhoneTools.calendarRead + PhoneTools.calendarChange }
        if has(reminderWords) { phone += PhoneTools.reminders }
        if has(alarmWords) { phone += PhoneTools.alarms }
        if has(contactWords) { phone += PhoneTools.contacts }
        guard !phone.isEmpty else { return HelperTools.all }
        let math = patterns.dropFirst(5).contains { $0.firstMatch(in: text, range: range) != nil }
        return (math ? HelperTools.all : HelperTools.dates) + phone
    }
}
