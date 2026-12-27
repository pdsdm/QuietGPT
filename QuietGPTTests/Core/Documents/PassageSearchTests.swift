import Foundation
import PDFKit
import Testing
import UIKit
@testable import QuietGPT

enum SamplePDF {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    static func make(_ pages: [[(text: String, rect: CGRect)]], password: String? = nil) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        if let password {
            format.documentInfo = [kCGPDFContextUserPassword as String: password, kCGPDFContextOwnerPassword as String: password]
        }
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { context in
            for blocks in pages {
                context.beginPage()
                for block in blocks {
                    (block.text as NSString).draw(in: block.rect, withAttributes: [.font: UIFont.systemFont(ofSize: 12)])
                }
            }
        }
    }

    static func block(_ text: String, x: CGFloat = 50, y: CGFloat, width: CGFloat = 495) -> (text: String, rect: CGRect) {
        (text, CGRect(x: x, y: y, width: width, height: 200))
    }

    static let handbook = make([
        [
            block("Manual de la residencia\nEl desayuno se sirve cada mañana de 7:30 a 10:30 en el comedor de la planta baja.", y: 50),
            block("La biblioteca abre de lunes a viernes. El préstamo de libros dura quince días.", y: 140),
        ],
        [
            block("Matrícula y pagos\nEl importe de la matrí-\ncula es de 350 euros y se paga por transferencia antes del 15 de septiembre.", y: 50),
            block("Cancellation policy\nYou can cancel your booking without cost up to 48 hours before arrival, from your account page.", y: 200),
        ],
        [
            block("The garage in the basement is reserved for residents with a card.", x: 50, y: 50, width: 230),
            block("The laundry room is on the second floor. Each wash costs three euros.", x: 320, y: 50, width: 230),
            block("Sala de estudio    Planta 4    Abierta toda la noche\nGimnasio    Planta 1    Cerrado los domingos", y: 300),
        ],
    ])
}

struct PassageSearchTests {
    private let pages = DocumentReading.pages(of: SamplePDF.handbook)

    private func best(_ question: String) -> Passage? {
        PassageIndex(pages: pages).search(question).first
    }

    @Test(arguments: [
        ("oye, ¿dónde puedo ver a qué hora se sirve el desayuno?", 0, "desayuno"),
        ("¿Cuánto cuesta la matricula?", 1, "350 euros"),
        ("Where can I cancel my booking?", 1, "48 hours"),
        ("Where is the laundry room?", 2, "second floor"),
        ("¿En qué planta está el gimnasio?", 2, "Gimnasio"),
        ("¿Cuándo abre la biblioteca?", 0, "biblioteca"),
    ])
    func findsTheRightPassage(question: String, page: Int, words: String) throws {
        let match = try #require(best(question))

        #expect(match.page == page)
        #expect(match.text.contains(words))
    }

    @Test(arguments: ["¿Cuál es la contraseña del wifi?", "Who won the world cup?", "oye, ¿dónde puedo ver esto?", "¿Hay piscina para el desayuno de los perros?", ""])
    func saysNotFound(question: String) {
        #expect(best(question) == nil)
    }

    @Test(arguments: [("A quina hora és l'esmorzar?", 0), ("On puc anul·lar la reserva?", 1), ("Quan obre la biblioteca?", 2)])
    func findsCatalanPassages(question: String, page: Int) {
        let index = PassageIndex(pages: [
            "L'esmorzar se serveix cada matí al menjador.",
            "Pots anul·lar les reserves des del teu compte.",
            "La biblioteca obre de dilluns a divendres.",
        ])

        #expect(index.search(question).first?.page == page)
    }

    @Test func aShortFileIsReadWhole() {
        let index = PassageIndex(pages: pages)
        let reading = index.reading([], limit: 4000, numbered: true)

        #expect(index.passages.allSatisfy { reading.contains($0.text) })
        #expect(reading.contains("Page 3:"))
    }

    @Test func aLongFileKeepsTheFoundPartAndItsNeighbours() throws {
        let long = (0..<80).map { "Section \($0) explains the topic number \($0) with enough words to fill one passage of text here." }
        let index = PassageIndex(pages: long)
        let found = index.passages[50]
        let reading = index.reading([found], limit: 900, numbered: true)

        #expect(reading.count < 1200)
        #expect([0, 49, 50, 51].allSatisfy { reading.contains(long[$0]) })
    }

    @Test func aLongFileWithNoMatchIsSampledToTheEnd() {
        let long = (0..<80).map { "Section \($0) explains the topic number \($0) with enough words to fill one passage of text here." }
        let reading = PassageIndex(pages: long).reading([], limit: 1000, numbered: false)

        #expect(reading.contains(long[0]))
        #expect(long[60...].contains { reading.contains($0) })
    }

    @Test(arguments: ["¿De qué va este documento?", "Resume el archivo", "What is this about?", "Summarize it", "De què tracta?"])
    func knowsAnOverviewQuestion(question: String) {
        #expect(PassageIndex.asksOverview(question))
    }

    @Test(arguments: ["¿Cuánto pago al mes?", "What about the deposit?", "¿Quién paga el agua?"])
    func otherQuestionsAreNotOverviews(question: String) {
        #expect(!PassageIndex.asksOverview(question))
    }

    @Test func joinsWordsCutAtTheEndOfALine() {
        #expect(PassageIndex.joined(["El importe de la matrí-", "cula es"]) == "El importe de la matrícula es")
        #expect(PassageIndex.joined(["Jean-", "Paul"]) == "Jean- Paul")
        #expect(best("importe matrícula")?.text.contains("matrícula") == true)
    }

    @Test func rangesPointIntoThePage() throws {
        for passage in PassageIndex(pages: pages).passages {
            #expect(NSMaxRange(passage.range) <= (pages[passage.page] as NSString).length)
        }
        let match = try #require(best("Where is the laundry room?"))
        let cut = (pages[match.page] as NSString).substring(with: match.range)
        #expect(cut.contains("laundry"))
    }

    @Test(arguments: ["desayuno comedor", "importe matrícula euros", "cancel booking", "laundry room"])
    func boxCoversTheTextInsideThePage(question: String) throws {
        let data = SamplePDF.handbook
        let document = try #require(PDFDocument(data: data))
        let match = try #require(best(question))
        let page = try #require(document.page(at: match.page))

        let box = try #require(DocumentReading.box(on: page, range: match.range))

        #expect(page.bounds(for: .cropBox).contains(box))
        let inside = try #require(page.selection(for: box)?.string)
        let found = PassageIndex.terms(in: inside)
        #expect(PassageIndex.terms(in: question).allSatisfy(found.contains))
    }

    @Test func outOfRangeHasNoBox() throws {
        let document = try #require(PDFDocument(data: SamplePDF.handbook))
        let page = try #require(document.page(at: 0))

        #expect(DocumentReading.box(on: page, range: NSRange(location: 5000, length: 20)) == nil)
    }

    @Test func excerptStaysInTheLimit() {
        let index = PassageIndex(pages: pages)
        let excerpt = PassageIndex.excerpt(index.search("desayuno comedor biblioteca"), limit: 120, numbered: true)

        #expect(excerpt.count <= 120)
        #expect(excerpt.hasPrefix("Page 1: "))
    }

    @Test(.timeLimit(.minutes(1))) func longDocuments() throws {
        let filler = "Este párrafo habla de normas generales del edificio y de su uso diario por parte de todos.\n"
        let pages = (0..<300).map { String(repeating: filler, count: 40) + ($0 == 217 ? "La llave del trastero se recoge en recepción." : "") }

        let match = try #require(PassageIndex(pages: pages).search("¿Dónde está la llave del trastero?").first)

        #expect(match.page == 217)
    }
}

@MainActor
struct LibraryDocumentTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    private func imported(_ data: Data, name: String) throws -> LibraryImport {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(name)")
        try data.write(to: url)
        return try LibraryImport.read(url)
    }

    @Test func mentionedPDFGivesAPlaceAndKeepsTheFile() async throws {
        let library = LocalLibrary(folder: folder)
        let file = try library.add(LibraryImport(name: "manual.pdf", data: SamplePDF.handbook, text: "Manual"))
        let before = try Data(contentsOf: library.original(file))

        let found = try #require(await library.passages(for: "@manual.pdf where can I cancel my booking?", previous: nil))

        let place = try #require(found.places.first)
        #expect(place.fileID == file.id)
        #expect(place.page == 1)
        #expect(found.context.contains("48 hours"))
        #expect(found.context.contains("Page 2"))
        #expect(try Data(contentsOf: library.original(file)) == before)
    }

    @Test func otherFilesKeepTheExcerpt() async throws {
        let library = LocalLibrary(folder: folder)
        try library.add(LibraryImport(name: "notes.txt", data: Data("Cancel your booking".utf8), text: "Cancel your booking"))

        #expect(await library.passages(for: "@notes.txt cancel booking", previous: nil) == nil)
        #expect(await library.passages(for: "cancel booking", previous: nil) == nil)
    }

    @Test func rejectsLockedAndImageOnlyPDFs() {
        let locked = SamplePDF.make([[SamplePDF.block("Secret text", y: 50)]], password: "secret")
        let image = SamplePDF.make([[]])

        #expect(throws: LibraryImportError.self) { try imported(locked, name: "locked.pdf") }
        #expect(throws: LibraryImportError.self) { try imported(image, name: "scan.pdf") }
    }
}
