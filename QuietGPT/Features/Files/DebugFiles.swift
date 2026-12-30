#if DEBUG
import UIKit

enum DebugFiles {
    static var layout: String? { UserDefaults.standard.string(forKey: "QuietGPTFilesLayout") }
    static var search: String? { UserDefaults.standard.string(forKey: "QuietGPTFilesSearch") }
    static var find: String? { UserDefaults.standard.string(forKey: "QuietGPTFind") }
    static var asks: Bool { UserDefaults.standard.bool(forKey: "QuietGPTFilesAsk") }

    private enum Style {
        case title, heading, body

        var font: UIFont {
            switch self {
            case .title: .systemFont(ofSize: 31, weight: .medium)
            case .heading: .systemFont(ofSize: 15, weight: .semibold)
            case .body: .systemFont(ofSize: 13.5)
            }
        }

        var gap: CGFloat {
            switch self {
            case .title: 6
            case .heading: 22
            case .body: 9
            }
        }
    }

    private static let documents: [(name: String, pages: [[(Style, String)]])] = [
        ("Rental contract.pdf", [
            [
                (.title, "Rental contract"),
                (.body, "Flat at 18 Olive Street, second floor"),
                (.heading, "1. The parties"),
                (.body, "The owner rents the flat to the tenant as a home. The tenant accepts the flat in the state that both parties saw on the day of the visit."),
                (.heading, "2. Time"),
                (.body, "The contract starts on 1 September and lasts one year. It renews each year, up to five years, unless one party gives notice 30 days before the end."),
                (.heading, "3. Rent"),
                (.body, "The rent is 940 € each month. The tenant pays in the first five days of the month by bank transfer."),
                (.body, "Monthly rent: 940 €"),
                (.body, "Deposit: 1,880 €"),
                (.body, "Community costs: Included"),
            ],
            [
                (.heading, "4. Deposit"),
                (.body, "The tenant gives a deposit of two months. The owner returns the deposit in 30 days after the tenant gives back the keys, less the cost of any damage."),
                (.heading, "5. Costs"),
                (.body, "The tenant pays water, electricity and internet. The owner pays the community costs and the property tax."),
                (.heading, "6. Repairs"),
                (.body, "The owner pays for repairs that keep the flat fit to live in. The tenant pays for small repairs that come from daily use."),
                (.heading, "7. Pets"),
                (.body, "The tenant can have one pet. The tenant pays for any damage that the pet causes."),
            ],
            [
                (.heading, "8. End of the contract"),
                (.body, "After six months the tenant can leave with 30 days of notice. If the tenant leaves before that, the owner can keep one month of the deposit."),
                (.heading, "9. Keys"),
                (.body, "The tenant gets two sets of keys and does not make copies without permission."),
                (.heading, "Signed"),
                (.body, "The owner                 The tenant"),
            ],
        ]),
        ("CV.pdf", [
            [
                (.title, "Clara Vidal"),
                (.body, "Product designer, Barcelona"),
                (.heading, "Experience"),
                (.body, "Lead designer, Northwind, 2022 – now"),
                (.body, "Product designer, Alba Studio, 2018 – 2022"),
                (.body, "I lead a team of four. We design the booking app that 200 hotels use."),
            ],
            [
                (.heading, "Languages"),
                (.body, "Catalan and Spanish, native. English, advanced. French, basic."),
            ],
        ]),
        ("Electricity bill.pdf", [
            [
                (.title, "Electricity bill"),
                (.body, "1 to 30 November"),
                (.body, "Energy used, 182 kWh: 27.30 €"),
                (.body, "Power, 3.45 kW: 11.90 €"),
                (.body, "Total: 48.40 €"),
                (.heading, "Payment"),
                (.body, "We take the money from your bank account on 12 December."),
            ],
        ]),
        ("Lisbon trip.pdf", [
            [
                (.title, "Lisbon, four days"),
                (.heading, "Friday"),
                (.body, "Flight at 07:40, terminal 2. Leave the bags at the hotel in Graça. Lunch at the market."),
                (.heading, "Saturday"),
                (.body, "Tram 28 early, before the queue. Tile museum. Dinner booked at 21:00 for four."),
            ],
            [
                (.heading, "Sunday"),
                (.body, "Train to Sintra at 09:10. Take water and good shoes."),
                (.heading, "Costs"),
                (.body, "Flights 212 €"),
                (.body, "Hotel, with deposit 390 €"),
                (.body, "Trains and trams 31 €"),
            ],
        ]),
        ("Home insurance.pdf", [
            [
                (.title, "Home insurance"),
                (.heading, "What it covers"),
                (.body, "Water, fire, theft and broken glass. The limit for the contents is 25,000 €."),
                (.heading, "What it costs"),
                (.body, "The price is 186 € each year. It renews on 3 March."),
            ],
            [
                (.heading, "What it does not cover"),
                (.body, "Damage that comes from lack of care, and cash above 300 €."),
            ],
        ]),
        ("Bread recipe.pdf", [
            [
                (.title, "Country bread"),
                (.heading, "You need"),
                (.body, "Flour 500 g"),
                (.body, "Water 350 g"),
                (.body, "Salt 10 g"),
                (.body, "Yeast 3 g"),
                (.heading, "Steps"),
                (.body, "Mix and wait 30 minutes. Fold four times. Leave it in the fridge for 12 hours. Bake for 45 minutes at 230 degrees."),
            ],
        ]),
    ]

    private static let showcase: [(name: String, pages: [[(Style, String)]])] = [
        ("Electricity 2026.pdf", [[
            (.title, "Electricity 2026"),
            (.body, "Contract for 18 Olive Street, 3.45 kW"),
            (.heading, "Cost of each month"),
            (.body, "January: 96 €"), (.body, "February: 88 €"), (.body, "March: 71 €"), (.body, "April: 54 €"),
            (.body, "May: 43 €"), (.body, "June: 58 €"), (.body, "July: 92 €"), (.body, "August: 104 €"),
            (.body, "September: 67 €"), (.body, "October: 49 €"), (.body, "November: 62 €"), (.body, "December: 90 €"),
            (.heading, "Notes"),
            (.body, "The air conditioning was on each day from 1 July to 31 August. The electric heater was on from December to February."),
        ]]),
        ("Monthly budget.pdf", [[
            (.title, "Monthly budget"),
            (.body, "Net income: 2,400 €"),
            (.heading, "Where the money goes"),
            (.body, "Rent: 940 €"), (.body, "Food: 460 €"), (.body, "Savings: 400 €"),
            (.body, "Leisure: 260 €"), (.body, "Transport: 180 €"), (.body, "Bills: 160 €"),
        ]]),
        ("Job offers.pdf", [
            [
                (.title, "Two job offers"),
                (.heading, "Northwind"),
                (.body, "Salary: 52,000 € each year"), (.body, "Holidays: 23 days"), (.body, "Remote work: 2 days each week"), (.body, "Way to work: 45 minutes"),
                (.body, "The contract is permanent. The trial period is six months."),
            ],
            [
                (.heading, "Alba Studio"),
                (.body, "Salary: 47,000 € each year"), (.body, "Holidays: 30 days"), (.body, "Remote work: 4 days each week"), (.body, "Way to work: 15 minutes"),
                (.body, "The contract is permanent. The trial period is two months."),
            ],
        ]),
        ("Sales report 2026.pdf", [[
            (.title, "Sales report 2026"),
            (.body, "Revenue of each product, in thousands of euros"),
            (.heading, "Coffee machines"),
            (.body, "Q1: 120. Q2: 135. Q3: 128. Q4: 160."),
            (.heading, "Coffee subscriptions"),
            (.body, "Q1: 40. Q2: 62. Q3: 95. Q4: 140."),
            (.heading, "What happened"),
            (.body, "The subscription started to sell in hotels in July. A supplier delay stopped the machines for three weeks in August."),
        ]]),
        ("Half marathon plan.pdf", [[
            (.title, "Half marathon plan"),
            (.body, "Race day: Sunday 21 March, 21.1 km"),
            (.heading, "Long run of each week"),
            (.body, "Week 1: 8 km"), (.body, "Week 2: 10 km"), (.body, "Week 3: 12 km"), (.body, "Week 4: 9 km"),
            (.body, "Week 5: 14 km"), (.body, "Week 6: 16 km"), (.body, "Week 7: 18 km"), (.body, "Week 8: 10 km"),
            (.heading, "Rest"),
            (.body, "Weeks 4 and 8 are easy weeks. The body recovers before the next block and before the race."),
        ]]),
    ]

    static func seed(_ library: LocalLibrary) {
        guard UserDefaults.standard.bool(forKey: "QuietGPTFilesSeed"), library.files.isEmpty else { return }
        fill(library)
    }

    static func fill(_ library: LocalLibrary) {
        let shows = UserDefaults.standard.bool(forKey: "QuietGPTShowcase")
        for document in (shows ? showcase : documents).reversed() {
            let text = document.pages.flatMap { $0.map(\.1) }.joined(separator: "\n")
            guard let file = try? library.add(LibraryImport(name: document.name, data: render(document.pages), text: text)) else { continue }
            if document.name == "CV.pdf" { try? library.toggleProfile(file) }
        }
    }

    private static func render(_ pages: [[(Style, String)]]) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for (number, blocks) in pages.enumerated() {
                context.beginPage()
                var y: CGFloat = 60
                for (style, words) in blocks {
                    if style == .heading { y += style.gap - 9 }
                    let attributes: [NSAttributedString.Key: Any] = [.font: style.font, .foregroundColor: UIColor(white: 0.04, alpha: 1)]
                    let height = (words as NSString).boundingRect(with: CGSize(width: 479, height: 600), options: .usesLineFragmentOrigin, attributes: attributes, context: nil).height.rounded(.up)
                    (words as NSString).draw(in: CGRect(x: 58, y: y, width: 479, height: height), withAttributes: attributes)
                    y += height + (style == .heading ? 5 : style.gap)
                }
                ("\(number + 1) / \(pages.count)" as NSString).draw(at: CGPoint(x: 508, y: 800), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: UIColor(white: 0.36, alpha: 1)])
            }
        }
    }
}
#endif
