import Testing
@testable import QuietGPT

struct PDFRequestTests {
    @Test(arguments: [
        ("hazme un PDF sobre la inflación", "la inflación"),
        ("Hazme un pdf completo sobre la guerra civil española, por favor.", "la guerra civil española"),
        ("¿Puedes hacerme un PDF sobre cómo funciona un motor diésel?", "cómo funciona un motor diésel"),
        ("quiero un PDF de 3 páginas sobre el café", "el café"),
        ("Hazme un PDF de la historia de Roma", "historia de Roma"),
        ("créame un documento PDF que explique los agujeros negros", "los agujeros negros"),
        ("un PDF sobre volcanes", "volcanes"),
        ("hazme un PDF con las noticias de hoy", "las noticias de hoy"),
        ("hazme un resumen en PDF sobre la fotosíntesis", "la fotosíntesis"),
        ("Escribe un artículo sobre la inflación en PDF", "Escribe un artículo sobre la inflación"),
        ("Explícame la inflación y hazme un PDF", "Explícame la inflación"),
        ("Explícame la inflación en un PDF", "Explícame la inflación"),
        ("make me a PDF about black holes", "black holes"),
        ("Can you create a long PDF report on the history of tea, please?", "the history of tea"),
        ("PDF about black holes", "black holes"),
        ("Write a report about solar power as a PDF", "Write a report about solar power"),
        ("Research the Roman Empire and make a PDF", "Research the Roman Empire"),
        ("fes-me un PDF sobre l'energia solar", "l'energia solar"),
        ("Escriu un article sobre Gaudí en format PDF", "Escriu un article sobre Gaudí"),
        ("fais-moi un PDF sur la Révolution française", "la Révolution française"),
        ("Erstelle mir ein PDF über schwarze Löcher", "schwarze Löcher"),
    ])
    func findsTheTopic(prompt: String, topic: String) {
        #expect(PDFRequest.detect(prompt) == .topic(topic))
        #expect(PDFRequest.question(in: prompt) == topic)
    }

    @Test(arguments: [
        "pásalo a PDF", "Pásamelo a pdf porfa", "conviértelo en un PDF", "hazme un pdf de esto", "ponme eso en un PDF",
        "hazme un PDF", "Hazme un PDF con esto", "en PDF, por favor", "¿Puedes pasar esto a PDF?", "guárdalo como PDF",
        "hazme un PDF de lo que has dicho", "hazme un PDF sobre esto", "quiero un PDF de tu última respuesta", "pasa la respuesta a PDF",
        "guarda la receta en PDF", "vale, ahora hazme un PDF para enviar a mi jefe", "exporta todo esto en formato PDF",
        "convert that to a PDF", "Turn this into a PDF", "make it a PDF", "Make a PDF of that", "save the last answer as a PDF",
        "Can you export it as PDF?", "PDF please", "create a PDF from your answer", "give me that in PDF", "put it in a pdf file",
        "passa-ho a PDF", "fes-me un PDF d'això", "converteix això en un PDF", "mets ça en PDF", "mach daraus ein PDF", "Hazlo PDF",
    ])
    func findsThePreviousAnswer(prompt: String) {
        #expect(PDFRequest.detect(prompt) == .previous)
    }

    @Test(arguments: [
        "resume este pdf", "what does the PDF say", "@file.pdf what is the total?", "how do I edit a PDF?", "¿Cómo hago un PDF?",
        "¿Qué dice el PDF?", "summarize this PDF", "what is a PDF?", "hazme un resumen de este PDF", "hazme un resumen del PDF",
        "make a summary of the PDF", "traduce el PDF al inglés", "I want to edit a PDF", "quiero firmar un PDF", "hazme un resumen de informe.pdf",
        "Is PDF better than Word?", "puedo unir dos PDF?", "com edito un PDF?", "convert my file to PDF for free online tools",
        "open the PDF", "léeme el PDF", "háblame de la inflación", "", "   ", "I hate PDF files", "convierte el archivo a PDF",
        "Which app makes a PDF from photos?", "find me a PDF of the manual", "comment modifier un PDF ?", "wie bearbeite ich ein PDF?",
    ])
    func ignoresOtherMessages(prompt: String) {
        #expect(PDFRequest.detect(prompt) == nil)
        #expect(PDFRequest.question(in: prompt) == prompt)
    }

    @Test func aLongPasteIsNotARequest() {
        #expect(PDFRequest.detect("hazme un PDF sobre " + String(repeating: "texto ", count: 200)) == nil)
    }

    @Test func seesRefusals() {
        #expect(PDFRequest.isRefusal("I'm sorry, I can't help with that."))
        #expect(PDFRequest.isRefusal("Lo siento, no puedo ayudarte con eso."))
        #expect(!PDFRequest.isRefusal("Inflation is a rise in prices."))
        #expect(!PDFRequest.isRefusal("Lo siento por la espera. " + String(repeating: "La inflación sube. ", count: 40)))
    }
}
