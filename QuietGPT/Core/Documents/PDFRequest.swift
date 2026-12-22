import Foundation

nonisolated enum PDFRequest: Equatable, Sendable {
    case topic(String)
    case previous

    static func detect(_ prompt: String) -> PDFRequest? {
        var source = Array(prompt)
        while let last = source.last, folded(last) == " " { source.removeLast() }
        source.removeFirst(source.prefix { folded($0) == " " && $0 != "@" }.count)
        guard !source.isEmpty, source.count <= 600 else { return nil }
        let text = String(source.map(folded))
        guard has(mention, String(source)) == false, has(pdf, text), !has(question, text), !has(reads, text) else { return nil }
        if conversions.contains(where: { has($0, text) }) { return .previous }
        for expression in topics {
            guard let range = capture(expression, in: text) else { continue }
            let topic = trimmed(String(source[range]))
            guard topic.count >= 2 else { continue }
            return has(reference, String(topic.map(folded))) ? .previous : .topic(topic)
        }
        return nil
    }

    static func question(in prompt: String) -> String {
        if case .topic(let topic) = detect(prompt) { return topic }
        return prompt
    }

    static func isRefusal(_ reply: String) -> Bool {
        let text = String(reply.prefix(220).map(folded))
        return SearchIntent.saysNoAccess(reply) || reply.count < 400 && has(refusal, text)
    }

    private static let polite = #"(?:(?:please|pls|por favor|porfa|si us plau|ok|okay|vale|hey|oye|hola|now|ahora|ara|and|y|i|then|luego|quiero|i want to|i need to|i d like to|vull|can you|could you|would you|will you|i want you to|i d like you to|puedes|podrias|me puedes|me podrias|quiero que|quiero que me|necesito que|pots|podries|vull que|em pots|s il te plait|bitte|kannst du|peux tu|pourrais tu) )*"#
    private static let ending = #"(?: (?:please|pls|por favor|porfa|si us plau|now|ahora|ara|thanks|thank you|gracias|gracies|bitte|merci|s il te plait|for me|para mi|per a mi))*$"#
    private static let make = #"(?:me lo |em |me )?(?:make|create|generate|write|prepare|build|produce|give|do|draft|send|i want|i need|i d like|let s make|let s do|haz|hazme|haces|hagas|hacer|hacerme|crea|creame|crees|crear|crearme|genera|generame|generes|generar|generarme|prepara|preparame|prepares|preparar|prepararme|escribe|escribeme|escribas|escribir|escribirme|redacta|redactame|redactes|redactar|redactarme|elabora|elaborame|elaborar|quiero|quisiera|necesito|dame|das|darme|montame|ponme|manda|mandame|enviame|fes|fes me|facis|fer|fer me|escriu|escriu me|redacta m|genera m|prepara m|crea m|vull|necessito|dona m|donam|fais|fais moi|cree|cree moi|ecris|ecris moi|redige|genere|genere moi|prepare moi|donne moi|je veux|mach|mach mir|erstelle|erstelle mir|erstell mir|schreib|schreib mir|schreibe|gib mir|ich mochte|ich will)"#
    private static let between = links(#"me|us|a|an|un|una|uno|one|the|el|la|al|another|otro|otra|un altre|new|nuevo|nou|nice|good|great|buen|buena|bonito|bon|long|longer|short|quick|brief|full|complete|detailed|professional|proper|largo|larga|corto|corta|breve|completo|completa|detallado|detallada|profesional|llarg|curt|complet|detallat|muy|very|molt|document|documento|doc|archivo|file|fichero|arxiu|article|articulo|report|informe|essay|ensayo|assaig|reportaje|dossier|guide|guia|rapport|bericht|ein|eine|einen|une|in|en|as|com|como|im|als|formato|format|daraus|davon"#)
    private static let wider = links(#"me|us|a|an|un|una|the|el|la|short|brief|long|full|complete|detailed|breve|corto|largo|completo|detallado|summary|resumen|resum|resume|presentation|presentacion|list|lista|in|en|as|como|formato|format"#)
    private static let target = #"(?: (?:in|into|to|as|a|al|en|como|com|au|zu|als|im|sous))+(?: (?:a|an|un|une|ein|eine|einen|the|el|new|nuevo|formato|format|archivo|file|fichero|arxiu|fitxer|documento|document|de|d|del|tipo))* pdf(?: (?:format|file|document|datei))?"#
    private static let refer = #"(?:it|this|that|these|those|them|all (?:of )?(?:this|that|it)|everything|(?:the |this |that |your |its |my )?(?:whole |last |latest |previous |full |entire )?(?:answer|reply|response|message|chat|conversation|text|explanation)|what you (?:just )?(?:said|wrote|told me)|the (?:above|last|previous)(?: one)?|esto|eso|ello|aquello|todo|todo (?:esto|eso|ello)|(?:el|ese|este|ese mismo|este mismo) (?:tema|asunto)|(?:todo )?lo (?:anterior|ultimo|de arriba|de antes)|(?:todo )?lo que (?:me )?(?:has|acabas de) \w+|(?:la|el|tu|esta|este|esa|ese|toda la|todo el)(?: ultima| ultimo)? (?:respuesta|mensaje|chat|conversacion|texto|explicacion)(?: anterior)?|aixo|allo|tot aixo|(?:tot )?el que (?:m )?has \w+|(?:la|el|aquesta|aquest)(?: teva| darrera| ultima)? (?:resposta|missatge|xat|conversa|text|explicacio)(?: anterior)?|ca|cela|tout ca|(?:la|ta|cette) (?:derniere )?reponse|das|dies|alles|(?:die|deine) (?:letzte )?antwort)"#
    private static let clitic = #"(?:pasalo|pasala|pasamelo|pasamela|pasarlo|pasarla|pasarmelo|pasame|pasar|pasa|pases|conviertelo|conviertela|conviertemelo|convertirlo|convertirla|convierte|conviertas|convertir|exportalo|exportala|exportamelo|exportarlo|exporta|exportar|guardalo|guardala|guardamelo|guardarlo|guarda|guardar|ponlo|ponla|ponmelo|ponmela|ponerlo|ponme|pon|metelo|mete|transformalo|transforma|descargalo|descargarlo|hazlo|hazla|hazmelo|hazmela|hacerlo|hacermelo|damelo|damela|darmelo|quierolo|lo quiero|la quiero|lo necesito|mandamelo|enviamelo|escribelo|escribemelo|passa ho|passa m ho|passar ho|passa|converteix ho|converteix|convertir ho|exporta ho|desa ho|desa|guarda ho|posa ho|posa m ho|posa|transforma ho|fes ho|fes m ho|ho vull|dona m ho|convert|convierteme|turn|transform|export|save|put|make|get|give me|give|download|i want|i need|i d like|do|send me|send|mets|mets le|convertis|convertis le|exporte|exporte le|transforme|konvertiere|wandle|exportiere|speichere|mach|mach mir)"#

    private static let pdf = compile(#"\bpdf\b"#)
    private static let mention = compile(#"@\S|\.pdf\b|https?://"#)
    private static let question = compile(#"^(?:(?:hey|oye|hola|and|y|i|ok|vale|but|pero) )*(?:how|what|why|which|where|who|when|is|are|does|did|do (?:i|you)|should i|can i|could i|may i|como|que (?:es|son|dice|pone|significa|hay|contiene)|por que|cual|cuales|donde|quien|cuando|cuanto|cuantas|cuantos|se puede|puedo|podria yo|com (?:es|puc|es fa|edito|faig|obro)|quin|quina|per que|on|qui|quan|puc|es pot|comment|pourquoi|qu est|quel|quelle|puis je|wie|was|warum|welche|wo|wer|kann ich)\b"#)
    private static let reads = compile(#"\b(?:this|that|these|my|your|este|ese|estos|esos|mi|mis|tu|aquest|aquell|el meu|ce|mon|dieses|diese|mein|meinem|attached|adjunto|adjunt|each|every|cada) pdf\b|\bpdf (?:reader|viewer|editor|lector|adjunto|attached)\b|\b(?:open|read|edit|sign|merge|split|compress|unlock|translate|find|search|delete|print|abre|abrir|lee|leer|leeme|edita|editar|firma|firmar|une|unir|comprime|comprimir|traduce|traducir|busca|buscar|buscame|encuentra|encontrar|borra|borrar|imprime|imprimir|obre|obrir|llegeix|llegir|signa|tradueix|cerca|troba|esborra|ouvre|lis|traduis|offne|lies)(?: \w+){0,3} pdf\b|\bfrom (?:the|a) pdf\b"#)
    private static let reference = compile("^ *(?:of |de |d )?\(refer)\(ending)")
    private static let refusal = compile(#"^\W*(?:(?:i m |i am )?(?:sorry|afraid)|unfortunately|i (?:can t|cannot|can not|am not able|m not able|am unable|m unable|won t|would rather not)|lo siento|lamento|perdona|no puedo|ho sento|em sap greu|no puc|desole|je suis desole|je ne peux pas|es tut mir leid|leider|ich kann)\b"#)

    private static let conversions = [
        "^\(polite)\(clitic)(?: \(refer))?\(target)\(ending)",
        "^\(polite)\(clitic) (?:the|that|this|la|el|esa|ese|esta|este|los|las|aquesta|aquest) (?!file\\b|files\\b|archivo\\b|documento\\b|document\\b|arxiu\\b|foto\\b|fotos\\b|photo\\b|photos\\b|imagen\\b|image\\b|web\\b|pagina\\b|page\\b|word\\b|excel\\b)\\w+\(target)\(ending)",
        "^\(polite)(?:\(make)\(between) )?(?:(?:a|the|un|el|ein|une|one|otro|another) )?pdf(?: (?:format|file|document|version))?(?: (?:of|from|with|out of|about|on|de|del|con|sobre|a partir de|amb|d|du|avec|sur|von|mit|aus|uber) \(refer))?(?: (?:for|to|para|per|pour|fur) (?:my|mi|el|la|share|send|print|compartir|enviar|imprimir|download|descargar)\\b.*)?\(ending)",
        "^\(polite)(?:hazlo|hazmelo|make it|make that|fes ho) pdf\(ending)",
        "^\(polite)(?:\(refer) )?(?:in|en|as|to|a|como|com|als)(?: (?:a|un|une|ein))? pdf\(ending)",
    ].map(compile)

    private static let topics = [
        "^\(polite)\(make)(?:\(between)|\(wider)) ?pdf\\b(?: .{0,40}?)?? (?:about|on|regarding|explaining|that explains|that covers|covering|sobre|acerca del|acerca de|respecto a|explicando|que explique|que expliques|que hable del|que hable de|que trate de|que trate sobre|que expliqui|que parli de|sur|uber|zum thema) (.+)$",
        "^\(polite)(?:(?:a|an|un|ein|une) )?pdf (?:about|on|sobre|acerca de|sur|uber) (.+)$",
        "^\(polite)\(make)\(between) ?pdf (?:of|with|de la|de|del|con|amb|d|du|avec|von|mit|zu) (.+)$",
        "^\(polite)(\(produce)\\b.+?)(?:,| )+(?:and|y|i|then|et|und)(?: then| luego| despues)? (?:\(make)\(between) ?pdf|\(clitic)(?: \(refer))?\(target))(?: (?:with|of|from|about|con|de|amb|d) \(refer))?\(ending)",
        "^\(polite)(\(produce)\\b.+?)\(target)\(ending)",
    ].map(compile)

    private static let produce = #"(?:(?:me )?(?:write|make|create|explain|summari[sz]e|research|investigate|tell me|compare|describe|analy[sz]e|give me|prepare|list|generate|draft|plan|teach me|find|find out|look up|search|search for|busca\w*|escribe\w*|redacta\w*|explica\w*|resume\w*|investiga\w*|cuentame|hablame|compara\w*|describe\w*|analiza\w*|dame|haz|hazme|prepara\w*|crea\w*|genera\w*|elabora\w*|quiero|necesito|ensename|escriu\w*|resumeix\w*|parla m|analitza\w*|fes|fes me|dona m|vull|ecris|explique\w*|fais|schreib\w*|erklar\w*))"#

    private static func links(_ words: String) -> String {
        "(?: (?:\(words))){0,7}"
    }

    private static func compile(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern.replacingOccurrences(of: " ", with: "[ ]+"), options: [.caseInsensitive])
    }

    private static func has(_ expression: NSRegularExpression?, _ text: String) -> Bool {
        expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func capture(_ expression: NSRegularExpression?, in text: String) -> Range<Int>? {
        guard let match = expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text) else { return nil }
        return text.distance(from: text.startIndex, to: range.lowerBound)..<text.distance(from: text.startIndex, to: range.upperBound)
    }

    private static func folded(_ character: Character) -> Character {
        let plain = String(character).folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        guard plain.count == 1, let first = plain.first, first.isLetter || first.isNumber else { return " " }
        return first
    }

    private static func trimmed(_ topic: String) -> String {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:!¡\"“”«»"))
        let tail = #"(?i)[\s,.;:!]+(?:please|pls|por favor|porfa|si us plau|thanks|thank you|gracias|gr[aà]cies|bitte|merci|s['’]il te pla[iî]t)[\s.!]*$"#
        return topic.trimmingCharacters(in: edges).replacingOccurrences(of: tail, with: "", options: .regularExpression).trimmingCharacters(in: edges)
    }
}
