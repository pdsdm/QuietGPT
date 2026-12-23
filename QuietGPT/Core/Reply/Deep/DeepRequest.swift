import Foundation

nonisolated struct DeepRequest: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case news
        case topic
    }

    var kind: Kind
    var question: String
    var language: String
    var searches: Bool
    var extended = false
    var covered: [String] = []
    var stories: [DeepStory] = []
    var told = ""
    var chart = false
    var table = false
    var quick = false
    var reference = false
    var rough = false
}

nonisolated enum DeepIntent {
    private static func compile(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let short = compile(#"\b(brief|briefly|in short|short answer|quick answer|in (one|a|two|three|\d+) (word|words|sentence|sentences|line|lines|bullet|bullets|points)|one word|yes or no|tl ?dr|breve|brevemente|en corto|respuesta corta|en (una|dos|tres|pocas|\d+) (palabra|palabras|frase|frases|linea|lineas|puntos)|si o no|rapidamente|breument|en (una|dues|tres|poques) (paraula|paraules|frase|frases|linia|linies)|en bref|en une phrase|kurz|in einem satz)\b"#)
    private static let quickFact = compile(#"^\W*((and|y|i|oye|hey|please|tell me|dime|sabes|do you know) )*((what|which) (is|was|s) the (capital|population|currency|height|area|distance|boiling point|melting point|age|phone|address|year|date|time|word|plural|name|symbol|flag|price|weather)|how (many|much|old|tall|far|big|long|deep|high|heavy)|when (was|is|did|does|were|will)|where (is|was|are|were)|who (is|was|s|wrote|painted|invented|discovered|won|directed|founded|sang|made)|(cual|quin|quina) (es|era) (la|el|l) ?(capital|poblacion|poblacio|moneda|altura|distancia|edad|edat|fecha|data|nombre|nom|simbolo|precio|preu|hora)|cuant[oa]s?|quant[a]?s?|cuando|quan|donde|on (es|esta)|quien (es|fue|era|escribio|pinto|invento|descubrio|gano|dirigio|fundo)|qui (es|va|era)|en que (ano|pais|ciudad)|a que hora|combien|quand|wann|wo ist|wer (ist|war))\b"#)
    private static let explains = compile(#"\b(why|how (do|does|did|can|could|to|is|are|was|were|come|should|would)|explain|what (is|are|was|were|does|do|did|causes|caused|happened|happens|if)|what s|tell me (more )?(about|everything)|teach me|learn|understand|overview|history of|difference|differences|compare|comparison|versus|vs|pros and cons|advantages|disadvantages|causes|consequences|impact|effects|role of|analy[sz]e|analysis|research|investigate|in depth|in detail|detailed|deep dive|best way|ways to|tips|guide|recommend|advice|ideas for|por que|como (funciona|funcionan|se|puedo|hacer|afecta|es|son|fue|era|surgio|empezo|llego|mejorar|aprender)|explica\w*|que (es|son|era|eran|fue|fueron|significa|paso|pasa|pasaria|causa|causo|opinas|diferencia|ventajas|sabes)|ha pasado|hablame|cuentame|ensename|quiero (saber|aprender|entender)|aprender|entender|historia de|diferencias?|compara\w*|ventajas|desventajas|causas|consecuencias|impacto|efectos|analiza\w*|analisis|investiga\w*|a fondo|en detalle|detalladamente|profundiza\w*|consejos|guia|mejor manera|formas de|recomienda\w*|per que|com (funciona|funcionen|es|puc|fer|va)|parla m|explica m|que es|vull (saber|aprendre|entendre)|historia (de|del)|avantatges|causes|consequencies|analitza|pourquoi|comment|explique\w*|qu est ce|warum|wie funktioniert|erklar\w*|was ist)\b"#)
    private static let long = compile(#"\b(in depth|deep dive|a fondo|a fons|exhaustiv\w*|en profundidad|full guide|guia completa|en detalle completo)\b|\b(write|make|create|generate|prepare|do|give|want|haz|hazme|hacer|hagas|crea|creame|genera|generame|prepara|preparame|escribe|escribeme|redacta|redactame|quiero|necesito|dame|fes|fes me|escriu|fais|ecris|mach|schreib)( (?!(para|for|to|como|how|que|sobre|about)\b)\w+){0,4} (pdf|report|article|essay|dossier|white paper|informe|articulo|ensayo|reportaje|assaig|rapport|bericht|aufsatz)\b|\b(haz|hazme|hacer|escribe|escribeme|redacta|redactame|prepara|preparame|fes me)( (un|el|mi|me))* trabajo (sobre|de|acerca)\b"#)
    private static let schoolwork = compile(#"^(\w+ ){0,3}(haz|hazme|hacer|escribe|escribeme|redacta|redactame|prepara|preparame)( (un|el|mi|me))* trabajo (sobre|acerca)\b"#)
    private static let reportRequest = compile(#"\b(write|make|create|generate|prepare|do|give|haz|hazme|hacer|hagas|crea|creame|genera|generame|prepara|preparame|escribe|escribeme|redacta|redactame|quiero|dame|fes|fes me|escriu|redacta|fais|ecris|mach|schreib)\b.*\b(pdf|report|article|essay|dossier|informe|articulo|ensayo|reportaje|documento|assaig|rapport|bericht)\b.*\b(about|on|of|sobre|acerca|de|del|que|with|con|sur|uber|zu)\b"#)
    private static let other = compile(#"\b(rewrite|draft|compose|translate|summari[sz]e (this|the following)|shorten|polish|proofread|rephrase|correct|make (this|it)|poem|story|email|mail|letter|message|caption|tweet|joke|recipe|code|function|script|regex|swift|python|javascript|sql|how do you say|escribeme|escribele|reescribe|traduce|traducir|traduccion|acorta|corrige|poema|cuento|correo|carta|mensaje|chiste|receta|codigo|funcion|como se dice|reescriu|tradueix|traduir|corregeix|conte|missatge|com es diu|acudit|recepta|codi|traduis|corrige|ubersetz\w*|you|your|ask me|one question at a time|eres|tu nombre|preguntame|quien te|i will paste|voy a pegar)\b"#)
    private static let secondPerson = compile(#"\b(who|what) are you\b|\b(are|can|do|did|will|would) you\b|\byour (name|privacy|model)\b"#)
    private static let sensitive = compile(#"\b(symptom\w*|disease|cancer|hiv|std|pregnan\w*|abortion|depress\w*|anxiety|suicid\w*|self harm|medication|dose|dosage|pill|drug|drugs|addict\w*|sex|sexual\w*|porn\w*|gay|lesbian|trans|divorce|lawsuit|arrested|sintoma\w*|enfermedad\w*|vih|its|embaraz\w*|aborto|depresion|ansiedad|suicid\w*|autolesi\w*|medicament\w*|dosis|pastilla\w*|droga\w*|adicc\w*|sexo|porno\w*|lesbiana|divorcio|demanda|detenid\w*|malaltia|malalties|embaras|avortament|depressio|ansietat|drogues|sexe|divorci)\b"#)
    private static let more = compile(#"^\W*((pero|but|vale|ok|okay|y|and|i|si|yes|no|please|por favor|oye|hey|can you|could you|puedes|podrias|pots) )*(dame|give me|quiero|i want|necesito|i need|dime|tell me|cuentame|explica\w*|explain|profundiza|amplia\w*|desarrolla\w*|expand|elaborate|go deeper|go on|continue|continua|sigue|investiga|research|dig|know|saber|vull|dona m|digues m|mas|more|mes|why|por que|per que|how|como|com|how so|por|what else|que mas)\b"#)
    private static let moreFiller: Set<String> = ["pero", "but", "vale", "ok", "okay", "y", "and", "i", "si", "yes", "no", "please", "por", "favor", "oye", "hey", "can", "could", "you", "puedes", "podrias", "pots", "dame", "give", "me", "quiero", "want", "necesito", "need", "dime", "tell", "cuentame", "explica", "explicame", "explicamelo", "explain", "profundiza", "amplia", "ampliame", "amplialo", "desarrolla", "desarrollalo", "expand", "elaborate", "go", "deeper", "on", "continue", "continua", "sigue", "investiga", "investigalo", "research", "dig", "know", "saber", "vull", "dona", "m", "digues", "mas", "more", "mes", "why", "que", "per", "how", "como", "com", "so", "what", "else", "info", "informacion", "information", "informacio", "detalle", "detalles", "details", "detail", "sobre", "about", "eso", "esto", "ello", "that", "this", "it", "them", "aixo", "a", "fondo", "fons", "in", "en", "depth", "de", "del", "la", "el", "los", "las", "lo", "the", "of", "to", "noticia", "noticias", "news", "story", "stories", "one", "ones", "cosas", "things", "todo", "todas", "everything", "each", "cada", "una", "uno", "un", "poco", "bit", "little", "mejor", "better", "bien", "is", "es", "son", "are", "with", "con", "un", "tema", "topic", "again", "otra", "vez", "te", "he", "pedido", "largo", "larga", "longer", "long", "completo", "completa", "full", "muy", "mucha", "mucho", "much", "respuesta", "answer"]
    private static let ordinals: [(Int, Set<String>)] = [
        (0, ["first", "1st", "primera", "primer", "primero", "1"]), (1, ["second", "2nd", "segunda", "segundo", "segona", "segon", "2"]),
        (2, ["third", "3rd", "tercera", "tercer", "tercero", "3"]), (3, ["fourth", "4th", "cuarta", "cuarto", "quarta", "quart", "4"]),
        (4, ["fifth", "5th", "quinta", "quinto", "cinquena", "cinque", "5"]), (5, ["sixth", "6th", "sexta", "sexto", "sisena", "sise", "6"]),
        (-1, ["last", "ultima", "ultimo", "darrera", "darrer"]),
    ]

    private static func has(_ expression: NSRegularExpression?, _ text: String) -> Bool {
        expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func request(_ prompt: String, history: [ChatTurn], autoSearch: Bool, forceSearch: Bool = false) -> DeepRequest? {
        guard var request = route(prompt, history: history, autoSearch: autoSearch, forceSearch: forceSearch) else { return nil }
        request.rough = request.kind == .topic && request.searches && Spelling.isRough(prompt)
        if request.kind == .topic, request.searches, !request.chart, !request.extended, !forceSearch { request.reference = isStable(request.question) }
        return request
    }

    private static let changing = compile(#"\b(proxim\w*|next|nuevo|nueva|new|mejor|mejores|millor|millors|best|top|compro|comprar|comprarme|buy|recom\w*|barat\w*|cheap\w*|precios?|prices?|preus?|euros?|dolar\w*|dollars?|20(2[4-9]|3\d)|mundial|champions|liga|elecciones|elections?|ranking|que pais(es)?|which countr(y|ies)|bitcoin|alquiler|salari\w*|sueldo\w*)\b"#)
    private static let advice = compile(#"^\W*(como (puedo|quito|limpio|hago|empiezo|se (hace|hacen|cocina|prepara|limpia|quita|arregla))|how (can|do|should) i|com (puc|es fa|faig)|ideas?|dame (ideas|consejos)|consejos|tips|hazme un (plan|itinerario)|receta)\b"#)

    static func isStable(_ question: String) -> Bool {
        let text = plain(question)
        if !has(advice, text), Encyclopedia.named(in: question, language: DeepLanguage.code(of: question, history: [])) != nil { return true }
        return !has(changing, text) && !has(advice, text) && !SearchIntent.changesOften(question) && !asksStatus(question) && !SearchIntent.asksFigure(question) && WorldBank.plan(for: question) == nil
    }

    private static let asking = compile(#"^\W*((y|i|and|oye|hey|dime|sabes|tell me|a|de|en|con|desde|hasta) )*(que|cual|cuales|quien|quienes|cuando|cuant[oa]s?|donde|como|por que|para que|what|which|who|whom|when|where|why|how|quin|quina|quins|quines|qui|quan|quant|quanta|quants|quantes|on|com|per que|resume|resumeme|summari[sz]e|diferencias?|differences?|es|son|is|are|do|does|did|existe|existen|tenemos|tiene|tienen|puede|pueden)\b"#)
    private static let keepsTools = compile(#"\b(tiempo (hace|hara|va)|el tiempo|weather|temps (fa|fara)|llover|llovera|temperatura (en|hoy)|presidente?|presidenta|primer ministr\w|prime minister|alcalde\w*|mayor|ceo|entrenador\w*|coach|horarios?|abiert[oa]s?|open)\b"#)

    private static func knowledge(_ prompt: String, text: String, language: String, isShort: Bool) -> DeepRequest? {
        guard has(asking, text), !has(other, text), !has(secondPerson, text), !has(keepsTools, text), !NewsFeedTool.asksNews(prompt), mayLeave(prompt), text.split(separator: " ").count >= 2 else { return nil }
        let isQuick = isShort || !has(meaning, text) && (has(quickFact, text) || !has(explains, text))
        return DeepRequest(kind: .topic, question: subject(of: prompt), language: language, searches: true, quick: isQuick)
    }

    private static let meaning = compile(#"\b(quien(es)? (es|son|fue|fueron|era|eran)|qui (es|era|va ser|fou)|who (is|was|were|are)|de que (trata|va)|quer(ia|er) decir|quiso decir|significa|significado|resume|resumeme|summari[sz]e|about|mean|means|meant|que vol dir|de que tracta)\b"#)

    private static let elliptical = compile(#"^\W*(y|i|and|e|et|und) (a |de |en |con |desde |hasta )?(que|cual|quien|cuando|cuant[oa]s?|donde|como|por que|what|who|when|where|why|how|quan|on|com|per que|qui)\b"#)

    private static func continued(_ prompt: String, text: String, history: [ChatTurn]) -> String? {
        guard has(elliptical, text), text.split(separator: " ").count <= 7, WikipediaSearchTool.name(in: prompt) == nil, let topic = origin(of: history) else { return nil }
        return "\(prompt.trimmingCharacters(in: CharacterSet(charactersIn: "¿?¡!. "))): \(topic)"
    }

    private static func route(_ original: String, history: [ChatTurn], autoSearch: Bool, forceSearch: Bool) -> DeepRequest? {
        let prompt = WorldBank.corrected(Spelling.corrected(original))
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = plain(trimmed)
        guard !trimmed.isEmpty, trimmed.count <= 400, !ToolRouter.needsTools(trimmed) else { return nil }
        let language = Spelling.isSlang(original) ? "es" : DeepLanguage.code(of: trimmed, history: history)
        if has(short, text) { return autoSearch ? knowledge(trimmed, text: text, language: language, isShort: true) : nil }
        if let request = chartRequest(trimmed, text: text, history: history, language: language, searches: autoSearch || forceSearch) { return request }
        if let follow = followUp(trimmed, text: text, history: history) {
            if !follow.more, let story = stories(in: history.last { $0.role == .assistant }?.text ?? "").first(where: { $0.title == follow.question }) {
                return DeepRequest(kind: .news, question: story.title, language: language, searches: autoSearch || forceSearch, extended: has(long, text), stories: [story], told: story.title)
            }
            let answer = follow.more ? history.last { $0.role == .assistant }?.text ?? "" : ""
            return DeepRequest(kind: follow.news ? .news : .topic, question: follow.question, language: language, searches: forceSearch || (autoSearch && mayLeave(follow.question)), extended: has(long, text), covered: follow.covered, stories: follow.news ? stories(in: answer) : [], told: answer)
        }
        let previous = history.last { $0.role == .user }?.text
        if let place = NewsFeedTool.followUp(trimmed, previous: previous) {
            return DeepRequest(kind: .news, question: place, language: DeepLanguage.code(of: previous ?? trimmed, history: []), searches: autoSearch || forceSearch)
        }
        if let merged = merged(trimmed, history: history), let base = merged.base, var request = request(base, history: [], autoSearch: autoSearch, forceSearch: forceSearch), request.kind == .topic, request.searches, !request.extended {
            request.question = request.chart ? cleaned(merged.question) : merged.question
            request.language = language
            return request
        }
        if NewsFeedTool.requestsHeadlines(trimmed) {
            return DeepRequest(kind: .news, question: trimmed, language: language, searches: autoSearch || forceSearch, extended: has(long, text))
        }
        if autoSearch, let whole = continued(trimmed, text: text, history: history), mayLeave(whole) {
            return DeepRequest(kind: .topic, question: whole, language: language, searches: true, quick: true)
        }
        let asksReport = has(reportRequest, text) || has(schoolwork, text)
        let asksWeb = forceSearch && !has(quickFact, text) && !NewsFeedTool.asksNews(trimmed)
        let asksFigure = SearchIntent.asksFigure(trimmed) && (autoSearch || forceSearch) && mayLeave(trimmed)
        let isFigure = asksFigure || WorldBank.plan(for: trimmed) != nil
        let isAsked = asksReport || (!has(other, text) && !has(secondPerson, text) && (isFigure || !has(quickFact, text)) && (isFigure || asksWeb || has(explains, text)))
        guard isAsked, asksReport || isFigure || asksWeb || text.split(separator: " ").count >= 3 else {
            return autoSearch ? knowledge(trimmed, text: text, language: language, isShort: false) : nil
        }
        return DeepRequest(kind: .topic, question: subject(of: trimmed), language: language, searches: forceSearch || (autoSearch && mayLeave(trimmed)), extended: has(long, text), quick: isFigure && has(quickFact, text) && !has(long, text))
    }

    private static let status = compile(#"\b(ha pasado|esta pasando|paso con|que tal|como (esta|estan|va|van|sigue|siguen|anda)|ultim[oa]s?|ahora|actual|actualmente|actualidad|reciente|recientes|novedades|hoy|esta semana|este mes|latest|recent|recently|currently|right now|now|today|this (week|month)|happened (to|with)|happening|going on|ha passat|com (esta|va)|darrer\w*|avui|ara|en ce moment|actuellement|aktuell\w*)\b"#)

    private static let chartWords = #"(grafic[oa]s?|grafics?|charts?|graphs?|graphiques?|diagramas?|diagrames?|diagramm\w*)"#
    private static let chartWord = compile(#"\b"# + chartWords + #"\b"#)
    private static let chartFiller: Set<String> = ["haz", "hazme", "hazlo", "make", "create", "crea", "creame", "draw", "dibuja", "dibujame", "show", "muestra", "muestrame", "ensename", "pon", "ponme", "pinta", "fes", "mostra", "genera", "generame", "for", "para", "linea", "lineas", "barras", "line", "bar", "datos", "data", "an", "unos", "unas", "les", "els", "ver", "see"]

    private static let tableWord = compile(#"\b(tablas?|taula|taules|tableaux?|tabellen?|data tables?|table of)\b(?! (de multiplicar|periodica|periodic))"#)
    private static let correction = #"(?i)^\W*(?:(?:no|pero|but|que|oye|hey|i|yo|ya|te|lo que|what)\b[\s,.:]*)*(?:he dicho|te he dicho|te dije|dije|digo|quer[ií]a decir|quise decir|me refer[ií]a a|me refiero a|he preguntado(?: por)?|he pedido|preguntaba por|i said|i meant|i mean|i asked(?: for| about)?|he dit|vull dir|em refereixo a)\b[\s,:]*"#

    private static func isChartFiller(_ word: String) -> Bool {
        moreFiller.contains(word) || chartFiller.contains(word) || word.range(of: "^(" + chartWords + "|tablas?|taula|tabla|table|tables|tableau|tabelle|o|or|u|hasta|hoy|today|until|now|ahora|avui)$", options: .regularExpression) != nil
    }

    private static func hasTopic(_ text: String) -> Bool {
        plain(text).split(separator: " ").map(String.init).contains { !isChartFiller($0) && year($0) == nil }
    }

    private static func isCorrection(_ prompt: String) -> Bool {
        prompt.range(of: correction, options: .regularExpression) != nil
    }

    static func cleaned(_ prompt: String) -> String {
        let text = prompt.replacingOccurrences(of: correction, with: "", options: .regularExpression)
        return WorldBank.corrected(withoutChartWords(hasTopic(text) ? text : prompt))
    }

    private static func chartRequest(_ prompt: String, text: String, history: [ChatTurn], language: String, searches: Bool) -> DeepRequest? {
        let earlier = history.filter { $0.role == .user }.map(\.text)
        let continues = isCorrection(prompt) && earlier.suffix(8).contains { has(chartWord, plain($0)) || has(tableWord, plain($0)) }
        let asksChart = has(chartWord, text) || continues
        let asksTable = has(tableWord, text)
        guard searches, asksChart || asksTable, !has(other, text), !has(long, text), !has(explains, text) || WorldBank.plan(for: cleaned(prompt), earliest: 1000) != nil else { return nil }
        let values = text.split(separator: " ").compactMap { Int($0) }.filter { !(1000...2100).contains($0) }
        guard values.isEmpty else { return nil }
        var question = hasTopic(prompt) ? cleaned(prompt) : origin(of: history)
        if !hasTopic(prompt), let base = question {
            let years = text.split(separator: " ").filter { year(String($0)) != nil }
            if !years.isEmpty { question = join(base, "desde " + years.joined(separator: " ")) }
        } else if continues, let base = question, !plain(base).split(separator: " ").contains(where: { year(String($0)) != nil }) {
            question = withRange(base, from: earlier)
        }
        guard let question, hasTopic(question), mayLeave(question) else { return nil }
        guard asksChart || WorldBank.plan(for: question, earliest: 1000) != nil || SearchIntent.asksFigure(question) else { return nil }
        return DeepRequest(kind: .topic, question: question, language: language, searches: true, chart: true, table: !asksChart)
    }

    private static func withRange(_ question: String, from earlier: [String]) -> String {
        let pattern = #"(?i)\b(?:desde|since|from|des de|depuis|seit|entre|between)\s+(?:(?:el|the|l)\s+)?(?:a[nñ]o\s+|any\s+|year\s+)?\d{4}(?:\s+(?:hasta|a|al|to|until|till|y|and|fins)\s+(?:(?:el|the)\s+)?(?:\d{4}|hoy|today|now|ahora|avui))?"#
        for text in earlier.suffix(8).reversed() {
            if let range = text.range(of: pattern, options: .regularExpression) { return question.trimmingCharacters(in: CharacterSet(charactersIn: "¿?¡!. ")) + " " + text[range] }
        }
        return question
    }

    static func withoutChartWords(_ prompt: String) -> String {
        let noun = #"(?:gr[aàá]fic(?:[oa]s?|s)?|charts?|graphs?|graphiques?|diagram\w*|tablas?|taul(?:a|es)|tableaux?|data tables?)"#
        let small = #"(?:un[oa]?s?|el|la|los|las|an?|the|some|en|in|con|with|como|as|este|ese|this|that)"#
        let verb = #"(?:dame|damelo|d[aá]melo|haz(?:me|lo)?|hacer(?:me)?|muestra(?:me)?|mu[eé]strame|mostrar(?:me)?|ense[ñn]a(?:me)?|ens[eé][ñn]ame|pon(?:me|lo)?|pinta(?:me)?|dibuja(?:me)?|crea(?:me)?|genera(?:me)?|quiero(?: ver)?|necesito|give me|show(?: me)?|make(?: me)?|draw(?: me)?|create|generate|i want|i need|fes(?:-me)?|mostra(?:'m)?|dona'?m)"#
        let link = #"(?:(?:de la|de los|de las|del|de|sobre|of|for|about|on|showing|the|la|el|los|las)\b|d['’])"#
        let pattern = "(?i)(?:\\b\(verb)\\s+)?(?:\\b\(small)\\s+)*\\b\(noun)\\b(?:\\s+(?:o|u|y|e|or|and|i)\\s+(?:\(small)\\s+)*\(noun)\\b)?(?:\\s+de (?:barras|l[ií]neas?)\\b)?(?:\\s+(?:con|with)\\b)?(?:\\s+\(link))*"
        guard let range = prompt.range(of: pattern, options: .regularExpression) else { return prompt }
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:?!¿¡"))
        let before = prompt[..<range.lowerBound].trimmingCharacters(in: edges)
        let after = prompt[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        let start = hasTopic(before) ? before.replacingOccurrences(of: #"(?i)[\s,]+(?:y|and|i|e|pero|but)$"#, with: "", options: .regularExpression) : ""
        let rest = [start, plain(after).isEmpty ? "" : after].filter { !$0.isEmpty }.joined(separator: " ")
        return hasTopic(rest) ? rest : prompt
    }

    private static let reason = compile(#"\b(why|por que|per que|explain|explica\w*|causas?|causes|reasons?|razon|razones|motivos?|pourquoi|warum)\b"#)

    static func asksReason(_ question: String) -> Bool {
        has(reason, plain(question))
    }

    static func asksStatus(_ question: String) -> Bool {
        has(status, plain(question))
    }

    private static let fragmentStart = #"^((y|e|and|i|et|und|pero|but|vale|ok|what about|how about|que tal|que hay de|en|in|para|for|solo|only|a|del?|of|desde|since) )+"#
    private static let notFragment = compile(#"\b(why|how|what is|what are|who|when|where|which|por que|como|que es|que son|quien|cuando|donde|cual|cuales|cuant[oa]s?|per que|com|qui|quan|on|quin|quina|explica\w*|explain|gracias|thanks|thank|gracies|merci|tu|tus|usted|you|your|yo|me|mi|my|adios|bye|hola|hello|hi|bien|mal|genial|perfecto|great|good|claro|luego|despues|then|entonces|es|son|is|are|tiene|has|puedes|can|quiero|dame|give|haz|make|escribe|write|traduce|translate)\b"#)
    private static let leading: Set<String> = ["el", "la", "los", "las", "the", "les", "els"]

    static func isFragment(_ prompt: String) -> Bool {
        let text = plain(prompt)
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty, words.count <= 6, prompt.count <= 60, !has(notFragment, text), !has(other, text), !ToolRouter.needsTools(prompt) else { return false }
        let rest = fragmentBody(text)
        guard !rest.isEmpty, rest.contains(where: { !moreFiller.contains($0) }) else { return false }
        if rest.allSatisfy({ year($0) != nil }) { return true }
        if rest.count < words.count { return true }
        return words.count <= 3 && WorldBank.isPlace(rest.joined(separator: " "))
    }

    private static func year(_ word: String) -> Int? {
        word.count == 4 ? Int(word).flatMap { (1900...2100).contains($0) ? $0 : nil } : nil
    }

    private static func fragmentBody(_ text: String) -> [String] {
        let rest = (text + " ").replacingOccurrences(of: fragmentStart, with: "", options: .regularExpression)
        return Array(rest.split(separator: " ").map(String.init).drop { leading.contains($0) })
    }

    private static func merged(_ prompt: String, history: [ChatTurn]) -> (question: String, base: String?)? {
        guard isFragment(prompt) else { return nil }
        var fragments = [prompt]
        for turn in history.reversed() where turn.role == .user {
            if isFragment(turn.text) {
                fragments.insert(turn.text, at: 0)
                continue
            }
            let base = String(turn.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
            guard plain(base).split(separator: " ").contains(where: { !moreFiller.contains(String($0)) }) else { continue }
            return (fragments.reduce(base) { join($0, $1) }, base)
        }
        return nil
    }

    static func contextual(_ prompt: String, history: [ChatTurn]) -> String {
        merged(prompt, history: history)?.question ?? prompt
    }

    private static func join(_ base: String, _ fragment: String) -> String {
        let body = fragmentBody(plain(fragment))
        var question = base.trimmingCharacters(in: CharacterSet(charactersIn: "¿?¡!. "))
        let years = body.filter { year($0) != nil }
        if !years.isEmpty {
            question = question.replacingOccurrences(of: #"\s*(?:\b(?:en|in|de|of|del|for|para|desde|since)\s+)?\b(?:19|20)\d{2}\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        }
        let shown = fragment.trimmingCharacters(in: CharacterSet(charactersIn: "¿?¡!., ")).split(whereSeparator: \.isWhitespace).map(String.init)
        let tail = shown.suffix(body.count).joined(separator: " ")
        let place = body.filter { year($0) == nil }.joined(separator: " ")
        if WorldBank.isPlace(place), let range = WorldBank.placeRange(in: question) {
            question.replaceSubrange(range, with: tail)
            return question
        }
        let placeEnd = #"\b(?:en|in)\s+(?:(?:la|el|los|las|the)\s+)?\p{Lu}[\p{L}'’-]+(?:\s+(?:(?:de|del|la|of)\s+)?\p{Lu}[\p{L}'’-]+)*$"#
        if !place.isEmpty, plain(fragment).range(of: #"\b(en|in)\b"#, options: .regularExpression) != nil, let range = question.range(of: placeEnd, options: .regularExpression) {
            question.replaceSubrange(range, with: "\(question[range].prefix(2)) \(tail)")
            return question
        }
        return question + " " + tail
    }

    static func mayLeave(_ question: String) -> Bool {
        SearchIntent.maySearch(question) && !has(sensitive, plain(question))
    }

    static func plain(_ prompt: String) -> String {
        ToolRouter.normalized(prompt).replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func subject(of prompt: String) -> String {
        let pattern = #"(?i)^\W*(?:(?:please|por favor|si us plau|can you|could you|puedes|podr[ií]as|quiero que|i want you to)\s+)*(?:me\s+)?(?:write|make|create|generate|prepare|give|do|haz(?:me)?|hagas|crea(?:me)?|genera(?:me)?|prepara(?:me)?|escribe(?:me)?|redacta(?:me)?|dame|quiero|fes(?:-me)?|escriu)\b.{0,40}?\b(?:pdf|report|article|essay|dossier|informe|art[ií]culo|ensayo|reportaje|documento|assaig)\b(?:\s+(?:muy\s+)?(?:completo|largo|detallado|detailed|long|full|en pdf|in pdf))*\s+(?:about|on|sobre|acerca de|de|del|of|que explique|que hable de)\s+"#
        guard let range = prompt.range(of: pattern, options: .regularExpression) else { return prompt }
        let rest = prompt[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.count >= 3 ? rest : prompt
    }

    private static func followUp(_ prompt: String, text: String, history: [ChatTurn]) -> (question: String, news: Bool, covered: [String], more: Bool)? {
        guard let answer = history.last(where: { $0.role == .assistant })?.text, !answer.isEmpty else { return nil }
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty, words.count <= 14 else { return nil }
        let titles = titles(in: answer)
        let listed = titles.isEmpty ? stories(in: answer).map(\.title) : []
        if listed.count > 1, words.count <= 12, has(more, text), let index = ordinals.first(where: { !$0.1.isDisjoint(with: words) })?.0 {
            let position = index < 0 ? listed.count - 1 : index
            if listed.indices.contains(position) { return (listed[position], false, [], false) }
        }
        if titles.count > 1, words.count <= 12, has(more, text) || words.count <= 4,
           let index = ordinals.first(where: { !$0.1.isDisjoint(with: words) })?.0 {
            let position = index < 0 ? titles.count - 1 : index
            if titles.indices.contains(position) { return (titles[position], false, [], false) }
        }
        let extra = words.filter { !moreFiller.contains($0) }
        if has(more, text), !extra.isEmpty, titles.count > 1 {
            let match = titles.map { title in
                let stems = DeepText.stems(title)
                return (title, extra.filter { word in stems.contains(String(word.prefix(6))) }.count)
            }.max { $0.1 < $1.1 }
            if let match, match.1 > 0, match.1 * 2 >= extra.count { return (match.0, false, [], false) }
        }
        guard has(more, text), extra.isEmpty, let origin = origin(of: history) else { return nil }
        let news = NewsFeedTool.requestsHeadlines(origin)
        let why = has(compile(#"\b(why|por que|per que)\b"#), text)
        return (why && !news ? "\(prompt.trimmingCharacters(in: .punctuationCharacters)): \(origin)" : origin, news, news ? [] : titles, true)
    }

    private static func origin(of history: [ChatTurn]) -> String? {
        history.reversed().first { turn in
            guard turn.role == .user else { return false }
            return hasTopic(turn.text.replacingOccurrences(of: correction, with: "", options: .regularExpression))
        }.map { turn in
            let text = Spelling.corrected(String(turn.text.prefix(300)))
            let topic = has(chartWord, plain(text)) || has(tableWord, plain(text)) || isCorrection(text) ? cleaned(text) : subject(of: text)
            let asked = history.filter { $0.role == .user }.map(\.text)
            return isCorrection(text) ? withRange(topic, from: asked) : topic
        }
    }

    static func stories(in answer: String) -> [DeepStory] {
        let headed = answer.components(separatedBy: "\n").compactMap { line -> DeepStory? in
            guard let match = line.wholeMatch(of: /\s*(?:#{2,3} |\*\*)\[((?:\\.|[^\]])*)\]\((https:[^)\s]+)\)(?:\*\*)?\s*/), let url = URL(string: String(match.2)) else { return nil }
            return DeepStory(title: String(match.1).replacingOccurrences(of: "\\", with: ""), url: url)
        }
        if !headed.isEmpty { return headed }
        return answer.components(separatedBy: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: /\s*\d+\. \[((?:\\.|[^\]])*)\]\((https:[^)\s]+)\).*/), let url = URL(string: String(match.2)) else { return nil }
            return DeepStory(title: String(match.1).replacingOccurrences(of: "\\", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "… ")), url: url)
        }
    }

    static func titles(in answer: String) -> [String] {
        answer.components(separatedBy: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            var title: String
            if trimmed.hasPrefix("## ") || trimmed.hasPrefix("### ") {
                title = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("**["), trimmed.hasSuffix("**") {
                title = trimmed
            } else {
                return nil
            }
            title = title.replacingOccurrences(of: #"\[((?:\\.|[^\]])*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "\\", with: "")
            return DeepLanguage.isSourcesTitle(title) || title.isEmpty ? nil : title
        }
    }
}

nonisolated enum DeepLanguage {
    static let supported: Set<String> = ["en", "es", "ca", "fr", "de", "it", "pt"]

    static func code(of prompt: String, history: [ChatTurn]) -> String {
        let texts = [prompt] + history.reversed().filter { $0.role == .user }.map(\.text)
        for text in texts where text.filter(\.isLetter).count >= 8 {
            if TextLanguage.isCatalan(text) { return "ca" }
            return WikipediaSearchTool.language(of: text)
        }
        return WikipediaSearchTool.language(of: prompt)
    }

    static func name(_ code: String) -> String {
        ["en": "English", "es": "Spanish", "ca": "Catalan", "fr": "French", "de": "German", "it": "Italian", "pt": "Portuguese"][code] ?? TextLanguage.name(of: code) ?? "English"
    }

    static func isSourcesTitle(_ title: String) -> Bool {
        ["sources", "fuentes", "fonts", "quellen", "fonti", "fontes"].contains(title.lowercased())
    }

    static func sources(_ code: String) -> String {
        ["es": "Fuentes", "ca": "Fonts", "fr": "Sources", "de": "Quellen", "it": "Fonti", "pt": "Fontes"][code] ?? "Sources"
    }

    static func sections(_ code: String) -> [String] {
        switch code {
        case "es": ["Contexto y origen", "Cómo funciona en detalle", "Las causas principales", "Consecuencias y efectos", "Ejemplos concretos", "Debates y dudas abiertas", "Situación actual"]
        case "ca": ["Context i origen", "Com funciona en detall", "Les causes principals", "Conseqüències i efectes", "Exemples concrets", "Debats i dubtes oberts", "Situació actual"]
        case "fr": ["Contexte et origine", "Le fonctionnement en détail", "Les causes principales", "Conséquences et effets", "Exemples concrets", "Débats et questions ouvertes", "Situation actuelle"]
        case "de": ["Hintergrund und Ursprung", "Wie es im Detail funktioniert", "Die wichtigsten Ursachen", "Folgen und Wirkungen", "Konkrete Beispiele", "Debatten und offene Fragen", "Aktuelle Lage"]
        default: ["Background and origin", "How it works in detail", "The main causes", "Consequences and effects", "Concrete examples", "Debates and open questions", "Where things stand now"]
        }
    }

    static func offline(_ code: String) -> String {
        switch code {
        case "es": "Respuesta escrita sin buscar en internet. Comprueba los datos importantes."
        case "ca": "Resposta escrita sense buscar a internet. Comprova les dades importants."
        case "fr": "Réponse écrite sans recherche sur internet. Vérifie les données importantes."
        case "de": "Diese Antwort entstand ohne Suche im Internet. Prüfe wichtige Angaben."
        default: "Written without a web search. Check important facts."
        }
    }

    static func limited(_ code: String) -> String {
        switch code {
        case "es": "La búsqueda gratuita ha llegado a su límite de hoy. Esta respuesta usa menos fuentes y puede no tener datos recientes."
        case "ca": "La cerca gratuïta ha arribat al límit d'avui. Aquesta resposta fa servir menys fonts i pot no tenir dades recents."
        case "fr": "La recherche gratuite a atteint sa limite du jour. Cette réponse utilise moins de sources et peut manquer de données récentes."
        case "de": "Die kostenlose Suche hat ihr Tageslimit erreicht. Diese Antwort nutzt weniger Quellen und enthält vielleicht keine aktuellen Daten."
        default: "The free search has reached its limit for today. This answer uses fewer sources and may not have recent data."
        }
    }

    static func unsearched(_ code: String) -> String {
        switch code {
        case "es": "No he podido buscar esto ahora, y es un dato que cambia. Prueba otra vez en unos minutos."
        case "ca": "No he pogut buscar això ara, i és una dada que canvia. Torna-ho a provar d'aquí a uns minuts."
        case "fr": "Je n'ai pas pu chercher cela maintenant, et cette information change. Réessaie dans quelques minutes."
        case "de": "Ich konnte das gerade nicht suchen, und diese Angabe ändert sich. Versuche es in ein paar Minuten noch einmal."
        default: "I could not search for this now, and it is a fact that changes. Try again in a few minutes."
        }
    }

    static func unread(_ code: String) -> String {
        switch code {
        case "es": "No he podido abrir esta noticia. Puedes leerla aquí:"
        case "ca": "No he pogut obrir aquesta notícia. La pots llegir aquí:"
        case "fr": "Je n'ai pas pu ouvrir cet article. Tu peux le lire ici :"
        case "de": "Ich konnte diesen Artikel nicht öffnen. Du kannst ihn hier lesen:"
        default: "I could not open this story. You can read it here:"
        }
    }

    static func noChart(_ code: String) -> String {
        switch code {
        case "es": "No he encontrado datos fiables para dibujar este gráfico."
        case "ca": "No he trobat dades fiables per dibuixar aquest gràfic."
        case "fr": "Je n'ai pas trouvé de données fiables pour tracer ce graphique."
        case "de": "Ich habe keine verlässlichen Daten für dieses Diagramm gefunden."
        default: "I found no reliable data to draw this chart."
        }
    }

    static func noYear(_ year: Int, last: Int, _ code: String) -> String {
        switch code {
        case "es": "Todavía no hay un dato oficial de \(year) en esta serie. El último es de \(last)."
        case "ca": "Encara no hi ha una dada oficial de \(year) en aquesta sèrie. L'última és de \(last)."
        case "fr": "Il n'y a pas encore de donnée officielle pour \(year) dans cette série. La dernière est de \(last)."
        case "de": "Für \(year) gibt es in dieser Reihe noch keinen offiziellen Wert. Der letzte ist von \(last)."
        default: "There is no official figure for \(year) in this series yet. The latest is from \(last)."
        }
    }

    static func noNews(_ code: String) -> String {
        switch code {
        case "es": "No he encontrado noticias recientes sobre este tema. Estas son las noticias principales."
        case "ca": "No he trobat notícies recents sobre aquest tema. Aquestes són les notícies principals."
        case "fr": "Je n'ai pas trouvé d'actualité récente sur ce sujet. Voici les principales nouvelles."
        case "de": "Ich habe keine aktuellen Nachrichten zu diesem Thema gefunden. Das sind die wichtigsten Nachrichten."
        default: "I found no recent news on this topic. These are the main stories."
        }
    }
}
