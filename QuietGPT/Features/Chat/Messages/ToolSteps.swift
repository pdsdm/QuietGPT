import SwiftUI

struct ToolSteps: View {
    let steps: [ToolActivity]
    var isLive = false

    @Environment(\.palette) private var palette
    @State private var shown = 0
    @State private var expanded = false

    private static let hold = Duration.milliseconds(900)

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
        case "web_search", "mcp_web_search_exa", "mcp_web_search": "globe"
        case "wikipedia_search": "book"
        case "news_headlines": "newspaper"
        case "chart": "chart.xyaxis.line"
        case ShellTool.toolName, ShellTool.localName, ShellTool.deleteName: "terminal"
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
        case "web_search", "mcp_web_search_exa", "mcp_web_search": "Web search"
        case "wikipedia_search": "Wikipedia"
        case "news_headlines": "News"
        case "chart": "Chart"
        case ShellTool.toolName, ShellTool.localName, ShellTool.deleteName: "Terminal"
        default: "Step"
        }
    }

    private var current: ToolActivity? {
        guard !steps.isEmpty else { return nil }
        return steps[min(shown, steps.count - 1)]
    }

    private var summarizes: Bool {
        !isLive && steps.count > 1 && steps.last?.ok == true
    }

    private var canExpand: Bool {
        !isLive && steps.count > 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Motion.quick) { expanded.toggle() }
            } label: {
                HStack(spacing: 9) {
                    ZStack(alignment: .leading) {
                        if summarizes {
                            line(symbol: "checkmark", text: Text("\(steps.count) steps"), ok: true)
                                .transition(.opacity)
                        } else if let current {
                            line(symbol: current.ok ? Self.symbol(for: current.tool) : "exclamationmark.circle", text: Text(current.summary), ok: current.ok)
                                .id(current.id)
                                .transition(.opacity)
                        }
                    }
                    if canExpand {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.text2)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .transition(.opacity)
                    }
                }
                .frame(minHeight: 28)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(canExpand)
            .accessibilityRemoveTraits(canExpand ? [] : .isButton)
            .accessibilityHint(canExpand ? Text(expanded ? "Hide steps" : "Show steps") : Text(verbatim: ""))

            if expanded, canExpand {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(steps) { step in
                        line(symbol: step.ok ? Self.symbol(for: step.tool) : "exclamationmark.circle", text: Text(step.summary), ok: step.ok)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(Self.name(for: step.tool)) + Text(": ") + Text(step.summary))
                    }
                }
                .padding(.leading, 25)
                .padding(.top, 4)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: shown)
        .animation(.easeInOut(duration: 0.3), value: isLive)
        .task(id: steps.count) {
            guard isLive else {
                shown = max(0, steps.count - 1)
                return
            }
            while shown < steps.count - 1 {
                try? await Task.sleep(for: Self.hold)
                if Task.isCancelled { return }
                shown += 1
            }
        }
    }

    private func line(symbol: String, text: Text, ok: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 18)
            text
                .font(QuietGPTFont.subheadline)
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(ok ? palette.text2 : palette.danger)
    }
}
