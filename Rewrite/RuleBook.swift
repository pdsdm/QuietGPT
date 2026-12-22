import Foundation

struct RuleBook: Equatable {
    struct Rule: Equatable, Identifiable {
        var text: String
        var isOn: Bool

        var id: String { text }
    }

    private(set) var rules: [Rule]

    init(active: [String] = [], paused: [String] = [], order: [String] = []) {
        let on = Set(active.map(Self.clean))
        var seen: Set<String> = [""]
        var known: [String] = []
        let present = on.union(paused.map(Self.clean))
        for text in order.map(Self.clean) where present.contains(text) && seen.insert(text).inserted {
            known.append(text)
        }
        for text in (active + paused).map(Self.clean) where seen.insert(text).inserted {
            known.append(text)
        }
        rules = known.map { Rule(text: $0, isOn: on.contains($0)) }
    }

    var active: [String] { rules.filter(\.isOn).map(\.text) }

    var paused: [String] { rules.filter { !$0.isOn }.map(\.text) }

    var order: [String] { rules.map(\.text) }

    var canTurnOn: Bool { active.count < StyleStore.maxRules }

    func contains(_ text: String) -> Bool {
        rules.contains { $0.text == Self.clean(text) }
    }

    mutating func add(_ text: String) {
        let text = Self.clean(text)
        guard !text.isEmpty, !contains(text) else { return }
        rules.append(Rule(text: text, isOn: canTurnOn))
    }

    mutating func set(_ text: String, on: Bool) {
        guard let index = rules.firstIndex(where: { $0.text == text }), !on || rules[index].isOn || canTurnOn else { return }
        rules[index].isOn = on
    }

    mutating func rename(_ text: String, to new: String) {
        let new = Self.clean(new)
        guard new != text, !new.isEmpty, let index = rules.firstIndex(where: { $0.text == text }) else { return }
        guard !contains(new) else {
            remove(text)
            return
        }
        rules[index].text = new
    }

    mutating func remove(_ text: String) {
        rules.removeAll { $0.text == text }
    }

    static func clean(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(StyleStore.maxRuleLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
