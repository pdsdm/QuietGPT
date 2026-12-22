import Foundation

nonisolated enum AccessSwitches {
    static func key(_ access: PhoneAccess) -> String {
        SettingsKey.accessOffPrefix + access.rawValue
    }

    static func isOff(_ access: PhoneAccess, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key(access))
    }

    static func set(_ access: PhoneAccess, off: Bool, defaults: UserDefaults = .standard) {
        defaults.set(off, forKey: key(access))
    }

    static func reset(defaults: UserDefaults = .standard) {
        for access in PhoneAccess.allCases {
            defaults.removeObject(forKey: key(access))
        }
    }

    static func allows(_ access: PhoneAccess, defaults: UserDefaults = .standard, system: () async -> Bool) async -> Bool {
        guard !isOff(access, defaults: defaults) else { return false }
        return await system()
    }

    static func access(ofTool name: String) -> PhoneAccess? {
        let groups: [(PhoneAccess, [any AssistantTool])] = [
            (.calendar, PhoneTools.calendarRead + PhoneTools.calendarChange),
            (.reminders, PhoneTools.reminders),
            (.contacts, PhoneTools.contacts),
            (.alarms, PhoneTools.alarms),
        ]
        return groups.first { $0.1.contains { $0.name == name } }?.0
    }

    static func blocks(_ tool: String, defaults: UserDefaults = .standard) -> Bool {
        access(ofTool: tool).map { isOff($0, defaults: defaults) } ?? false
    }

    static func offered(_ tools: [any AssistantTool], defaults: UserDefaults = .standard) -> [any AssistantTool] {
        tools.filter { !blocks($0.name, defaults: defaults) }
    }

    static func refused(_ tools: [any AssistantTool], defaults: UserDefaults = .standard) -> PhoneAccess? {
        let phone = tools.compactMap { access(ofTool: $0.name) }
        guard let first = phone.first, phone.allSatisfy({ isOff($0, defaults: defaults) }) else { return nil }
        guard !tools.contains(where: { $0.name == CalculatorTool().name }) else { return nil }
        return first
    }

    static func refusal(_ access: PhoneAccess) -> String {
        switch access {
        case .calendar: String(localized: "I cannot see your calendar. You can turn it on in Settings.")
        case .reminders: String(localized: "I cannot see your to-dos. You can turn them on in Settings.")
        case .contacts: String(localized: "I cannot see your contacts. You can turn them on in Settings.")
        case .alarms: String(localized: "I cannot set alarms. You can turn them on in Settings.")
        }
    }
}
