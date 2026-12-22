import Foundation
import Testing
@testable import QuietGPT

struct SourceCheckTests {
    private func check(_ answer: String, sources: String, question: String = "") -> String {
        SourceCheck(sources: sources, question: question).checked(answer)
    }

    private let cup = "El campeón fue Argentina, liderado por Lionel Messi, que derrotó en la final por 4-2 en los tiros desde el punto penal a Francia, luego de haber empatado 3-3. Argentina ganó en 2022 por tercera vez."
    private let tower = "The tower is 330 metres (1,083 ft) tall. A broadcasting aerial was added at the top of the tower in 1957."

    @Test func removesFalseClaimsAndKeepsTheRest() {
        #expect(check("Fue el tercer título para Argentina (primera vez fuera de Sudamérica en Asia).", sources: cup) == "Fue el tercer título para Argentina.")
        #expect(check("Argentina ganó el Mundial de 2022, siendo su tercera corona mundial y la primera fuera de Sudamérica.", sources: cup) == "Argentina ganó el Mundial de 2022.")
        #expect(check("The Eiffel Tower stands **330 metres** (about **1,083 ft**) tall. This measurement reflects its original height.", sources: tower) == "The Eiffel Tower stands **330 metres** (about **1,083 ft**) tall.")
    }

    @Test func rejectsAClaimFromAnotherContext() {
        let sources = cup + " Fue la cuarta selección que se consagra fuera de su continente. Ecuador fue la primera selección sudamericana que marcó en el torneo."
        let answer = "Argentina derrotó a Francia en la final, coronándose por tercera vez y siendo la primera selección sudamericana fuera de su continente en ganar el torneo."
        #expect(check(answer, sources: sources) == "Argentina derrotó a Francia en la final.")
    }

    @Test func removesUnknownNumbers() {
        #expect(check("The tower is 330 m tall.\n\n- Height: 330 m\n- Final height: 324 m", sources: tower) == "The tower is 330 m tall.\n\n- Height: 330 m")
        #expect(check("The tower is 330 m tall.\n\n| A | B |\n|---|---|\n| Now | 330 m |\n| Old | 348.7 m |", sources: tower) == "The tower is 330 m tall.\n\n| A | B |\n|---|---|\n| Now | 330 m |")
    }

    @Test func keepsFormatsAndCalculations() {
        let sources = "2002: 1527190. 2025: 1717247."
        for answer in ["**2002:** 1 527 190 habitantes. **2025:** 1.717.247 habitantes.", "Aumento de 190 057 habitantes (≈12.4 %).", "Aumento de 190\u{202F}057 habitantes, un 12,4 % más.", "Tiene 1,7 millones de habitantes."] {
            #expect(check(answer, sources: sources) == answer)
        }
        #expect(check("1. Tenía 1 527 190 habitantes en 2002.", sources: sources) == "1. Tenía 1 527 190 habitantes en 2002.")
    }

    @Test func keepsClaimsThatTheSourceMakes() {
        let answer = "Fue la primera selección africana en llegar a semifinales."
        #expect(check(answer, sources: "Marruecos fue la primera selección africana que alcanzó las semifinales.") == answer)
    }

    @Test func saysWhenNothingIsConfirmed() {
        #expect(check("Mide 999 metros.", sources: tower).hasPrefix("Mide 999 metros.\n\n"))
    }
}
