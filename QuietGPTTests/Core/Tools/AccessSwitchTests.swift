import Foundation
import Testing
@testable import QuietGPT

struct AccessSwitchTests {
    private func defaults() -> UserDefaults {
        let name = "access.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func startsOnAndResets() {
        let defaults = defaults()
        #expect(!AccessSwitches.isOff(.calendar, defaults: defaults))
        AccessSwitches.set(.calendar, off: true, defaults: defaults)
        #expect(AccessSwitches.isOff(.calendar, defaults: defaults))
        #expect(!AccessSwitches.isOff(.contacts, defaults: defaults))
        AccessSwitches.reset(defaults: defaults)
        #expect(!AccessSwitches.isOff(.calendar, defaults: defaults))
    }

    @Test func switchedOffNeverAsksThePhone() async {
        let defaults = defaults()
        AccessSwitches.set(.contacts, off: true, defaults: defaults)
        var asked = false
        let allowed = await AccessSwitches.allows(.contacts, defaults: defaults) {
            asked = true
            return true
        }
        #expect(!allowed)
        #expect(!asked)
        let calendar = await AccessSwitches.allows(.calendar, defaults: defaults) { true }
        #expect(calendar)
    }

    @Test func everyPhoneToolHasAnAccess() {
        let tools = PhoneTools.calendarRead + PhoneTools.calendarChange + PhoneTools.reminders + PhoneTools.contacts + PhoneTools.alarms
        #expect(tools.allSatisfy { AccessSwitches.access(ofTool: $0.name) != nil })
        #expect(HelperTools.all.allSatisfy { AccessSwitches.access(ofTool: $0.name) == nil })
    }

    @Test(arguments: [
        ("Am I free on Friday?", PhoneAccess.calendar),
        ("Remind me to buy milk.", PhoneAccess.reminders),
        ("What is Ana’s phone number?", PhoneAccess.contacts),
        ("Wake me up at 7.", PhoneAccess.alarms),
    ])
    func switchedOffToolsAreNotOffered(_ prompt: String, _ access: PhoneAccess) {
        let defaults = defaults()
        let wanted = ToolRouter.tools(for: prompt)
        #expect(wanted.contains { AccessSwitches.access(ofTool: $0.name) == access })
        #expect(AccessSwitches.offered(wanted, defaults: defaults).count == wanted.count)
        #expect(AccessSwitches.refused(wanted, defaults: defaults) == nil)
        AccessSwitches.set(access, off: true, defaults: defaults)
        #expect(!AccessSwitches.offered(wanted, defaults: defaults).contains { AccessSwitches.access(ofTool: $0.name) == access })
        #expect(AccessSwitches.refused(wanted, defaults: defaults) == access)
    }

    @Test func otherAccessStillAnswers() {
        let defaults = defaults()
        AccessSwitches.set(.calendar, off: true, defaults: defaults)
        let wanted = ToolRouter.tools(for: "Remind me to book the meeting tomorrow")
        #expect(AccessSwitches.refused(wanted, defaults: defaults) == nil)
        #expect(AccessSwitches.offered(wanted, defaults: defaults).contains { AccessSwitches.access(ofTool: $0.name) == .reminders })
    }
}
