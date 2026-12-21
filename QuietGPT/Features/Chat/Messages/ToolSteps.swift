import SwiftUI

struct ToolSteps: View {
    let steps: [ToolActivity]

    @Environment(\.palette) private var palette

    static func symbol(for tool: String) -> String {
        switch tool {
        case "date_resolve", "days_between": "calendar"
        case "clock_add", "get_current_datetime": "clock"
        case "calculator": "plus.forwardslash.minus"
        case "unit_convert": "ruler"
        case "calendar_list_events": "calendar"
        case "calendar_free_slots": "calendar.badge.clock"
        case "calendar_find_event": "magnifyingglass"
        case "calendar_create_event": "calendar.badge.plus"
        case "calendar_move_event": "calendar.badge.clock"
        case "calendar_delete_event": "calendar.badge.minus"
        case "reminders_list", "reminders_create": "checklist"
        case "reminders_complete": "checkmark.circle"
        case "contacts_find": "person.crop.circle"
        case "alarm_set": "alarm"
        case "timer_start": "timer"
        case "web_search": "globe"
        default: "wrench.adjustable"
        }
    }

    static func name(for tool: String) -> LocalizedStringKey {
        switch tool {
        case "date_resolve": "Date"
        case "days_between": "Days"
        case "clock_add": "Time"
        case "get_current_datetime": "Now"
        case "calculator": "Sum"
        case "unit_convert": "Units"
        case "calendar_list_events": "Events"
        case "calendar_free_slots": "Free"
        case "calendar_find_event": "Find"
        case "calendar_create_event", "reminders_create": "Add"
        case "calendar_move_event": "Move"
        case "calendar_delete_event": "Delete"
        case "reminders_list": "To-dos"
        case "reminders_complete": "Done"
        case "contacts_find": "Contact"
        case "alarm_set": "Alarm"
        case "timer_start": "Timer"
        case "web_search": "Web search"
        default: "Step"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: step.ok ? Self.symbol(for: step.tool) : "exclamationmark.circle")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 14)
                        .foregroundStyle(step.ok ? palette.local : palette.text3)
                    Text(Self.name(for: step.tool))
                        .font(QuietGPTFont.caption)
                        .foregroundStyle(palette.text3)
                        .fixedSize()
                        .frame(minWidth: 44, alignment: .leading)
                    Text(step.summary)
                        .font(QuietGPTFont.monoSmall)
                        .foregroundStyle(step.ok ? palette.text2 : palette.text3)
                        .strikethrough(!step.ok, color: palette.text3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(Self.name(for: step.tool)) + Text(": ") + Text(step.summary))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.elevated.opacity(0.6), in: .rect(cornerRadius: 12, style: .continuous))
        .animation(Motion.snappy, value: steps.count)
    }
}
