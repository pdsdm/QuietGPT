import PDFKit
import Testing
import UIKit
@testable import QuietGPT

struct ArticlePDFTests {
    static let date = Date(timeIntervalSince1970: 1_797_940_800)

    static let article = """
    # La inflación en España: causas, efectos y salida

    La inflación es la **subida general y sostenida** de los precios. Cuando ocurre, cada euro compra menos cosas que antes, y las familias notan el cambio primero en la *cesta de la compra*, la energía y el alquiler. Este artículo explica por qué sube, a quién afecta y qué herramientas existen para frenarla, con datos de los últimos años y ejemplos sencillos.

    ## Contexto y origen

    Tras la pandemia, la demanda volvió con más rapidez que la oferta. Las fábricas no tenían piezas, los barcos esperaban en los puertos y el precio del gas se multiplicó. Según el [Instituto Nacional de Estadística](https://www.ine.es/prensa/ipc_tabla.htm), la tasa anual llegó al 10,8 % en julio de 2022, el valor más alto desde 1984.

    ```chart
    {"type":"line","title":"Inflación anual en España","unit":"%","labels":["2017","2018","2019","2020","2021","2022","2023","2024"],"series":[{"name":"IPC","values":[2.0,1.7,0.7,-0.3,3.1,8.4,3.5,2.8]}],"note":"Media anual del índice de precios de consumo. Fuente: INE."}
    ```

    ### Tres impulsos distintos

    Los economistas separan tres impulsos que pueden aparecer a la vez:

    - **Demanda:** hay más dinero que bienes, y los vendedores suben los precios.
    - **Costes:** la energía, los salarios o las materias primas cuestan más, y las empresas trasladan una parte de ese coste al precio final para no perder margen.
    - **Expectativas:** si todos esperan que los precios suban, todos actúan antes y el resultado se cumple.

    ## Qué productos suben más

    No todos los productos se comportan igual. La energía sube y baja con mucha rapidez, mientras que los alimentos tardan más en reaccionar y también tardan más en bajar.

    ```chart
    {"type":"bar","title":"Subida de precios por grupo, 2022","unit":"%","labels":["Alimentos y bebidas","Vivienda y energía","Transporte","Ocio y cultura","Restaurantes y hoteles","Vestido y calzado"],"series":[{"name":"Subida","values":[15.7,4.4,3.9,4.4,7.7,1.5]}],"note":"Variación entre diciembre de 2021 y diciembre de 2022."}
    ```

    | Grupo | Peso en el índice | Subida en 2022 | Qué ocurrió |
    | --- | --- | --- | --- |
    | Alimentos | 22,6 % | 15,7 % | Los fertilizantes, el pienso y el transporte costaron más, y la sequía redujo la cosecha de **aceite de oliva**. |
    | Vivienda | 14,2 % | 4,4 % | El gas subió mucho en verano y bajó al final del año. |
    | Transporte | 13,0 % | 3,9 % | La ayuda de 20 céntimos por litro frenó una parte de la subida. |
    | Ocio | 6,8 % | 4,4 % | Vuelos y paquetes de vacaciones más caros. |

    ## Consecuencias para las familias

    El efecto no es igual para todos. Una familia con ingresos bajos gasta una parte mayor de su sueldo en comida y energía, así que su inflación propia es más alta que la media. También pierde quien tiene ahorros en una cuenta sin intereses.

    > Con una inflación del 8 %, mil euros guardados en casa compran al final del año lo mismo que 926 euros al principio.

    En cambio, quien tiene una deuda a tipo fijo gana un poco: paga la misma cuota con un dinero que vale menos. Las consecuencias principales son estas:

    1. El poder de compra baja si el salario no sube al mismo ritmo.
    2. El crédito se encarece porque el banco central sube los tipos.
    3. Las empresas retrasan inversiones, ya que no conocen sus costes futuros con seguridad y prefieren esperar.

    ```chart
    {"type":"pie","title":"Gasto medio de un hogar","unit":"€","labels":["Vivienda","Alimentación","Transporte","Ocio","Otros"],"values":[10500,5200,3900,2600,9368],"note":"Datos aproximados por hogar y año."}
    ```

    ## La respuesta del banco central

    El Banco Central Europeo subió los tipos de interés diez veces seguidas entre julio de 2022 y septiembre de 2023, hasta el 4,5 %. Un tipo más alto hace que las hipotecas y los préstamos cuesten más; las familias y las empresas gastan menos, y la presión sobre los precios baja. El efecto tarda entre 12 y 18 meses en llegar a la economía real.

    ```chart
    {"type":"bar","title":"Salarios y precios","unit":"variación anual, %","labels":["2021","2022","2023","2024"],"series":[{"name":"Salarios pactados","values":[1.5,2.8,3.5,3.1]},{"name":"Precios","values":[3.1,8.4,3.5,2.8]}]}
    ```

    ### ¿Y ahora?

    La inflación está cerca del objetivo del 2 %, pero los precios no han vuelto al nivel anterior: suben más despacio, que no es lo mismo que bajar. La corrección del poder de compra depende de los salarios, de la productividad y de la vivienda, que todavía sube.

    ## Fuentes

    - [Índice de Precios de Consumo. Base 2021](https://www.ine.es/dyngs/INEbase/es/operacion.htm?c=Estadistica_C&cid=1254736176802)
    - [Inflación - Wikipedia, la enciclopedia libre](https://es.wikipedia.org/wiki/Inflaci%C3%B3n)
    - [Decisiones de política monetaria del Banco Central Europeo](https://www.ecb.europa.eu/press/govcdec/mopo/html/index.es.html)
    """

    static let news = """
    Estas son las noticias más nuevas de Girona.

    ## [El FIATC Girona da un paso de gigante hacia la siguiente ronda europea](https://www.sport.es/a)

    *sport.es · 16 de diciembre a las 23:15*

    El partido se disputó en Fontajau y Moncho Fernández había declarado previamente que era una "final" para el equipo. A pesar de la baja de Jassel Pérez por molestias en la espalda, Girona logró un segundo tiempo sólido (62-34) y ocho jugadores en dobles dígitos de valoración, destacando Nikola Maric y Sergi Martínez como MVPs.

    El resultado marca un avance claro para Girona: ya tiene un puesto en la siguiente ronda, a falta de una jornada, y el equipo sigue celebrando alegrías en **Liga Endesa**, donde ocupa el octavo lugar tras tres victorias. Más datos en [la web del club](https://www.basquetgirona.com/x).

    ## [MASCLETÁ EN FONTAJAU - Basquet Girona](https://www.basquetgirona.com/b)

    *basquetgirona.com · 22 de diciembre a las 12:00*

    - **Demanda:** hay más dinero que bienes, y los vendedores suben los precios con mucha rapidez.
    - Costes: la energía, los salarios o las materias primas cuestan más, y las empresas trasladan una parte.

    1. El poder de compra baja si el salario no sube al mismo ritmo durante los próximos años.
    2. El crédito se encarece porque el banco central sube los tipos.

    > Con una inflación del 8 %, mil euros guardados en casa compran al final del año lo mismo que 926 euros al principio.

    En el FontaShow de la temporada, el 22 de diciembre de 2026, Baloncesto Girona venció al Valencia Basket con un marcador de 92-88. Los protagonistas fueron Juani Marcos e Ike Ireogbu, quienes anotaron la mitad de los puntos del equipo; Quino Colom aportó puntos y dos triples, mientras que Khem Birch anotó dos aros (23-20).

    Este triunfo se produjo tras un inicio frenético con idas y venidas en el marcador, y refleja la capacidad de Girona para recuperar el control y generar momentos de alta intensidad. La incorporación de Joan Vila como Consejero Delegado del club, junto a la continuidad de figuras como Gregor Glas, sugiere una estrategia de renovación y consolidación antes de final de año.
    """

    static let odd = """
    \(String(repeating: "supercalifragilístico", count: 60))

    Emoji 👩‍👩‍👧‍👦 🇪🇸 🎉 y texto; 日本語のテキスト, العربية, عبرى.

    ```chart
    {"type":"bar","title":"Broken
    ```

    | a | b |
    | --- | --- |
    | \(String(repeating: "x", count: 400)) | 1 |
    | \(String(repeating: "una celda muy larga ", count: 500)) | 2 |

    | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 |
    | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
    | a | b | c | d | e | f | g | h | i | j | k | l |

    |
    ||

    ```chart
    {"type":"line","title":"Flat","labels":["a","b"],"values":[0,0]}
    ```

    ```chart
    {"type":"bar","title":"Extremes","labels":["a","b","c"],"values":[-1000000000000000,0.0000001,1000000000000000]}
    ```

    ```chart
    {"type":"bar","title":"Una sola","labels":["Una etiqueta larguísima de casi cuarenta"],"values":[-3]}
    ```

    ```chart
    {"type":"pie","title":"Todo en uno","labels":["Todo","Nada"],"values":[5,0]}
    ```

    ```swift
    let a = 1

        print("\(String(repeating: "largo ", count: 60))")
    ```

    ```
    ```

    > \(String(repeating: "Cita larga. ", count: 900))

    # Último encabezado solo
    """

    static func save(_ data: Data, as name: String) {
        guard let folder = ProcessInfo.processInfo.environment["QUIETGPT_PDF_OUT"] else { return }
        try? data.write(to: URL(filePath: folder).appending(path: "\(name).pdf"))
    }

    private func words(_ document: PDFDocument) -> String {
        (document.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func links(_ document: PDFDocument) -> [(url: URL, text: String)] {
        (0..<document.pageCount).compactMap(document.page).flatMap { page in
            page.annotations.compactMap { note -> (URL, String)? in
                guard let url = note.url ?? (note.action as? PDFActionURL)?.url else { return nil }
                return (url, page.selection(for: note.bounds)?.string ?? "")
            }
        }
    }

    @Test func aFullArticleIsReadable() throws {
        let title = try #require(ArticlePDF.title(in: Self.article))
        let data = ArticlePDF.data(title: title, markdown: Self.article, date: Self.date)
        Self.save(data, as: "article")
        let document = try #require(PDFDocument(data: data))
        let text = words(document)

        #expect((3...6).contains(document.pageCount))
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == title)
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == ArticlePDF.page.size)
        #expect(text.components(separatedBy: "La inflación en España: causas").count >= 2)
        for part in ["subida general y sostenida", "de diciembre de 2026", "Qué productos suben más", "¿Y ahora?", "Alimentos y bebidas", "Media anual del índice", "Alimentación", "926 euros", "inflación", "Los fertilizantes", "1 / \(document.pageCount)", "ine.es"] {
            #expect(text.contains(part), "\(part)")
        }
        #expect(!text.contains("**"))
        #expect(!text.contains("](http"))
        #expect(!text.contains("\"type\""))
    }

    @Test func newsKeepTheirLinksAndBylines() throws {
        let data = ArticlePDF.data(title: "Dame las noticias más nuevas de Girona", markdown: Self.news, date: Self.date)
        Self.save(data, as: "news")
        let document = try #require(PDFDocument(data: data))
        #expect(words(document).contains("sport.es · 16 de diciembre a las 23:15"))
        #expect(words(document).contains("QuietGPT"))
        #expect(Set(links(document).map { $0.url.host() ?? "" }) == ["www.sport.es", "www.basquetgirona.com"])
    }

    @Test func fullLinesReachTheRightEdge() {
        let text = PDFInk.plain(String(repeating: "Una frase normal con varias palabras. ", count: 20), style: .body)
        let lines = PDFInk.lines(text, width: 300, justified: true)
        #expect(lines.count > 3)
        #expect(lines.dropLast().allSatisfy { abs(PDFInk.width($0) - 300) < 0.5 })
        #expect(PDFInk.width(lines[lines.count - 1]) <= 300)
        #expect(PDFInk.lines(text, width: 300).count == lines.count)
    }

    @Test func linksOpenTheRightPage() throws {
        let document = try #require(PDFDocument(data: ArticlePDF.data(title: "Prueba", markdown: Self.article, date: Self.date)))
        let links = links(document)

        #expect(Set(links.map { $0.url.host() ?? "" }) == ["www.ine.es", "es.wikipedia.org", "www.ecb.europa.eu"])
        let wiki = try #require(links.first { $0.url.host() == "es.wikipedia.org" })
        #expect(wiki.url.absoluteString == "https://es.wikipedia.org/wiki/Inflaci%C3%B3n")
        #expect(wiki.text.contains("Wikipedia"))
    }

    @Test func aHeadingNeverEndsAPage() throws {
        for extra in 0..<40 {
            let filler = Array(repeating: "Línea corta.", count: extra).joined(separator: "\n\n")
            let sections = (0..<14).map { "## Sección \($0)\n\n" + String(repeating: "Una frase normal con varias palabras. ", count: 14) }.joined(separator: "\n\n")
            let document = try #require(PDFDocument(data: ArticlePDF.data(title: "Título", markdown: filler + "\n\n" + sections, date: Self.date)))
            for index in 0..<document.pageCount {
                let lines = (document.page(at: index)?.string ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.contains(" / ") && $0 != "Título" && $0 != "QuietGPT" }
                #expect(lines.last?.hasPrefix("Sección") != true, "extra \(extra), page \(index)")
            }
        }
    }

    @Test func aLongTextFillsManyPages() throws {
        let long = (0..<5).map { "# Parte \($0 + 1)\n\n" + Self.article.replacingOccurrences(of: "# La inflación", with: "## La inflación") }.joined(separator: "\n\n")
        let data = ArticlePDF.data(title: "Un título muy largo que ocupa más de una línea en la portada y también en el pie de cada página del documento", markdown: long, date: Self.date)
        Self.save(data, as: "long")
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount >= 15)
        #expect(words(document).contains("\(document.pageCount) / \(document.pageCount)"))
    }

    @Test func aShortTextIsOnePage() throws {
        let document = try #require(PDFDocument(data: ArticlePDF.data(title: "Hola", markdown: "Un párrafo.", date: Self.date)))
        #expect(document.pageCount == 1)
    }

    @Test(arguments: ["", "   \n\n", "#", "```chart", "|", "- ", ">", "1. ", "```\n```", "\u{0}\u{7}", "[](https://a.es)", "[x](javascript:alert(1))"])
    func smallOddInputMakesADocument(markdown: String) {
        for title in ["", "T"] {
            #expect(PDFDocument(data: ArticlePDF.data(title: title, markdown: markdown, date: Self.date))?.pageCount == 1)
        }
    }

    @Test func oddInputMakesADocument() throws {
        let data = ArticlePDF.data(title: String(repeating: "Título", count: 40), markdown: Self.odd, date: Self.date)
        Self.save(data, as: "odd")
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount > 3)
        #expect(words(document).contains("日本語"))
        #expect(!words(document).contains("Broken"))
    }

    @Test func chartsOfEveryShapeDraw() throws {
        let many = (1...24).map { "\"Etiqueta número \($0)\"" }.joined(separator: ",")
        let numbers = (1...24).map { String($0 * 7 % 40) }.joined(separator: ",")
        let years = (2001...2024).map { "\"\($0)\"" }.joined(separator: ",")
        let markdown = """
        ```chart
        {"type":"bar","title":"Muchas filas, cuatro series","labels":[\(many)],"series":[{"name":"A","values":[\(numbers)]},{"name":"B","values":[\(numbers)]},{"name":"C","values":[\(numbers)]},{"name":"D","values":[\(numbers)]}]}
        ```

        ```chart
        {"type":"bar","title":"Veinticuatro años","unit":"millones","labels":[\(years)],"values":[\(numbers)]}
        ```

        ```chart
        {"type":"line","title":"Cuatro líneas","unit":"€","labels":["Enero","Febrero","Marzo","Abril","Mayo","Junio"],"series":[{"name":"Madrid","values":[1200,1300,1250,1400,1500,1550]},{"name":"Barcelona","values":[1100,1350,1300,1450,1480,1600]},{"name":"Valencia","values":[800,820,860,900,950,1000]},{"name":"Sevilla","values":[700,690,720,760,800,790]}]}
        ```

        ```chart
        {"type":"bar","title":"Crecimiento con negativos","unit":"%","labels":["2019","2020","2021","2022"],"values":[2,-11.2,6.4,5.8]}
        ```

        ```chart
        {"type":"bar","title":"Saldo por región","unit":"millones de €","labels":["Comunidad de Madrid","Principado de Asturias","Región de Murcia","Castilla y León","Comunidad Valenciana"],"values":[320.5,-45,-12.3,80,-150]}
        ```

        ```chart
        {"type":"pie","title":"Ocho partes","labels":["Uno","Dos","Tres","Cuatro","Cinco","Seis","Siete","Una etiqueta larga con muchas palabras"],"values":[30,20,15,10,9,8,5,3]}
        ```
        """
        let data = ArticlePDF.data(title: "Gráficos", markdown: markdown, date: Self.date)
        Self.save(data, as: "charts")
        #expect(try #require(PDFDocument(data: data)).pageCount >= 2)
    }

    @Test(arguments: [(0.0, 0.0), (5, 5), (-3, 8), (0, 1e15), (-1e15, 1e15), (1e-9, 2e-9), (0, 1e-300), (99.99, 100)])
    func ticksCoverTheValues(low: Double, high: Double) {
        let ticks = ArticleChart.ticks(from: low, to: high)
        #expect((2...10).contains(ticks.count))
        #expect(zip(ticks, ticks.dropFirst()).allSatisfy { $0 < $1 })
        #expect((ticks.first ?? 0) <= low + abs(low) * 1e-6 && (ticks.last ?? 0) >= high - abs(high) * 1e-6)
    }

    @Test func plainTextHasNoMarks() {
        let text = ArticlePDF.plainText(title: "Título", markdown: Self.article)
        #expect(text.hasPrefix("Título"))
        #expect(text.contains("2022: 8.4") || text.contains("2022: 8,4"))
        #expect(!text.contains("**") && !text.contains("```") && !text.contains("]("))
    }
}
