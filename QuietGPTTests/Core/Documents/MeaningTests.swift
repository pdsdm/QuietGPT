import Foundation
import PDFKit
import Testing
@testable import QuietGPT

@MainActor
struct MeaningTests {
    nonisolated static let bundle = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Convert/bundles/granite-embed-app")

    nonisolated static var isPresent: Bool {
        FileManager.default.fileExists(atPath: bundle.appending(path: "manifest.json").path)
    }

    private static let engine = MeaningEngine(folder: bundle)

    private static let documents = [
        ("Contrato.txt", "La renta mensual de la vivienda será de 850 euros, pagadera los cinco primeros días de cada mes.\n\nQueda prohibida la tenencia de animales domésticos sin autorización escrita del propietario.\n\nEl presente contrato tendrá una duración de cinco años a contar desde el 1 de septiembre de 2025."),
        ("Trabajo.txt", "Employees receive 23 days of paid vacation per year. Unused days expire at the end of March.\n\nThe laptop warranty covers hardware defects for two years from the date of purchase."),
        ("Escola.txt", "Les classes extraescolars de música comencen el 3 d'octubre i es fan els dimarts a la tarda.\n\nLa quota del menjador escolar és de 6,54 euros per dia i es cobra a final de mes."),
    ]

    private func makeLibrary() async throws -> (library: LocalLibrary, folder: URL) {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let library = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: Self.engine))
        for (name, text) in Self.documents {
            try library.add(LibraryImport(name: name, data: Data(text.utf8), text: text))
        }
        await library.sync()
        return (library, folder)
    }

    @Test(.enabled(if: isPresent), arguments: [
        ("cuánto pago de alquiler", [7591, 103122, 39711, 294, 92672]),
        ("Quina és la data de finalització del contracte?", [2175, 1473, 9322, 516, 1191, 294, 1670, 86044, 1036, 6588, 68, 30]),
        ("La renta mensual de la vivienda es de 850 euros, pagadera los cinco primeros días de cada mes.", [4500, 128825, 122281, 294, 516, 67765, 834, 294, 180, 24387, 20162, 11, 4357, 34017, 1354, 27827, 50688, 18661, 294, 8132, 3819, 13]),
    ] as [(String, [Int32])])
    func splitsTextLikeTheOriginal(text: String, tokens: [Int32]) throws {
        #expect(try WordPieces(file: Self.bundle.appending(path: "words.bin")).encode(text) == tokens)
    }

    @Test(.enabled(if: isPresent), arguments: [
        ("cuánto pago de alquiler", "Contrato.txt", "850 euros"),
        ("puedo tener perro en el piso?", "Contrato.txt", "animales"),
        ("cuántos días de vacaciones tengo", "Trabajo.txt", "23 days"),
        ("quant costa dinar a l'escola", "Escola.txt", "6,54"),
    ])
    func findsTheMeaningInOtherWords(question: String, name: String, words: String) async throws {
        let (library, folder) = try await makeLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = try #require(await library.recall(question, asked: false))
        #expect(library.files.first { $0.id == found.places.first?.fileID }?.name == name)
        #expect(found.context.contains(words))
    }

    @Test(.enabled(if: isPresent), arguments: ["hola", "capital de Francia", "escribe un poema sobre el mar", "how do black holes form", "qué tiempo hará mañana", "cuánto pagó Elon Musk por Twitter", "can I freeze cooked rice", "qué me recomiendas para cenar", "do I need a visa for Japan"])
    func leavesOtherQuestionsAlone(question: String) async throws {
        let (library, folder) = try await makeLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await library.recall(question, asked: false) == nil)
    }

    @Test(.enabled(if: isPresent)) func readsTheSavedIndexAndForgetsAFile() async throws {
        let (library, folder) = try await makeLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saved = folder.appending(path: MeaningIndex.folderName)
        #expect(try FileManager.default.contentsOfDirectory(atPath: saved.path).count == 3)
        let again = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: Self.engine))
        await again.sync()
        #expect(await again.recall("cuánto pago de alquiler", asked: false) != nil)
        let contract = try #require(library.files.first { $0.name == "Contrato.txt" })
        try library.remove(contract)
        for _ in 0..<100 where FileManager.default.fileExists(atPath: saved.appending(path: contract.id.uuidString).path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: saved.path).count == 2)
        #expect(await library.related(to: "cuánto pago de alquiler", besides: []).allSatisfy { $0.name != "Contrato.txt" })
    }

    @Test func worksWithoutTheEngine() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: MeaningEngine(folder: nil)))
        try library.add(LibraryImport(name: "a.txt", data: Data("La renta es de 850 euros.".utf8), text: "La renta es de 850 euros."))
        await library.sync()
        #expect(await library.recall("la renta", asked: true) == nil)
    }

    @Test(.enabled(if: isPresent), arguments: [
        ("cuánto pago de alquiler", "Pagas **850 euros** al mes.", ["850 euros"]),
        ("can I have a dog?", "You need written permission from the owner to keep a pet.", ["animales"]),
        ("how much vacation do I have", "- You have 23 days of vacation per year.\n- Days that you do not use expire at the end of March.", ["23 days", "end of March"]),
        ("quant costa dinar a l'escola", "6,54 € al dia.", ["6,54"]),
        ("cuánto dura la garantía del portátil", "La garantía dura dos años desde la compra.", ["warranty"]),
    ])
    func marksTheSentencesBehindTheAnswer(question: String, answer: String, words: [String]) async throws {
        let (library, folder) = try await makeLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = try #require(await library.recall(question, asked: true))
        let place = try #require(await library.evidence(for: answer, question: question, in: found.places))
        let file = try #require(library.files.first { $0.id == place.fileID })
        let marked = (place.marks ?? []).map { (file.text as NSString).substring(with: $0.range) }
        #expect(marked.count == words.count)
        for word in words {
            #expect(marked.contains { $0.contains(word) })
        }
    }

    @Test(.enabled(if: isPresent), arguments: ["I can't find that in your files.", "No aparece en tus documentos.", "Hola, ¿en qué te ayudo?", "París es la capital de Francia."])
    func marksNothingForAnAnswerFromElsewhere(answer: String) async throws {
        let (library, folder) = try await makeLibrary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = try #require(await library.recall("cuánto pago de alquiler", asked: true))
        #expect(await library.evidence(for: answer, question: "cuánto pago de alquiler", in: found.places) == nil)
    }

    @Test(arguments: [
        ("¿Cuánto pago de alquiler?", true), ("Quant em va costar l'hotel de Lisboa?", true), ("¿Cuánto pagué de luz en noviembre?", true),
        ("¿Cuánta fianza me tienen que devolver?", true), ("¿Dónde trabajé en 2019?", true), ("What time is my flight?", true),
        ("¿Cuánto gasté en luz cada mes y por qué subió en agosto?", true), ("Which job offer is better for me?", true),
        ("busca en internet cuánto pago de impuestos", false), ("capital de Francia", false), ("alquiler medio en Barcelona", false),
        ("qué tengo mañana en el calendario", false), ("recuérdame pagar mi alquiler mañana", false),
    ])
    func looksInFilesBeforeTheWeb(question: String, first: Bool) {
        #expect(SearchIntent.looksInFilesFirst(question) == first)
    }

    @Test(.enabled(if: isPresent), arguments: ["¿Cuánta fianza me tienen que devolver?", "how much deposit do I get back?"])
    func readsTheAmountOnAnotherPage(question: String) async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: Self.engine))
        DebugFiles.fill(library)
        await library.sync()
        let found = try #require(await library.recall(question, asked: false))
        #expect(found.places.first?.page == 1)
        #expect(found.context.contains("1,880"))
        let answer = "La fianza es de **1.880 €**, dos meses de renta.\n\n- El propietario la devuelve en 30 días después de que entregues las llaves.\n- Se resta el costo de cualquier daño causado por el inquilino."
        let place = try #require(await library.evidence(for: answer, question: question, in: found.places))
        let file = try #require(library.files.first { $0.id == place.fileID })
        let pages = await PageStore.shared.pages(of: file, original: library.original(file))
        let marked = (place.marks ?? []).map { (pages[$0.page] as NSString).substring(with: $0.range) }
        #expect(marked.contains { $0.contains("1,880") })
        #expect(marked.contains { $0.contains("returns the deposit") })
        #expect(!marked.contains { $0.contains("community") })
    }

    @Test(arguments: [("¿Cuánta fianza me devuelven?", true), ("quant costa", true), ("how much is it", true), ("¿Cuándo acaba el contrato?", false)])
    func knowsWhenAQuestionAsksForAnAmount(question: String, amount: Bool) {
        #expect(SearchIntent.asksAmount(question) == amount)
    }

    @Test(arguments: [("Deposit: 1,880 €", 1), ("$40 each month", 1), ("Rent: 940 € Deposit: 1,880 €", 2), ("850 euros", 1), ("30 days of notice", 0)])
    func countsAmountsOfMoney(text: String, count: Int) {
        #expect(SearchIntent.amounts(in: text) == count)
    }

    @Test(.enabled(if: isPresent), arguments: [
        ("Quant em va costar l'hotel de Lisboa?", ["Lisbon trip.pdf"]),
        ("¿Cuánto pago de alquiler?", ["Rental contract.pdf"]),
        ("¿Mi seguro cubre una tubería rota?", ["Home insurance.pdf"]),
        ("¿Cuánta fianza me tienen que devolver?", ["Rental contract.pdf"]),
        ("¿Cuánto me costó el viaje a Lisboa?", ["Lisbon trip.pdf"]),
        ("¿Cuándo se renueva mi seguro?", ["Rental contract.pdf", "Home insurance.pdf"]),
        ("How much do I pay for rent and home insurance?", ["Rental contract.pdf", "Home insurance.pdf"]),
        ("¿Cuánto pago al mes de luz y alquiler?", ["Rental contract.pdf", "Electricity bill.pdf"]),
        ("¿Dónde trabajé en 2019?", ["CV.pdf"]),
        ("Where did I work in 2020?", ["CV.pdf"]),
        ("Where did I work?", ["CV.pdf"]),
        ("¿Dónde trabajo ahora?", ["CV.pdf"]),
        ("what was my job in 2019", ["CV.pdf"]),
        ("what is my job", ["CV.pdf"]),
        ("¿Cuál es mi trabajo?", ["CV.pdf"]),
        ("¿En qué empresa estaba en 2020?", ["CV.pdf"]),
        ("On vaig treballar el 2021?", ["CV.pdf"]),
        ("compare my rental deposit and my hotel deposit", ["Rental contract.pdf", "Lisbon trip.pdf"]),
    ] as [(String, [String])])
    func readsOnlyTheFilesThatTheQuestionNeeds(question: String, names: [String]) async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: Self.engine))
        DebugFiles.fill(library)
        await library.sync()
        let found = try #require(await library.recall(question, asked: false))
        let read = Set(found.places.compactMap { place in library.files.first { $0.id == place.fileID }?.name })
        #expect(read == Set(names))
    }

    @Test(.enabled(if: isPresent)) func saysThatTheYearIsInThePeriod() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: Self.engine))
        DebugFiles.fill(library)
        await library.sync()
        let found = try #require(await library.recall("¿Dónde trabajé en 2019?", asked: false))
        #expect(found.context.contains("The year 2019 is in this period: Product designer, Alba Studio, 2018 – 2022"))
        #expect(!found.context.contains("in this period: Lead designer"))
        for question in ["¿Dónde trabajo ahora?", "Where do I work now?", "On treballo?"] {
            let now = try #require(await library.recall(question, asked: false))
            #expect(now.context.contains("This period continues today: Lead designer, Northwind"))
            #expect(!now.context.contains("continues today: Product designer"))
            #expect(now.context.contains("2022 – now\nProduct designer, Alba Studio, 2018 – 2022\n"))
        }
        let named = try #require(await library.passages(for: "@CV.pdf ¿dónde trabajé en 2019?", previous: nil))
        #expect(named.context.contains("The year 2019 is in this period: Product designer, Alba Studio"))
    }

    @Test(arguments: [
        ("Alba Studio, 2018 – 2022", [2018...2022]), ("2018-2022", [2018...2022]), ("09/2018 - 06/2022", [2018...2022]),
        ("Sept. 2018 – Jun 2022", [2018...2022]), ("de 2018 a 2022", [2018...2022]), ("from March 2018 to June 2022", [2018...2022]),
        ("desde el 1 de septiembre de 2018 hasta el 30 de junio de 2022", [2018...2022]), ("curso 2018-19", [2018...2019]),
        ("Northwind, 2022 – now", [2022...2026]), ("2022 - actualidad", [2022...2026]), ("2022 – l'actualitat", [2022...2026]), ("desde marzo de 2022", [2022...2026]),
        ("2018 – 2020, 2021 – now", [2018...2020, 2021...2026]),
        ("2010-09-12", []), ("Total: 2018 €", []), ("In 2018 we won. In 2022 we lost.", []), ("Ref. 20182022", []), ("2022 – 2018", []),
    ] as [(String, [ClosedRange<Int>])])
    func findsPeriodsOfYears(text: String, years: [ClosedRange<Int>]) {
        #expect(YearSpans.spans(in: text, now: 2026).map(\.years) == years)
    }

    @Test(arguments: [
        ("¿Dónde trabajé en 2019?", false), ("Where did I work in 2019?", false), ("On vaig treballar el 2019?", false), ("¿Cuánto me costó el hotel?", false),
        ("Where did Einstein work in 1905?", true), ("¿Cuánto vale el cobre?", true), ("¿Qué es tierra firme?", true), ("¿Quién ganó en 2019?", true), ("where did he work", true), ("¿Dónde trabajó Einstein?", true),
    ])
    func questionsAboutTheUserStayOnTheIPhone(question: String, search: Bool) {
        #expect(SearchIntent.maySearch(question) == search)
    }

    @Test(arguments: [
        ("¿Dónde trabajé en 2019?", true), ("what was my job in 2019", true), ("On vaig treballar?", true),
        ("Where did Einstein work?", false), ("¿Cuánto gano en mi trabajo?", false), ("¿Dónde viví en 2019?", false), ("¿En qué empresa trabajaba Steve Jobs?", false),
    ])
    func knowsWhenAQuestionIsAboutTheUsersJob(question: String, career: Bool) {
        #expect(SearchIntent.asksCareer(question) == career)
    }

    @Test(arguments: [("¿Dónde trabajo ahora?", true), ("Where do I work?", true), ("what is my job", true), ("¿Cuál era mi trabajo?", false), ("Where did I work in 2019?", false), ("who is the king now", false)])
    func knowsWhenAQuestionIsAboutTheCurrentJob(question: String, current: Bool) {
        #expect(SearchIntent.asksCurrentJob(question) == current)
    }

    @Test func aPeriodThatContinuesIncludesThisYear() {
        let year = Calendar(identifier: .gregorian).component(.year, from: .now)
        #expect(YearSpans.notes(for: [year], in: ["Northwind, 2022 – now", "Alba, 2018 – 2022"]) == ["The year \(year) is in this period: Northwind, 2022 – now"])
    }

    @Test(arguments: [(0, CGRect(x: 20, y: 40, width: 200, height: 20)), (90, CGRect(x: 340, y: 20, width: 20, height: 200)), (180, CGRect(x: 180, y: 340, width: 200, height: 20))])
    func aMarkIsOnTheSameWordsWhenThePageIsTurned(rotation: Int, expected: CGRect) {
        let page = PDFPage()
        page.setBounds(CGRect(x: 0, y: 0, width: 200, height: 200), for: .mediaBox)
        page.setBounds(CGRect(x: 0, y: 0, width: 200, height: 200), for: .cropBox)
        page.rotation = rotation
        let placed = PageMarks.place(CGRect(x: 10, y: 170, width: 100, height: 10), on: page, in: CGSize(width: 400, height: 400))
        #expect(placed.integral == expected)
    }

    @Test(arguments: [("1 / 3", true), ("12", true), ("Página 4 de 9", true), ("- 2 -", true), ("Deposit: 1,880 €", false), ("940 €", false), ("1 September", false)])
    func theBoxLeavesOutThePageNumber(line: String, number: Bool) {
        #expect(DocumentReading.isPageNumber(line) == number)
    }

    @Test func marksASentenceOverTwoLinesAndNotTheHeading() throws {
        let page = "3. Rent\nThe rent is 940 € each month. The tenant pays in the first five\ndays of the month by bank transfer.\nDeposit: 1,880 €"
        let place = DocumentPlace(fileID: UUID(), passage: Passage(page: 0, range: NSRange(location: 0, length: (page as NSString).length), text: page))
        let evidence = AnswerEvidence(answer: "You pay in the first five days of the month, by bank transfer.", places: [place], pages: [place.fileID: [page]])
        let mark = try #require(evidence.best()?.marks.first)
        #expect((page as NSString).substring(with: mark.range) == "The tenant pays in the first five\ndays of the month by bank transfer.")
    }

    @Test func dividesAVeryLongLine() {
        let sentence = "El inquilino paga la renta en los cinco primeros días del mes. "
        let text = String(repeating: sentence, count: 40) + String(repeating: "x", count: 1500)
        let passages = PassageIndex.passages(in: [text])
        #expect(passages.count > 5)
        #expect(passages.allSatisfy { $0.text.count <= 1000 })
        #expect(passages.allSatisfy { NSMaxRange($0.range) <= (text as NSString).length })
    }

    @Test func aPageWithTheWordsIsNotShownTwice() {
        let id = UUID()
        let passage = { MeaningHit(fileID: id, passage: Passage(page: $0, range: NSRange(location: 0, length: 5), text: "Rent and costs"), score: 1) }
        let words = FileSearch.hits(for: "rent", fileID: id, name: "a", pages: ["rent", "costs"])
        let related = FileSearch.related([passage(0), passage(1)], besides: words, names: [id: "a"])
        #expect(related.map(\.page) == [1])
        #expect(related.first?.place?.page == 1)
    }
}
