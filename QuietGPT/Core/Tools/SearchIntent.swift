import Foundation

nonisolated enum SearchIntent {
    static let pasteLength = 200
    static let settledCharacters = 140

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }

    private static let personal = compile([
        #"\b(my|mine|our|mi|mis|mio|mia|nuestro|nuestra|nuestros|nuestras|meu|meva|meus|meves|nostre|nostra|nostres|unser|unsere|mein|meine|meinem|meinen|meiner)\b"#,
        #"\b(mon|ma|mes) (compte|rendez|contacts|rappels|messages|mails|notes|agenda|calendrier|alarmes)\b"#,
        #"\b(i am|i m|i have|i ve|i live|do i|am i|can i|should i|tengo|estoy|vivo|me llamo|tinc|estic|visc|j ai|je suis|ich habe|ich bin)\b"#,
        #"\b(calendar|calendario|calendari|calendrier|kalender|agenda|reminder|reminders|remind|recordatorio|recordatorios|recordatori|recordatoris|recuerdame|recordam|rappel|rappelle|contact|contacts|contacto|contactos|contacte|contactes|alarm|alarms|alarma|alarmas|alarmes|timer|temporizador|temporitzador|password|contrasena|contrasenya|inbox)\b"#,
        #"\b(donde|cuando|cuant[oa]s?|cual|con quien|para quien|en que \w+|que \w+)( \w+)? (trabaje|estudie|pague|gaste|compre|contrate|vivi|naci|empece)\b|\b(donde|cuando) firme\b"#,
        #"\b(donde|en que \w+) trabajo( yo| ahora| actualmente| ahora mismo| hoy)?\W*$|\bon treballo\b|\b(donde|en que empresa|on|a quina empresa) (estaba|trabajaba|treballava) (yo\b|jo\b|(en |el ){1,2}\d{4}\W*$)"#,
        #"\b(he|hemos) (trabajado|estudiado|pagado|firmado|cobrado|vivido|comprado|contratado|gastado)\b"#,
        #"\b(vaig|he|hem) (treballar|treballat|estudiar|estudiat|pagar|pagat|signar|signat|cobrar|cobrat|viure|viscut|comprar|comprat|gastar|gastat|neixer|nascut)\b"#,
        #"\b(me|em) (costo|costaron|cobraron|pagaron|va costar|van (costar|cobrar|pagar)|(ha|han) (costado|cobrado|pagado|costat|cobrat|pagat))\b"#,
        #"\bdid i (work|study|pay|sign|earn|spend|buy|live|rent|start|finish)\b|\bi (worked|studied|paid|signed|earned|spent|bought|lived|rented)\b|\bwas i (born|working|paid|living|studying)\b|\b(habe ich|ai je)\b"#,
        #"[a-z0-9._+-]+@[a-z0-9-]+\.[a-z]{2,}|\d{7,}"#,
    ])

    private static let requests = compile([
        #"^\W*((please|pls|hey|oye|hola|por favor|porfa|can you|could you|puedes|podrias|pots|podries|si us plau) )*(search (for|the web|the internet|online)|google (it|for|who|what|when|where|how)|googlea\w*|googleja\w*|(look up|look it up|check|find)\b.*\b(online|on the web|on the internet)|(busca|buscar|buscame|buscalo|mira|miralo|consulta|consultalo|averigua|comprueba|compruebalo)( me)? (en|por) (internet|la web|google|la red)|busca (informacion|info) (sobre|de|acerca)|(cerca|busca|mira|consulta)( ho)? (a|per|en) (internet|google|la web|la xarxa)|(cherche|recherche)( moi)? (sur|en) (internet|le web|google|ligne)|(such|suche)( mir)? (im internet|im web|online|bei google|nach))\b"#,
        #"\b(search (the web|the internet|online)|look it up|(busca|miralo|buscalo) en (internet|google)|googlealo|busca ho a internet)\W*$"#,
    ])

    private static let openingHours = compile([
        #"\b(opening hours|opening times|what time (does|do|will) .{1,40}\b(open|close|opens|closes)|(is|are) .{1,30}\bopen (today|now|tonight|on))\b"#,
        #"\b(horarios? (de apertura|del? (la |el )?(museo|tienda|farmacia|supermercado|biblioteca|piscina|banco|restaurante))|a que hora (abre|abren|cierra|cierran)|esta abiert[oa]|estan abiert[oa]s)\b"#,
        #"\b(horaris? (d obertura|de la |del |de l )|a quina hora (obre|obren|tanca|tanquen)|esta obert[a]?)\b"#,
        #"\b(horaires d ouverture|offnungszeiten)\b"#,
    ])

    private static let excluded = compile([
        #"\b(write|rewrite|draft|compose|translate|summari[sz]e|shorten|polish|proofread|rephrase|correct|improve|make (this|it)|poem|story|essay|email|letter|message|how do you say)\b"#,
        #"\b(escribe|escribeme|escribele|redacta|reescribe|traduce|traducir|traduccion|resume|resumeme|resumir|acorta|corrige|mejora|poema|cuento|correo|carta|mensaje|como se dice)\b"#,
        #"\b(escriu|reescriu|tradueix|traduir|resumeix|corregeix|millora|conte|missatge|com es diu|ecris|redige|traduis|corrige|schreib|schreibe|ubersetze|ubersetz|zusammenfassen)\b"#,
        #"\b(code|codigo|codi|swift|python|javascript|function|funcion|funcio)\b"#,
        #"\b(war|guerra|battle|batalla|vale la pena)\b"#,
        #"\d+([.,]\d+)?\s*(€|\$|eur\b|euros\b|dollars\b|usd\b)"#,
    ])

    private static let current = compile([
        #"\b(price of|prices of|stock price|share price|how much (does|do) .{1,40}\bcost|(bitcoin|btc|ethereum|gold|oil|petrol|gas|tesla|apple|nvidia) (price|value|stock))\b"#,
        #"\b(precios? (de|del)|cuanto (cuesta|cuestan|vale|valen|esta el|esta la)|a cuanto (esta|cotiza)|cotizacion)\b"#,
        #"\b(preus? (de |del |d )|quant (costa|costen|val|valen)|a quant (esta|va)|cotitzacio|prix (de|du|d )|combien (coute|vaut)|preis (von|fur|des)|was kostet|wie viel kostet|aktienkurs)"#,
        #"\b(exchange rate|tipo de cambio|cambio del? (euro|dolar|libra|yen)|tipus de canvi|taux de change|wechselkurs)\b"#,
        #"\b(bitcoin|btc|ethereum|ibex|nasdaq|dow jones|euribor|euro|dollar|dolar|libra|pound)\b.*\b(today|now|hoy|ahora|avui|aujourd hui|heute)\b"#,
        #"\b(what s|what is|how s|how is) the weather\b|\bweather (in|for|at|today|tomorrow|tonight|this week|this weekend|forecast)\b|\b(will it|is it going to) rain\b|\bis it raining\b"#,
        #"\b(que tiempo (hace|hara|va a hacer)|el tiempo (en|hoy|manana)|va a llover|llovera|esta lloviendo|pronostico del tiempo|prevision del tiempo|temperatura (en|hoy|ahora))\b"#,
        #"\b(quin temps (fa|fara)|el temps (a|d avui|avui|dema)|plour[a]|esta plovent|quel temps|meteo|il va pleuvoir|wie ist das wetter|wetter (in|heute|morgen)|regnet es)\b"#,
        #"\b(who won|who is winning|who s winning|score of|league table|next (match|game)|when (do|does) .{1,30}\bplay( next)?\W*$)\b"#,
        #"\b(quien (gano|ha ganado|va ganando)|(como|com) (va|quedo|ha quedado|ha quedat|va quedar) (el|la) (partido|liga|champions|mundial|carrera|tour|partit|lliga|cursa|barca|madrid)|resultados? (de|del) (el |la )?(partido|liga|champions|carrera)|clasificacion (de|del)|proximo partido|cuando juega)\b"#,
        #"\b(qui (ha )?guanya(t)?|resultats? (del |de la )(partit|lliga|champions|cursa)|quan juga|proxim partit|qui a gagne|wer hat gewonnen)\b"#,
        #"\b(election results|resultados? (de las )?elecciones|resultats? (de les )?eleccions|encuestas electorales|(next|proximas|properes) (election|elecciones|eleccions))\b"#,
        #"\bwho (is|s) (the )?((current|new) )?(president|prime minister|mayor|pope|king|queen|ceo|chancellor|governor|secretary general|champion)\b|\bwho s the (president|prime minister|mayor|pope|king|ceo)\b"#,
        #"\bquien es (el |la )?((actual|nuevo|nueva) )?(presidente|presidenta|primer ministro|primera ministra|alcalde|alcaldesa|papa|rey|reina|ceo|director general|canciller|ministro|ministra|entrenador|campeon)\b"#,
        #"\b(qui es (el |la |l )?((actual|nou|nova) )?(president|presidenta|primer ministre|alcalde|alcaldessa|papa|rei|reina|conseller|entrenador)|qui est le (president|premier ministre|maire)|wer ist (der|die) ((aktuelle|neue) )?(prasident|bundeskanzler|kanzler|burgermeister))\b"#,
        #"\b(release date|when (does|will|is) .{1,40}\b(come out|coming out|be released|release)|cuando (sale|saldra|se estrena|estrenan)|fecha de (lanzamiento|estreno|salida)|quan (surt|sortira|s estrena)|data (de llancament|d estrena)|quand sort|wann erscheint)\b"#,
        #"\b(what s|what is|what are|whats) the (latest|newest|current)\b|\b(latest|newest) (version|model|iphone|news|release|update|season|episode|album|movie|film)\b"#,
        #"\b(ultima|ultimo|darrera|darrer) (version|modelo|model|temporada|capitulo|episodio|capitol|disco|pelicula|actualizacion|actualitzacio|iphone)\b"#,
        #"\b(currently|right now|actualmente|ahora mismo|actualment|ara mateix|en este momento)\b"#,
        #"\bresultados? del? (el |la )?(fc )?(barca|barcelona|real madrid|madrid|atletico|betis|sevilla|valencia|villarreal|girona|athletic|real sociedad|espanyol|f1|formula 1|motogp)\b"#,
        #"\bque (paso|ha pasado) (hoy|ayer|anoche) en\b"#,
        #"\b(what happened|que ha pasado|que ha passat)\b.*\b(today|hoy|avui)\b"#,
    ])

    private static let figures = compile([
        #"\b((average|median|minimum) (salary|wage|rent|price)|(salario|sueldo|alquiler|precio|salari|sou|lloguer|preu) (medio|mediano|minimo|promedio|mitja|minim)|(cuanto|quant) (cuesta|cuestan|vale|valen|cobra|gana|costa|guanya)|how much (does|do|is) .{1,40}\b(cost|earn|worth)|(price|precio|preu) (of|del?|d)|statistics (on|of|about)|estadisticas (de|sobre)|estadistiques (de|sobre))\b"#,
    ])

    private static let filed = compile([
        #"\b(archivos?|ficheros?|documentos?|pdfs?|contratos?|facturas?|polizas?|seguros?|nominas?|recibos?|curriculum|cv|informes?|apuntes|garantia|escritura|presupuesto|ofertas? de trabajo)\b"#,
        #"\b(files?|documents?|contracts?|invoices?|bills?|policy|payslips?|lease|resume|receipts?|warranty|job offers?|budget|my report)\b"#,
        #"\b(arxius?|fitxers?|documents?|contractes?|factures?|polissa|assegurança|asseguranca|nomines?|rebuts?|informes?|garantia)\b"#,
        #"\b(pago|pague|he pagado|gaste|firme|he firmado|trabaje|estudie|vaig pagar|pago|vaig signar|did i|have i|i paid|i signed)\b"#,
        #"\b(me|em) (tienen que|deben|debe|deuen|deu|devuelv\w*|devolv\w*|retorn\w*|torn(a|en|aran|ara)|cobr\w*|cost\w*|(va|van|han|ha) (costar|cobrar|costat|cobrat|costado|cobrado)|toca pagar|corresponde\w*)\b"#,
    ])

    static func mayBeInFiles(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return (personal + filed).contains { $0.firstMatch(in: text, range: range) != nil }
    }

    static func looksInFilesFirst(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return mayBeInFiles(prompt) && !requests.contains { $0.firstMatch(in: text, range: range) != nil } && !ToolRouter.needsTools(prompt)
    }

    private static let comparing = compile([
        #"\b(compar\w*|versus|vs|diferenci\w*|differen\w*|ambos|ambas|both|tots dos|totes dues|(todos|todas) (mis|los|las)|tots els|totes les|all my|all the|en total|in total)\b"#,
    ])

    static func comparesFiles(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return comparing.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    private static let amounts = compile([
        #"\b(cuant[oa]s?|quant[as]?|quants|how much|que (precio|importe|cantidad)|quin (preu|import)|combien|wie ?viel)\b"#,
    ])

    static func asksAmount(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return amounts.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    private static let career = compile([
        #"\b(donde|cuando|cual\w*|que|on|quan|quin\w*|where|when|what|which|who)\b.*\b(trabaje|trabajo|trabajaba|trabajado|empleo|puesto|empresa|treball\w*|feina|work(ed|ing)?|job|employer|company)\b"#,
    ])

    static func asksCareer(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return !asksAmount(prompt) && [personal, career].allSatisfy { $0.contains { $0.firstMatch(in: text, range: range) != nil } }
    }

    private static let present = compile([
        #"\b(ahora|actual\w*|hoy|ara|avui|now|current\w*|today|treballo|do i work|am i working|is my|es mi|es la meva)\b|\b(donde|en que \w+) trabajo\b"#,
    ])

    static func asksCurrentJob(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return asksCareer(prompt) && present.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    private static let money = compile([
        #"\d\s*(€|\$|£|eur\b|euros?\b|usd\b|dollars?\b)|[€$£]\s*\d"#,
    ])

    static func amounts(in text: String) -> Int {
        let range = NSRange(text.startIndex..., in: text)
        return money.reduce(0) { $0 + $1.numberOfMatches(in: text, range: range) }
    }

    static func asksFigure(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        return figures.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    private static let noAccess = compile([
        #"\bi (don t|do not|can t|cannot|can not|am unable|am not able|m unable|m not able|lack)\b.{0,60}\b(real.time|internet|the web|online|browse|brows\w+|up.to.date|breaking|(live|current|latest|recent|today s) (news|data|information|info|events|headlines|updates|prices|access|feeds?|results|scores|weather|conditions))\b"#,
        #"\bmy (knowledge|information|training|data)\b.{0,40}\b(stops|ends|cutoff|cut off|only goes|goes up to|is limited)\b"#,
        #"\bno (tengo|puedo|dispongo|cuento|tinc|puc|disposo)\b.{0,60}\b(tiempo real|temps real|internet|la web|en linea|en directo|en directe|en vivo|navegar|actualizad\w+|actualitzad\w+|(noticias|informacion|datos|noticies|informacio|dades) (de hoy|de ultima hora|actual\w*|recientes?|d avui|recents?))\b"#,
        #"\bmi (conocimiento|informacion|entrenamiento)\b.{0,40}\b(llega|termina|acaba|se detiene|esta limitad\w)\b"#,
        #"\bje (n ai pas|ne peux pas|ne dispose pas)\b.{0,60}\b(temps reel|internet|en ligne|en direct|actualites)\b"#,
        #"\bich (habe|kann)\b.{0,40}\b(kein\w*|nicht)\b.{0,40}\b(echtzeit\w*|internet|aktuelle\w*|live)\b"#,
    ])

    static func saysNoAccess(_ reply: String) -> Bool {
        let text = ToolRouter.normalized(String(reply.prefix(400)))
        let range = NSRange(text.startIndex..., in: text)
        return noAccess.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    static func maySearch(_ prompt: String) -> Bool {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = ToolRouter.normalized(trimmed)
        let range = NSRange(text.startIndex..., in: text)
        return !trimmed.isEmpty && trimmed.count < pasteLength && !personal.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    static func needsSearch(_ prompt: String) -> Bool {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count < pasteLength else { return false }
        let text = ToolRouter.normalized(trimmed)
        let range = NSRange(text.startIndex..., in: text)
        func matches(_ patterns: [NSRegularExpression]) -> Bool {
            patterns.contains { $0.firstMatch(in: text, range: range) != nil }
        }
        guard !matches(personal), !NewsFeedTool.requestsHeadlines(trimmed) else { return false }
        if matches(requests) { return true }
        guard !matches(excluded) else { return false }
        if matches(openingHours) { return true }
        return !ToolRouter.needsTools(trimmed) && (matches(current) || matches(figures) || asksInOtherLanguage(trimmed))
    }

    private static let changing = compile([
        #"\b(20(2[4-9]|[3-9]\d)|next|new|best|top|cheap\w*|buy|price\w*|salar\w*|rent|open|opening|weather|stock|proxim\w*|nuev[oa]s?|mejor\w*|barat\w*|compr\w*|precio\w*|sueldo\w*|alquiler|tiempo|horario\w*|millor\w*|preu\w*|lloguer|prix|smic|salaire|loyer|meilleur\w*|preis\w*|mindestlohn|gehalt|beste\w*|miglior\w*|prezz\w*|stipendi\w*|melhor\w*|preco\w*)\b"#,
        #"\b(presid\w*|prasid\w*|prezydent\w*|premier\w*|minist\w*|canciller|kanzler\w*|bundeskanzler\w*|mayor|maire|alcald\w*|sindaco|prefeito|burgermeister\w*|burgemeester|king|queen|rey|reina|rei|roi|pope|papa|ceo|entrenador\w*|coach|champion\w*|campeon\w*|lehendakari\w*|statsminister|президент\w*|премьер\w*|мэр)\b"#,
        #"\b(won|winner|win|gano|ganado|ganador\w*|guanya\w*|gagne|gewonnen|vinto|venceu|ganhou|wygral\w*|победил\w*)\b"#,
        #"总统|总理|市长|价格|最新|総理|首相|大統領|市長|値段|価格|대통령|총리|시장|가격|رئيس|سعر|राष्ट्रपति|प्रधानमंत्री"#,
    ])

    private static let wide = compile([
        #"\b(mas|menos|mayor|menor|most|largest|biggest|smallest|fastest|tallest|longest|oldest|richest|\w+est)\b.{1,40}\b(del mundo|del planeta|de la historia|in the world|on earth|ever|del mon)\b"#,
        #"\b(diferencias?|diferencies|differences?|compara\w*|compare\w*|versus|vs)\b"#,
        #"^\W*(por que|why|per que|pourquoi|warum)\b|: details and background$"#,
        #"\b(como (puedo|quito|limpio|hago|empiezo|aprendo|se (hace|hacen|cocina|prepara|limpia|quita|arregla))|how (can|do|should|to) i?|com (puc|es fa|faig)|recetas?|recipe|consejos|consells|tips|ideas|ideas for)\b"#,
        #"\b(que|cual) (es el )?(pais|ciudad|empresa|equipo|persona)\b.{0,40}\b(mas|menos|mayor|menor|mejor|peor)\b|\bwhich (country|city|company|team)\b.{0,40}\b(most|least|\w+est)\b"#,
        #"\b(invent(o|aron|ed)|descubr(io|ieron)|discovered|va inventar|va descobrir)\b"#,
        #"\b((que|como) (pasaria|sucederia|ocurriria|seria)|what (would|if|will) (happen)?|que passaria)\b"#,
    ])

    static func needsToday(_ question: String) -> Bool {
        let text = ToolRouter.normalized(question)
        let range = NSRange(text.startIndex..., in: text)
        return (changing + current + figures + openingHours).contains { $0.firstMatch(in: text, range: range) != nil } || DeepIntent.asksStatus(question)
    }

    static func changesOften(_ question: String) -> Bool {
        let text = ToolRouter.normalized(question)
        let range = NSRange(text.startIndex..., in: text)
        return needsToday(question) || wide.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    private static let routed: Set<String> = ["es", "en", "ca"]
    private static let asking = compile([
        #"[?？؟]"#,
        #"^\W*(qui|que|quel|quels|quelle|quelles|quand|ou|comment|combien|pourquoi|quoi|est ce|wer|was|wann|wo|wie|warum|welche[rsn]?|wieviel|chi|che|cosa|quando|dove|come|quanto|quanti|quanta|quante|perche|quale|quali|quem|qual|quais|onde|quantos|quantas|wie|wat|wanneer|waar|hoeveel|waarom|kto|co|kiedy|gdzie|jak|ile|dlaczego|vem|vad|nar|hur|varfor|кто|что|когда|где|как|сколько|почему|какая|какой|какие|من|ما|متى|أين|كيف|كم|لماذا)\b"#,
        #"谁|什么|哪|多少|几|怎么|为什么|誰|何|どこ|いつ|なぜ|どう|いくら|누구|무엇|뭐|어디|언제|왜|몇|얼마"#,
    ])
    private static let chatty = compile([
        #"\b(tu|toi|vous|moi|mon|ma|mes|du|dir|dich|dein\w*|mir|mich|ti|tuo|tua|mio|mia|voce|meu|minha|jij|jou|jouw|mijn|ty|ciebie|moj|moja|ты|тебя|вы|мой|моя|мне)\b"#,
        #"你|您|我的|あなた|元気|私の|당신|너는|내 "#,
    ])

    static func asksInOtherLanguage(_ prompt: String) -> Bool {
        guard maySearch(prompt), DeepIntent.mayLeave(prompt), let code = TextLanguage.code(of: prompt), !routed.contains(String(code.prefix(2))) else { return false }
        let normal = ToolRouter.normalized(prompt)
        let text = code == "fr" ? normal.replacingOccurrences(of: #"\bdu\b"#, with: "de", options: .regularExpression) : normal
        let range = NSRange(text.startIndex..., in: text)
        return asking.contains { $0.firstMatch(in: text, range: range) != nil } && !chatty.contains { $0.firstMatch(in: text, range: range) != nil }
    }
}
