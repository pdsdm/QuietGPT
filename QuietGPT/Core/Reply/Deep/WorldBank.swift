import Foundation

nonisolated struct WorldBankIndicator: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case total
        case rate
    }

    let code: String
    let kind: Kind
    let decimals: Int
    let pattern: String
    let titles: [String: String]
    let units: [String: String]
    var shared: String?

    func title(_ language: String) -> String { titles[language] ?? titles["en"] ?? code }
    func unit(_ language: String) -> String { units[language] ?? units["en"] ?? "" }

    private static func make(_ code: String, _ pattern: String, _ titles: [String], _ units: [String] = ["%"], kind: Kind = .rate, decimals: Int = 2, shared: String? = nil) -> Self {
        let languages = ["en", "es", "ca", "fr", "de"]
        return Self(
            code: code, kind: kind, decimals: decimals, pattern: #"\b(?:"# + pattern + #")\b"#,
            titles: Dictionary(uniqueKeysWithValues: zip(languages, titles)),
            units: units.count == 1 ? ["en": units[0]] : Dictionary(uniqueKeysWithValues: zip(languages, units)),
            shared: shared
        )
    }

    static let gdpShare = [
        "% of GDP", "% del PIB", "% del PIB", "% du PIB", "% des BIP",
    ]

    static let salary = "nama_10_fte"
    static let housing = "prc_hpi_a"
    private static let eurostatFilters = [salary: ["unit": "EUR"], housing: ["unit": "I15_A_AVG", "purchase": "TOTAL"]]
    var filters: [String: String]? { Self.eurostatFilters[code] }
    var isEurostat: Bool { filters != nil }

    static let all: [Self] = [
        make(salary, #"(?:average|mean) (?:annual |yearly |monthly |gross |net )*(?:salar(?:y|ies)|wages?|earnings|pay)|(?:salarios?|sueldos?)(?: (?:anual(?:es)?|mensual(?:es)?|brutos?))* (?:medios?|promedios?)(?: (?:anual(?:es)?|mensual(?:es)?|brutos?))*|(?:salarios|sueldos|salaries|wages|salaris)(?! (?:min|max|mes|more))|(?:salari|sou) mitja|salaires? moyens?|durchschnitts(?:lohn|gehalt)"#, ["Average yearly salary, full time", "Salario medio anual a jornada completa", "Salari mitjà anual a jornada completa", "Salaire annuel moyen à temps plein", "Durchschnittliches Jahresgehalt, Vollzeit"], ["€"], kind: .total, decimals: 0),
        make(housing, #"(?:house|housing|home|property|real estate) prices?|prices? of (?:houses|housing|homes)|precios? (?:medios? )?(?:de|del) (?:la |las |los )?(?:viviendas?|casas?|pisos?|inmuebles)|preus? (?:de|d) (?:l |la |els |les )?(?:habitatges?|cases|pisos)|prix (?:de l )?immobilier|immobilienpreise|hauspreise"#, ["House price index (2015 = 100)", "Índice de precios de la vivienda (2015 = 100)", "Índex de preus de l'habitatge (2015 = 100)", "Indice des prix des logements (2015 = 100)", "Hauspreisindex (2015 = 100)"], ["index", "índice", "índex", "indice", "Index"], decimals: 1),
        make("MS.MIL.XPND.GD.ZS", #"(military|defen[cs]e|army) (spending|expenditures?|budget)|spending on defen[cs]e|(gastos?|presupuestos?|inversion|despesa|pressupost) (militar(es)?|(de|en) defen[sc]a)|depenses militaires|militarausgaben|verteidigungsausgaben"#, ["Military spending", "Gasto militar", "Despesa militar", "Dépenses militaires", "Militärausgaben"], gdpShare),
        make("SE.XPD.TOTL.GD.ZS", #"(education (spending|expenditure|budget)|spending on education|(gasto|despesa|inversion|inversio) (publico |publica )?(en|de) (educacion|educacio)|bildungsausgaben|depenses d education)"#, ["Public spending on education", "Gasto público en educación", "Despesa pública en educació", "Dépenses publiques d'éducation", "Bildungsausgaben"], gdpShare),
        make("SH.XPD.CHEX.GD.ZS", #"((health|healthcare|health care) (spending|expenditure)|spending on health(care)?|(gasto|despesa) (sanitario|sanitaria|en sanidad|en salud|en sanitat|en salut)|gesundheitsausgaben|depenses de sante)"#, ["Health spending", "Gasto sanitario", "Despesa sanitària", "Dépenses de santé", "Gesundheitsausgaben"], gdpShare),
        make("GC.DOD.TOTL.GD.ZS", #"(public|national|government|sovereign) debt|debt to gdp|(deuda|deute) (publica|public|nacional|soberana|del estado)|dette publique|staatsverschuldung|staatsschulden"#, ["Central government debt", "Deuda del gobierno central", "Deute del govern central", "Dette de l'administration centrale", "Schulden des Zentralstaats"], gdpShare),
        make("NY.GDP.PCAP.CD", #"(gdp|pib|bip|income|renta|economic output) (per|por|pro|par) (capita|persona|person|head|habitantes?|habitants?|kopf|inhabitant|einwohner)|per capita (gdp|income)"#, ["GDP per person", "PIB por persona", "PIB per persona", "PIB par habitant", "BIP pro Kopf"], ["US$"], decimals: 0),
        make("NY.GDP.MKTP.KD.ZG", #"(gdp|economic|economy) growth|growth of (the )?(gdp|economy)|(crecimiento|creixement) (economico|economic|del pib|de la economia|de l economia)|croissance (economique|du pib)|wirtschaftswachstum|recession|recesion|recessio"#, ["GDP growth", "Crecimiento del PIB", "Creixement del PIB", "Croissance du PIB", "BIP-Wachstum"], ["% per year", "% anual", "% anual", "% par an", "% pro Jahr"]),
        make("SL.UEM.1524.ZS", #"youth (unemployment|joblessness)|(paro|desempleo|atur) (juvenil|de los jovenes|joven)|chomage des jeunes|jugendarbeitslosigkeit"#, ["Youth unemployment, ages 15–24", "Paro juvenil, de 15 a 24 años", "Atur juvenil, de 15 a 24 anys", "Chômage des jeunes, 15–24 ans", "Jugendarbeitslosigkeit, 15–24 Jahre"]),
        make("SL.UEM.TOTL.ZS", #"unemployment( rate)?|jobless rate|(tasa de )?(desempleo|paro)|desocupacion|(taxa d )?atur|chomage|arbeitslosigkeit|arbeitslosenquote"#, ["Unemployment rate", "Tasa de paro", "Taxa d'atur", "Taux de chômage", "Arbeitslosenquote"]),
        make("FP.CPI.TOTL.ZG", #"inflation( rate)?|inflacion|inflacio|consumer prices|cost of living|coste de la vida|costo de la vida|cost de la vida"#, ["Inflation, consumer prices", "Inflación, precios de consumo", "Inflació, preus de consum", "Inflation, prix à la consommation", "Inflation, Verbraucherpreise"], ["% per year", "% anual", "% anual", "% par an", "% pro Jahr"]),
        make("SP.DYN.LE00.IN", #"life expectancy|(esperanza|esperanca) de vida|esperance de vie|lebenserwartung"#, ["Life expectancy at birth", "Esperanza de vida al nacer", "Esperança de vida en néixer", "Espérance de vie à la naissance", "Lebenserwartung bei Geburt"], ["years", "años", "anys", "ans", "Jahre"]),
        make("EN.GHG.CO2.PC.CE.AR5", #"(co2|carbon|carbono|carboni)( dioxide)?( emissions?)? (per|por|pro|par) (capita|persona|person|head|habitante?|kopf)|(emisiones|emissions) (de |of )?(co2|carbono|carbon|carboni) (per|por|par) (capita|persona|person|habitante?)|per capita (co2|carbon)( emissions)?"#, ["CO₂ emissions per person", "Emisiones de CO₂ por persona", "Emissions de CO₂ per persona", "Émissions de CO₂ par habitant", "CO₂-Emissionen pro Kopf"], ["tonnes", "toneladas", "tones", "tonnes", "Tonnen"]),
        make("EN.GHG.CO2.MT.CE.AR5", #"(co2|carbon|carbon dioxide|greenhouse gas) emissions?|(emisiones|emissions) (de |of |d )?(co2|carbono|carbon|dioxido de carbono|carboni|dioxide de carbone)|co2 (emissionen|ausstoss)"#, ["CO₂ emissions", "Emisiones de CO₂", "Emissions de CO₂", "Émissions de CO₂", "CO₂-Emissionen"], ["million tonnes", "millones de toneladas", "milions de tones", "millions de tonnes", "Millionen Tonnen"], kind: .total, decimals: 1),
        make("SP.DYN.TFRT.IN", #"fertility( rate)?|(tasa de )?fecundidad|tasa de fertilidad|(taxa de )?fecunditat|children per woman|hijos por mujer|fills per dona|taux de fecondite|fecondite|geburtenziffer|fertilitatsrate"#, ["Children per woman", "Hijos por mujer", "Fills per dona", "Enfants par femme", "Kinder pro Frau"], ["children", "hijos", "fills", "enfants", "Kinder"]),
        make("SP.DYN.CBRT.IN", #"birth ?rates?|(tasa de )?natalidad|(taxa de )?natalitat|natalite|geburtenrate"#, ["Births per 1,000 people", "Nacimientos por 1.000 habitantes", "Naixements per 1.000 habitants", "Naissances pour 1 000 habitants", "Geburten pro 1.000 Einwohner"], ["per 1,000", "por 1.000", "per 1.000", "pour 1 000", "pro 1.000"]),
        make("SP.DYN.IMRT.IN", #"(infant|child) mortality( rate)?|mortalidad infantil|mortalitat infantil|mortalite infantile|sauglingssterblichkeit|kindersterblichkeit"#, ["Infant deaths per 1,000 births", "Mortalidad infantil por 1.000 nacimientos", "Mortalitat infantil per 1.000 naixements", "Mortalité infantile pour 1 000 naissances", "Säuglingssterblichkeit pro 1.000 Geburten"], ["per 1,000", "por 1.000", "per 1.000", "pour 1 000", "pro 1.000"]),
        make("SI.POV.NAHC", #"poverty( rate)?|(tasa de )?pobreza|(taxa de )?pobresa|pauvrete|armut|armutsquote"#, ["Poverty, national line", "Pobreza, umbral nacional", "Pobresa, llindar nacional", "Pauvreté, seuil national", "Armut, nationale Grenze"], ["% of people", "% de personas", "% de persones", "% des habitants", "% der Einwohner"], shared: "SI.POV.DDAY"),
        make("SI.POV.DDAY", #"extreme poverty|(pobreza|pobresa) extrema|extreme pauvrete|extreme armut"#, ["Extreme poverty, under $3 a day", "Pobreza extrema, menos de 3 $ al día", "Pobresa extrema, menys de 3 $ al dia", "Extrême pauvreté, moins de 3 $ par jour", "Extreme Armut, unter 3 $ am Tag"], ["% of people", "% de personas", "% de persones", "% des habitants", "% der Einwohner"]),
        make("SI.POV.GINI", #"gini( index| coefficient)?|(income|economic) inequality|desigualdad (economica|de ingresos|de renta)|desigualtat (economica|d ingressos|de renda)|inegalites? (economiques?|de revenus?)|einkommensungleichheit"#, ["Income inequality, Gini index", "Desigualdad de ingresos, índice de Gini", "Desigualtat d'ingressos, índex de Gini", "Inégalités de revenus, indice de Gini", "Einkommensungleichheit, Gini-Index"], ["0–100"]),
        make("IT.NET.USER.ZS", #"internet (use|usage|users|access|penetration)|(uso|usuarios|acceso) (de|a) internet|(us|usuaris|acces) (d|a) internet|(utilisateurs d|acces a) internet|internetnutzung|internetnutzer"#, ["People who use the internet", "Personas que usan internet", "Persones que fan servir internet", "Personnes qui utilisent internet", "Menschen, die das Internet nutzen"], ["% of people", "% de personas", "% de persones", "% des habitants", "% der Einwohner"]),
        make("EG.ELC.RNEW.ZS", #"renewable (electricity|power)|(electricidad|electricitat|electricite) renov?able"#, ["Renewable share of electricity", "Parte renovable de la electricidad", "Part renovable de l'electricitat", "Part renouvelable de l'électricité", "Erneuerbarer Anteil am Strom"]),
        make("EG.FEC.RNEW.ZS", #"renewables|renewable energ(y|ies)|energias? renovables?|energies? renovables?|renovables|energies? renouvelables?|erneuerbaren? energien?"#, ["Renewable share of energy use", "Parte renovable del consumo de energía", "Part renovable del consum d'energia", "Part renouvelable de la consommation d'énergie", "Erneuerbarer Anteil am Energieverbrauch"]),
        make("SP.POP.65UP.TO.ZS", #"(population )?age?ing( population)?|(envejecimiento|envelliment)( de la (poblacion|poblacio))?|(poblacion|poblacio) (envejecida|envellida|mayor de 65)|vieillissement( de la population)?|uberalterung"#, ["People aged 65 and over", "Personas de 65 años o más", "Persones de 65 anys o més", "Personnes de 65 ans et plus", "Menschen ab 65 Jahren"], ["% of people", "% de personas", "% de persones", "% des habitants", "% der Einwohner"]),
        make("SP.URB.TOTL.IN.ZS", #"urban population|urbani[sz]ation|(poblacion|poblacio|population) urbai?na?e?|urbanizacion|urbanitzacio|urbanisierung"#, ["People who live in cities", "Población urbana", "Població urbana", "Population urbaine", "Stadtbevölkerung"], ["% of people", "% de personas", "% de persones", "% des habitants", "% der Einwohner"]),
        make("EN.POP.DNST", #"population density|densidad de poblacion|densidad demografica|densitat de poblacio|densite de (la )?population|bevolkerungsdichte"#, ["Population density", "Densidad de población", "Densitat de població", "Densité de population", "Bevölkerungsdichte"], ["people per km²", "habitantes por km²", "habitants per km²", "habitants par km²", "Einwohner pro km²"], decimals: 1),
        make("SM.POP.NETM", #"net migration|(migracion|migracio) neta|saldo migratorio|saldo migratori|solde migratoire|nettomigration"#, ["Net migration", "Migración neta", "Migració neta", "Solde migratoire", "Nettomigration"], ["people", "personas", "persones", "personnes", "Personen"], kind: .total, decimals: 0),
        make("AG.LND.FRST.ZS", #"forest (area|cover)|deforestation|(superficie|area) (forestal|de bosques?)|deforestacion|desforestacion|desforestacio|surface forestiere|waldflache"#, ["Forest area", "Superficie forestal", "Superfície forestal", "Surface forestière", "Waldfläche"], ["% of land", "% del territorio", "% del territori", "% du territoire", "% der Landfläche"]),
        make("NY.GDP.MKTP.CD", #"gdp|pib|bip|gross domestic product|producto (interior|interno) bruto|producte interior brut|produit interieur brut|bruttoinlandsprodukt|(economy of|economia de|economia d|economie de|economie du) (the |la |el |l )?(?=zzcountry)|(?<=zzcountry s )economy"#, ["GDP", "PIB", "PIB", "PIB", "BIP"], ["US$"], kind: .total, decimals: 0),
        make("SP.POP.TOTL", #"(how many|cuantas|cuanta|quanta|quantes) (people|personas|gente|gent|persones) (live|lives|viven|vive|viu|viuen|hay|hi ha|habitan|habita|are there)|populations?|poblacion(es)?|poblacions?|bevolkerung|inhabitants|habitantes|habitants|einwohner"#, ["Population", "Población", "Població", "Population", "Bevölkerung"], ["people", "habitantes", "habitants", "habitants", "Einwohner"], kind: .total, decimals: 0),
    ]

    static func find(_ code: String) -> Self? { all.first { $0.code == code } }
}

nonisolated enum WorldBank {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    struct Place: Equatable, Hashable, Sendable {
        let code: String

        func name(_ language: String) -> String {
            if let names = WorldBank.groups[code] { return names[language] ?? names["en"] ?? code }
            let name = Locale(identifier: language).localizedString(forRegionCode: code) ?? code
            return code == "CN" ? String(name.split(separator: " ").first ?? "China") : name
        }
    }

    struct Plan: Equatable, Sendable {
        var indicators: [WorldBankIndicator]
        var places: [Place]
        var from: Int
        var to: Int
    }

    private struct Point: Decodable {
        struct Item: Decodable { let id: String }
        let country: Item
        let indicator: Item
        let date: String
        let value: Double?
    }

    static let groups: [String: [String: String]] = [
        "1W": ["en": "World", "es": "Mundo", "ca": "Món", "fr": "Monde", "de": "Welt"],
        "EU": ["en": "European Union", "es": "Unión Europea", "ca": "Unió Europea", "fr": "Union européenne", "de": "Europäische Union"],
        "XC": ["en": "Euro area", "es": "Zona euro", "ca": "Zona euro", "fr": "Zone euro", "de": "Eurozone"],
        "ZJ": ["en": "Latin America and Caribbean", "es": "América Latina y Caribe", "ca": "Amèrica Llatina i Carib", "fr": "Amérique latine et Caraïbes", "de": "Lateinamerika und Karibik"],
    ]

    private static let names: [String: String] = {
        var found: [String: String] = [:]
        let regions = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0.allSatisfy(\.isLetter) } + ["XK"]
        for language in ["en", "es", "ca", "fr", "de"] {
            let locale = Locale(identifier: language)
            for region in Set(regions) where region != "EU" && region != "EZ" && region != "UN" {
                guard let name = locale.localizedString(forRegionCode: region), name != region else { continue }
                let base = name.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
                for form in [base, base.replacingOccurrences(of: "&", with: language == "en" ? "and" : language == "es" ? "y" : "i")] {
                    let key = DeepIntent.plain(form)
                    if key.count >= 3 { found[key] = region }
                }
            }
        }
        for name in ["reunion", "granada", "grenade", "maurice", "dominique", "salvador", "island", "jersey", "man", "guernsey"] { found[name] = nil }
        for (names, region) in aliases { for name in names { found[name] = region } }
        return found
    }()

    private static let aliases: [([String], String)] = [
        (["eeuu", "ee uu", "estados unidos de america", "united states of america", "estats units", "etats unis", "vereinigte staaten"], "US"),
        (["uk", "great britain", "britain", "gran bretana", "gran bretanya", "grande bretagne", "grossbritannien"], "GB"),
        (["holanda", "holland", "the netherlands"], "NL"), (["corea", "korea", "republic of korea"], "KR"), (["czech republic", "republica checa", "republica txeca"], "CZ"),
        (["turkey", "turquia", "turkiye"], "TR"), (["china", "xina", "chine", "people s republic of china"], "CN"), (["hong kong"], "HK"), (["ivory coast", "costa de marfil"], "CI"), (["dr congo", "democratic republic of the congo", "republica democratica del congo"], "CD"),
        (["birmania", "burma"], "MM"), (["swaziland", "suazilandia"], "SZ"), (["palestine", "palestina"], "PS"), (["russian federation"], "RU"), (["arabia saudita", "saudi arabia"], "SA"),
        (["bielorrusia"], "BY"), (["emirates", "emiratos arabes", "emirats arabs"], "AE"), (["vietnam", "viet nam"], "VN"), (["macedonia"], "MK"), (["bosnia"], "BA"), (["kosovo"], "XK"),
        (["european union", "union europea", "unio europea", "union europeenne", "europaische union"], "EU"), (["eurozone", "euro area", "eurozona", "zona euro", "zone euro"], "XC"),
        (["latin america", "latinoamerica", "america latina", "llatinoamerica", "amerique latine", "lateinamerika"], "ZJ"),
    ]

    private static let people: [String: String] = {
        let list = [("US", "american|estadounidense|nord america"), ("GB", "british|britanico|britanica"), ("ES", "spanish|espanol|espanola|espanyol|espanyola"), ("FR", "french|frances|francesa|francais|francaise"), ("DE", "german|aleman|alemana|alemany|alemanya|deutsche|deutschen"), ("IT", "italian|italiano|italiana"), ("PT", "portuguese|portugues|portuguesa"), ("CN", "chinese|chino|china"), ("JP", "japanese|japones|japonesa"), ("IN", "indian|indio"), ("MX", "mexican|mexicano|mexicana"), ("AR", "argentine|argentinian|argentino"), ("BR", "brazilian|brasileno|brasilena"), ("RU", "russian|ruso|rusa"), ("CO", "colombian|colombiano|colombiana"), ("CL", "chilean|chileno|chilena"), ("CA", "canadian|canadiense"), ("VE", "venezuelan|venezolano|venezolana"), ("TR", "turkish|turco|turca"), ("PE", "peruvian|peruano|peruana")]
        return Dictionary(list.flatMap { code, words in words.split(separator: "|").map { (String($0), code) } }, uniquingKeysWith: { first, _ in first })
    }()

    private static let capitalised: Set<String> = ["turkey", "jordan", "georgia", "chad", "guinea", "china", "togo", "mali", "niger", "malta", "polen", "indien"]
    private static let outside = #"\b(new mexico|nuevo mexico|mexico city|ciudad de mexico|city of mexico|northern ireland|irlanda del norte|irlanda del nord|new england|south georgia|guinea pigs?|china town|new south wales|kuwait city|panama city|guatemala city|ciudad de (panama|guatemala)|gulf of mexico|golfo de mexico|panama canal|canal de panama)\b"#
    private static let blocked = #"\b(wolf|wolves|lobos?|llops?|dogs?|perros?|gossos?|cats?|gatos?|bears?|osos?|birds?|aves|pajaros?|fish|peces|animals?|animales|bees?|abejas?|lynx|linces?|species|especies|bacteria|cells?|women|woman|men|male|female|mujeres|mujer|hombres|dones|homes|immigrants?|inmigrantes?|immigrants|foreigners|extranjeros|estrangers|muslims?|musulman\w*|catholics?|jewish|judi[oa]s?|gypsies|gitan\w*|disabled|discapacitad\w*|graduates|universitarios|benefits?|allowance|insurance|subsidio|prestacion|prestaciones|ayudas?|subsidi|prestacio|cobrar|solicitar|apply|claim|cardiaco|cardiac|respiratorio|energetica|energy poverty|grade|asset|cosmic|cosmica|universe|universo|big bang|calculate|calculated|calcula|calcular|formula|definition|definicion|by (region|state|city|province|county)|por (regiones|region|comunidades|comunidad|provincias|provincia|ciudades|ciudad|estados)|per (comunitats|provincies|ciutats)|city|cities|ciudad|ciudades|ciutats?|province|provincia|village|pueblo|county|municipio|roman|romano|romana|roma|medieval|middle ages|edad media|ancient|antigua|empire|imperio|colonial|civil war|guerra civil|world war|guerra mundial|great depression|gran depresion|interwar|entreguerras|weimar|(1[0-9]|[1-9])(th|st|nd|rd) century|siglo (x[ivx]*|[ivx]+)|segle (x[ivx]*|[ivx]+)|franco|franquismo|franquisme|dictatorship|dictadura|game|juego|movie|pelicula|novel|novela)\b"#
    private static let ranking = #"\b((which|what) (country|countries|nation)|(que|cual|cuales|quin|quins) (es el |son los |es |son )?(pais|paises|paisos)|highest|lowest|most|least|top|richest|poorest|ranking|mayor|menor|mas (alta|alto|baja|bajo|ricos|pobres))\b"#

    static func plan(for question: String, now: Date = .now, earliest: Int = 1960) -> Plan? {
        guard question.count <= 400 else { return nil }
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: now)
        let expanded = expand(question)
        var text = DeepIntent.plain(expanded.replacingOccurrences(of: "₂", with: "2"))
        guard text.range(of: outside, options: .regularExpression) == nil else { return nil }
        text = text.replacingOccurrences(of: #"\b(percent|percentage|share|porcentaje|percentatge|proportion|part) (of|del|du|des) (the )?(gdp|pib|bip)\b"#, with: " ", options: .regularExpression)
        let marked = mark(text, original: expanded)
        guard marked.text.range(of: #"\bzz\w+"#, options: .regularExpression) != nil else { return nil }
        guard !hasOtherPlace(expanded) else { return nil }

        var rest = marked.text
        var indicators: [WorldBankIndicator] = []
        var adjacent: Set<String> = []
        for indicator in WorldBankIndicator.all {
            guard let range = rest.range(of: indicator.pattern, options: .regularExpression) else { continue }
            if indicator.code == "SP.POP.TOTL", !isPeople(rest, range) { return nil }
            let before = rest[..<range.lowerBound].split(separator: " ").last.map(String.init) ?? ""
            let after = rest[range.upperBound...].split(separator: " ").first.map(String.init) ?? ""
            for word in [before, after] where word.hasPrefix("zzpeople") { adjacent.insert(String(word.dropFirst(8))) }
            indicators.append(indicator)
            rest.replaceSubrange(range, with: " zzindicator ")
            while let again = rest.range(of: indicator.pattern, options: .regularExpression) { rest.replaceSubrange(again, with: " zzindicator ") }
        }
        guard (1...3).contains(indicators.count), rest.range(of: blocked, options: .regularExpression) == nil else { return nil }

        var places = marked.places
        for code in adjacent.sorted() where !places.contains(Place(code: code)) { places.append(Place(code: code)) }
        let world = marked.text.range(of: #"\b(zzworld)\b"#, options: .regularExpression) != nil
        if places.isEmpty, world {
            guard rest.range(of: ranking, options: .regularExpression) == nil else { return nil }
            places = [Place(code: "1W")]
        } else if world, marked.text.range(of: #"zzworld (average|media|mean)|(average|media|mitjana|promedio) zzworld"#, options: .regularExpression) != nil, indicators.allSatisfy({ $0.kind == .rate }) {
            places.append(Place(code: "1W"))
        }
        guard (1...12).contains(places.count) else { return nil }

        let years = years(in: text)
        guard years.allSatisfy({ (earliest...currentYear).contains($0) }) else { return nil }
        var from = 2000
        var to = currentYear
        if let first = years.min(), let last = years.max() {
            if first != last {
                (from, to) = (first, last)
                if to - from < 5 { (from, to) = (from - 3, min(currentYear, to + 3)) }
            } else if text.range(of: #"\b(since|desde|des de|des del|depuis|seit|from|a partir de)\b"#, options: .regularExpression) != nil, currentYear - first >= 5 {
                from = first
            } else {
                from = min(first - 8, 2000)
                to = first < 2000 ? first + 8 : currentYear
            }
        } else if text.range(of: #"\b(history|historia|historical|historica|historico|histoire|geschichte|long term|largo plazo)\b"#, options: .regularExpression) != nil {
            from = 1960
        }
        indicators = indicators.map { indicator in
            guard places.count > 1, let shared = indicator.shared, let other = WorldBankIndicator.find(shared) else { return indicator }
            return other
        }
        return Plan(indicators: indicators, places: places, from: max(earliest, from), to: to)
    }

    static func indicators(in text: String) -> Set<String> {
        var rest = DeepIntent.plain(text.replacingOccurrences(of: "₂", with: "2"))
        var found: Set<String> = []
        for indicator in WorldBankIndicator.all {
            while let range = rest.range(of: indicator.pattern, options: .regularExpression) {
                found.insert(indicator.code)
                rest.replaceSubrange(range, with: " zz ")
            }
        }
        return found
    }

    static func isPlace(_ text: String) -> Bool { names[DeepIntent.plain(text)] != nil }

    static func placeRange(in text: String) -> Range<String.Index>? {
        let words = text.matches(of: /[\p{L}.'’-]+/).map(\.range)
        for length in stride(from: min(5, words.count), through: 1, by: -1) {
            for start in 0...(words.count - length) {
                let range = words[start].lowerBound..<words[start + length - 1].upperBound
                if isPlace(String(text[range])) { return range }
            }
        }
        return nil
    }

    static func missingYear(in question: String, chart: String) -> (asked: Int, last: Int)? {
        guard let asked = years(in: DeepIntent.plain(question)).max(), let match = chart.firstMatch(of: /\(([A-Za-z0-9_.-]{4,80})\)\.[^"]*?(\d{4})\./),
              WorldBankIndicator.find(String(match.1)) != nil || chart.contains(WorldInData.name), let last = Int(match.2), asked > last else { return nil }
        return (asked, last)
    }

    static func places(in text: String) -> [Place] { mark(DeepIntent.plain(expand(text)), original: expand(text)).places }

    static func corrected(_ question: String) -> String {
        let words = question.matches(of: /\p{L}{6,}/)
        var text = question
        for match in words.reversed() {
            let word = DeepIntent.plain(String(match.output))
            guard names[word] == nil, people[word] == nil, !notCountries.contains(word), indicators(in: word).isEmpty else { continue }
            let before = DeepIntent.plain(String(question[..<match.range.lowerBound])).split(separator: " ").last.map(String.init) ?? ""
            guard ["in", "en", "de", "of", "a", "from", "for", "para", "y", "and"].contains(before) else { continue }
            let near = names.filter { abs($0.key.count - word.count) <= 1 && $0.key.first == word.first && isNear(Array($0.key), Array(word)) }
            guard Set(near.values).count == 1, let name = near.keys.sorted(by: { ($0.count == word.count ? 0 : 1, $0) < ($1.count == word.count ? 0 : 1, $1) }).first else { continue }
            text.replaceSubrange(match.range, with: name.prefix(1).uppercased() + name.dropFirst())
        }
        return text
    }

    private static let notCountries: Set<String> = ["columbia", "indiana", "granada", "frances", "francesa"]

    private static func isNear(_ first: [Character], _ second: [Character]) -> Bool {
        let start = zip(first, second).prefix { $0 == $1 }.count
        let (one, two) = (Array(first.dropFirst(start)), Array(second.dropFirst(start)))
        if one.count == two.count {
            return one.dropFirst() == two.dropFirst() || (one.count >= 2 && one[0] == two[1] && one[1] == two[0] && one.dropFirst(2) == two.dropFirst(2))
        }
        return one.count > two.count ? Array(one.dropFirst()) == two : one == Array(two.dropFirst())
    }

    private static func expand(_ question: String) -> String {
        corrected(question)
            .replacingOccurrences(of: #"(?<![\p{L}\d.])(U\.S\.(A\.?)?|USA?|EE\. ?UU\.?|EE ?UU|EUA)(?![\p{L}\d])"#, with: "United States", options: .regularExpression)
            .replacingOccurrences(of: #"(?<![\p{L}\d.])(U\.K\.?|UK)(?![\p{L}\d])"#, with: "United Kingdom", options: .regularExpression)
            .replacingOccurrences(of: #"(?<![\p{L}\d.])(EU|UE|E\.U\.|U\.E\.)(?![\p{L}\d])"#, with: "European Union", options: .regularExpression)
    }

    private static func mark(_ text: String, original: String) -> (text: String, places: [Place]) {
        let exact = Set(original.split { !$0.isLetter }.map(String.init))
        let words = text.split(separator: " ").map(String.init)
        var result: [String] = []
        var places: [Place] = []
        var index = 0
        while index < words.count {
            var matched = false
            for length in stride(from: min(6, words.count - index), through: 1, by: -1) {
                let phrase = words[index..<(index + length)].joined(separator: " ")
                guard let code = names[phrase], !capitalised.contains(phrase) || exact.contains(where: { $0.first?.isUppercase == true && $0.lowercased() == phrase }) || phrase == "china" else { continue }
                if !places.contains(Place(code: code)) { places.append(Place(code: code)) }
                result.append("zzcountry")
                index += length
                matched = true
                break
            }
            if matched { continue }
            let word = words[index]
            if ["world", "worldwide", "global", "globally", "mundial", "mundo", "mon", "monde", "mondiale", "mondial", "welt", "weltweit"].contains(word) {
                result.append("zzworld")
            } else if let code = people[word] {
                result.append("zzpeople" + code)
            } else {
                result.append(word)
            }
            index += 1
        }
        return (result.joined(separator: " "), places)
    }

    private static let near: Set<String> = ["the", "of", "in", "a", "an", "and", "or", "to", "its", "their", "s", "how", "what", "why", "has", "have", "is", "was", "did", "does", "will", "with", "about", "between", "since", "from", "over", "during", "after", "before", "by", "current", "total", "national", "historical", "human", "entire", "whole", "growth", "growing", "size", "trend", "trends", "change", "changes", "changed", "decline", "declining", "falling", "fall", "fell", "increase", "increased", "rise", "grew", "grow", "history", "evolution", "compared", "compare", "vs", "versus", "than", "explain", "many", "more",
        "la", "el", "las", "los", "lo", "de", "del", "d", "l", "en", "y", "e", "i", "o", "su", "sus", "que", "como", "ha", "han", "es", "era", "fue", "por", "con", "sobre", "entre", "desde", "hasta", "durante", "actual", "crece", "crecio", "crecido", "cae", "baja", "sube", "disminuye", "aumenta", "aumento", "crecimiento", "evolucion", "historia", "cambiado", "cambio", "comparada", "comparado", "frente", "cuantos", "cuanta", "tiene", "tenia", "explica", "explicame", "compara", "mas",
        "les", "els", "al", "amb", "des", "quants", "te", "creix", "creixement", "evolucio", "ha", "zzworld", "zzcountry", "zzindicator", "le", "du", "et", "die", "der", "von", "und"]

    private static func isPeople(_ text: String, _ range: Range<String.Index>) -> Bool {
        func fits(_ word: String?) -> Bool {
            guard let word else { return true }
            return near.contains(word) || word.hasPrefix("zz") || word.allSatisfy(\.isNumber)
        }
        let before = text[..<range.lowerBound].split(separator: " ").map(String.init)
        let after = text[range.upperBound...].split(separator: " ").map(String.init)
        guard fits(before.last), fits(after.first) else { return false }
        guard let link = after.first, ["of", "de", "del", "d", "in", "en", "a"].contains(link) else { return true }
        let next = after.dropFirst().first { !["the", "la", "el", "los", "las", "l", "les", "els"].contains($0) }
        guard let next else { return true }
        return next.hasPrefix("zz") || next.allSatisfy(\.isNumber) || ["last", "recent", "ultimos", "ultimas", "proximos", "comparison", "comparacion"].contains(next)
    }

    private static func hasOtherPlace(_ question: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"\b(?:in|en|of|de|a|at)\s+(\p{Lu}[\p{L}'’.-]+)"#) else { return false }
        let months: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
        let matches = regex.matches(in: question, range: NSRange(question.startIndex..., in: question))
        guard TextCase.isSentence(question) else { return false }
        return matches.contains { match in
            guard let range = Range(match.range(at: 1), in: question) else { return false }
            let word = String(question[range])
            let rest = DeepIntent.plain(String(question[range.lowerBound...])).split(separator: " ").map(String.init)
            let country = (1...6).contains { $0 <= rest.count && names[rest.prefix($0).joined(separator: " ")] != nil }
            return !country && word != word.uppercased() && !months.contains(word.lowercased()) && indicators(in: word).isEmpty
        }
    }

    private enum TextCase {
        static func isSentence(_ text: String) -> Bool {
            text.split(whereSeparator: \.isWhitespace).dropFirst().contains { $0.count > 3 && $0.first?.isLowercase == true }
        }
    }

    static func years(in text: String) -> [Int] {
        var found = text.split(separator: " ").compactMap { word -> Int? in
            let digits = word.hasSuffix("s") ? word.dropLast() : word
            guard digits.count == 4, let value = Int(digits), (1000...2999).contains(value) else { return nil }
            return value
        }
        for match in text.matches(of: /\b(?:anos|anys) ([2-9]0)\b/) { found.append(1900 + (Int(match.1) ?? 0)) }
        return found
    }

    static func request(_ indicator: WorldBankIndicator, plan: Plan) -> URLRequest? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "api.worldbank.org"
        parts.path = "/v2/country/\(plan.places.map(\.code).joined(separator: ";"))/indicator/\(indicator.code)"
        parts.queryItems = [URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "date", value: "\(plan.from):\(plan.to)"), URLQueryItem(name: "per_page", value: "1000")]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    struct Page: Equatable, Sendable {
        let url: URL
        let title: String
    }

    static func page(for chart: String, question: String, language: String) -> Page? {
        guard let match = chart.firstMatch(of: /\(([A-Za-z0-9_.]{4,24})\)\./), let indicator = WorldBankIndicator.find(String(match.1)) else { return nil }
        if indicator.isEurostat {
            return URL(string: "https://ec.europa.eu/eurostat/databrowser/view/\(indicator.code)/default/table").map { Page(url: $0, title: "Eurostat: \(indicator.title(language))") }
        }
        let places = places(in: question).map(\.code).joined(separator: "-")
        return URL(string: "https://data.worldbank.org/indicator/\(indicator.code)" + (places.isEmpty ? "" : "?locations=\(places)")).map { Page(url: $0, title: "\(publisher(indicator, language: language)): \(indicator.title(language))") }
    }

    private static func publisher(_ indicator: WorldBankIndicator, language: String) -> String {
        indicator.isEurostat ? "Eurostat" : ["es": "Banco Mundial", "ca": "Banc Mundial", "fr": "Banque mondiale", "de": "Weltbank"][language] ?? "World Bank"
    }

    private static let eurostatCodes = ["GR": "EL", "EU": "EU27_2020", "XC": "EA20"]

    static func eurostatRequest(_ indicator: WorldBankIndicator, plan: Plan) -> URLRequest? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "ec.europa.eu"
        parts.path = "/eurostat/api/dissemination/statistics/1.0/data/\(indicator.code)"
        parts.queryItems = [URLQueryItem(name: "format", value: "JSON"), URLQueryItem(name: "sinceTimePeriod", value: String(plan.from)), URLQueryItem(name: "untilTimePeriod", value: String(plan.to))]
            + (indicator.filters ?? [:]).sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            + plan.places.map { URLQueryItem(name: "geo", value: eurostatCodes[$0.code] ?? $0.code) }
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func parseEurostat(_ data: Data) -> [String: [Int: Double]]? {
        struct Reply: Decodable {
            struct Dimension: Decodable {
                struct Category: Decodable { let index: [String: Int] }
                let category: Category
            }
            let value: [String: Double]
            let id: [String]
            let size: [Int]
            let dimension: [String: Dimension]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.id.suffix(2) == ["geo", "time"], reply.size.count == reply.id.count,
              reply.size.dropLast(2).allSatisfy({ $0 == 1 }), let width = reply.size.last,
              let places = reply.dimension["geo"]?.category.index, let years = reply.dimension["time"]?.category.index else { return nil }
        var values: [String: [Int: Double]] = [:]
        for (place, row) in places {
            let code = eurostatCodes.first { $0.value == place }?.key ?? place
            for (year, column) in years {
                if let year = Int(year), let value = reply.value[String(row * width + column)], value.isFinite { values[code, default: [:]][year] = value }
            }
        }
        return values
    }

    static func charts(for question: String, language: String, now: Date = .now, fetch: @escaping Fetch) async -> [String] {
        guard let plan = plan(for: question, now: now) else { return [] }
        return await withTaskGroup(of: (Int, String?).self) { group in
            for (index, indicator) in plan.indicators.enumerated() {
                group.addTask {
                    guard let values = await load(indicator, plan: plan, fetch: fetch) else { return (index, nil) }
                    return (index, chart(indicator, plan: plan, values: values, language: language, now: now))
                }
            }
            var found: [(Int, String?)] = []
            for await item in group { found.append(item) }
            return found.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
    }

    private static func load(_ indicator: WorldBankIndicator, plan: Plan, fetch: Fetch) async -> [String: [Int: Double]]? {
        guard let request = indicator.isEurostat ? eurostatRequest(indicator, plan: plan) : request(indicator, plan: plan) else { return nil }
        for _ in 0..<2 {
            guard !Task.isCancelled else { return nil }
            guard let (data, response) = try? await fetch(request), (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else { continue }
            return indicator.isEurostat ? parseEurostat(data) : parse(data, indicator: indicator.code)
        }
        return nil
    }

    static func parse(_ data: Data, indicator: String) -> [String: [Int: Double]]? {
        struct Reply: Decodable {
            let points: [Point]
            init(from decoder: Decoder) throws {
                var list = try decoder.unkeyedContainer()
                _ = try list.decode(Header.self)
                points = try list.decode([Point].self)
            }
            struct Header: Decodable { let total: Int }
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        var values: [String: [Int: Double]] = [:]
        for point in reply.points where point.indicator.id == indicator {
            if let year = Int(point.date), let value = point.value, value.isFinite { values[point.country.id, default: [:]][year] = value }
        }
        return values
    }

    static func chart(_ indicator: WorldBankIndicator, plan: Plan, values: [String: [Int: Double]], language: String, now: Date = .now) -> String? {
        let rows = plan.places.compactMap { values[$0.code] }
        guard rows.count == plan.places.count, let first = rows.first else { return nil }
        let years = rows.dropFirst().reduce(Set(first.keys)) { $0.intersection($1.keys) }.sorted()
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: now)
        guard let last = years.last, last >= min(plan.to, currentYear) - 8 else { return nil }
        let factor = pow(10, Double(indicator.decimals))
        func rounded(_ value: Double) -> Double { (value * factor).rounded() / factor }
        let latest = rows.compactMap { $0[last] }.map(abs)
        let spread = (latest.max() ?? 0) > 25 * (latest.min() ?? 0)
        let unit = indicator.unit(language)
        let name = indicator.title(language)
        let names = plan.places.map { $0.name(language) }
        let places = names.count <= 3 ? ": " + names.joined(separator: ", ") : ""
        if rows.count <= 4, years.count >= 4, rows.count == 1 || indicator.kind == .rate || !spread {
            return DeepCharts.block(
                type: "line", title: "\(name)\(places), \(years[0])–\(last)", unit: unit, labels: years.map(String.init),
                series: zip(names, rows).map { name, row in (name, years.compactMap { row[$0] }.map(rounded)) },
                note: note(indicator, year: last, language: language)
            )
        }
        guard rows.count >= 2 else { return nil }
        let bars = zip(names, rows).compactMap { name, row in row[last].map { (name, rounded($0)) } }.sorted { $0.1 > $1.1 }
        return DeepCharts.block(type: "bar", title: "\(name), \(last)", unit: unit, labels: bars.map(\.0), series: [(name, bars.map(\.1))], note: note(indicator, year: last, language: language))
    }

    private static func note(_ indicator: WorldBankIndicator, year: Int, language: String) -> String {
        switch language {
        case "es": "Fuente: \(publisher(indicator, language: language)) (\(indicator.code)). Último dato: \(year)."
        case "ca": "Font: \(publisher(indicator, language: language)) (\(indicator.code)). Última dada: \(year)."
        case "fr": "Source : \(publisher(indicator, language: language)) (\(indicator.code)). Dernière donnée : \(year)."
        case "de": "Quelle: \(publisher(indicator, language: language)) (\(indicator.code)). Letzter Wert: \(year)."
        default: "Source: \(publisher(indicator, language: language)) (\(indicator.code)). Latest data: \(year)."
        }
    }
}
