import EventKit
import SwiftUI

struct CalendarScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage(CalendarMode.key) private var mode = CalendarMode.week
    @State private var store = CalendarStore()
    @State private var selected = Calendar.current.startOfDay(for: .now)
    @State private var anchor = Calendar.current.startOfDay(for: .now)
    @State private var now = Date.now
    @State private var sheet: CalendarSheet?

    private let calendar = Calendar.current

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            switch store.access {
            case .full:
                content
            case .unknown:
                CalendarAccessView(
                    title: "Your day, on this iPhone",
                    message: "QuietGPT reads your calendar on this iPhone to show your events and your free time. Your events never leave the device.",
                    action: "Allow calendar access"
                ) {
                    Task {
                        await store.requestAccess()
                        store.show(selected)
                    }
                }
            case .writeOnly:
                CalendarAccessView(
                    title: "QuietGPT can't read your calendar",
                    message: "QuietGPT can add events, but it can't read them. In Settings, choose Full Access to see your day here.",
                    action: "Open Settings",
                    run: openSettings
                )
            case .denied:
                CalendarAccessView(
                    title: "Calendar access is off",
                    message: "Turn on Full Access in Settings to see your events here. QuietGPT reads them only on this iPhone.",
                    action: "Open Settings",
                    run: openSettings
                )
            }
        }
        .onAppear {
            now = .now
            store.show(selected)
            #if DEBUG
            applyDebugLaunch()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            now = .now
            store.refreshAccess()
            store.show(selected)
            store.reload()
        }
        .onChange(of: selected) { store.show(selected) }
        .task {
            while !Task.isCancelled {
                let wait = 60 - Date.now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(wait))
                now = .now
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet.kind {
            case .editor(let request):
                EventEditor(store: store, request: request) { self.sheet = nil }
            case .detail(let event):
                EventDetailSheet(event: event) { self.sheet = nil }
                    .ignoresSafeArea()
            case .missing:
                Text("This event is no longer in your calendar.")
                    .font(QuietGPTFont.callout)
                    .foregroundStyle(palette.text2)
                    .padding(24)
                    .presentationDetents([.height(160)])
            }
        }
    }

    private var context: CalendarContext {
        CalendarContext(
            store: store,
            calendar: calendar,
            anchor: anchor,
            selected: selected,
            now: now,
            select: { day in
                let day = calendar.startOfDay(for: day)
                if day != selected { selected = day }
            },
            open: open,
            create: { start in create(start: start) }
        )
    }

    private var content: some View {
        VStack(spacing: 0) {
            header
                .padding(.leading, 20)
                .padding(.trailing, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .frame(minHeight: 66)
            MetalPicker(options: CalendarMode.allCases.map { (value: $0, title: $0.title) }, selection: $mode)
                .padding(.horizontal, 20)
            Group {
                switch mode {
                case .day:
                    DayView(context: context)
                case .week:
                    WeekView(context: context) { day in
                        selected = day
                        mode = .day
                    }
                case .month:
                    MonthView(context: context, step: stepMonth)
                }
            }
            .padding(.top, 14)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var titles: (title: String, detail: String) {
        let thisYear = calendar.isDate(selected, equalTo: now, toGranularity: .year)
        switch mode {
        case .day:
            let date = thisYear ? selected.formatted(.dateTime.day().month(.abbreviated)) : selected.formatted(.dateTime.day().month(.abbreviated).year())
            let title = calendar.isDate(selected, inSameDayAs: now) ? String(localized: "Today") : selected.formatted(.dateTime.weekday(.wide)).localizedCapitalized
            return (title, date)
        case .week:
            let first = CalendarMath.weekStart(for: selected, calendar: calendar)
            let last = CalendarLayout.adding(days: 6, to: first, calendar: calendar)
            let same = calendar.isDate(first, equalTo: last, toGranularity: .month)
            let from = first.formatted(.dateTime.day())
            let to = last.formatted(.dateTime.day())
            let title = same ? "\(from) – \(to)" : "\(from) \(first.formatted(.dateTime.month(.abbreviated))) – \(to)"
            var detail = last.formatted(.dateTime.month(same ? .wide : .abbreviated)).localizedCapitalized
            if !calendar.isDate(last, equalTo: now, toGranularity: .year) {
                detail += " " + last.formatted(.dateTime.year())
            }
            return (title, detail)
        case .month:
            let title = selected.formatted(.dateTime.month(.wide)).localizedCapitalized
            if !thisYear { return (title, selected.formatted(.dateTime.year())) }
            return (title, calendar.isDate(selected, inSameDayAs: now) ? String(localized: "Today") : selected.formatted(.dateTime.weekday(.abbreviated).day()))
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button {
                Haptics.tick()
                now = .now
                selected = calendar.startOfDay(for: .now)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(titles.title)
                        .font(QuietGPTFont.largeTitle)
                        .foregroundStyle(palette.text)
                        .layoutPriority(1)
                    Text(titles.detail)
                        .font(QuietGPTFont.body)
                        .foregroundStyle(palette.text2)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(titles.title), \(titles.detail)")
            .accessibilityHint("Go to today")
            .accessibilityAddTraits(.isHeader)
            if mode == .month {
                headerButton("chevron.up", label: "Previous month") { stepMonth(-1) }
                headerButton("chevron.down", label: "Next month") { stepMonth(1) }
            }
            headerButton("plus", label: "New event", outlined: true) {
                create(start: CalendarLayout.newStart(on: selected, now: .now, calendar: calendar))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func headerButton(_ symbol: String, label: LocalizedStringKey, outlined: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .accessibilityHidden(true)
        }
        .buttonStyle(CircleIconButtonStyle())
        .overlay { Circle().strokeBorder(palette.line, lineWidth: outlined ? 1.5 : 0).allowsHitTesting(false) }
        .accessibilityLabel(label)
    }

    private func stepMonth(_ delta: Int) {
        guard let moved = calendar.date(byAdding: .month, value: delta, to: CalendarLayout.monthStart(for: selected, calendar: calendar)) else { return }
        selected = CalendarLayout.selection(inMonthOf: moved, today: now, calendar: calendar)
    }

    private func open(_ item: CalendarItem) {
        guard let event = store.event(for: item) else {
            sheet = CalendarSheet(kind: .missing)
            return
        }
        sheet = CalendarSheet(kind: store.editable(event) ? .editor(EditorRequest(event: event, start: item.start)) : .detail(event))
    }

    private func create(start: Date) {
        sheet = CalendarSheet(kind: .editor(EditorRequest(event: nil, start: start)))
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }

    #if DEBUG
    private func applyDebugLaunch() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "QuietGPTCalendarDay") != nil {
            selected = CalendarLayout.adding(days: defaults.integer(forKey: "QuietGPTCalendarDay"), to: anchor, calendar: calendar)
        }
        let step = defaults.integer(forKey: "QuietGPTCalendarStep")
        let editor = defaults.string(forKey: "QuietGPTCalendarEditor")
        guard step != 0 || editor != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            if step != 0 {
                if mode == .month, abs(step) >= 28 {
                    stepMonth(step / 28)
                } else {
                    selected = CalendarLayout.adding(days: step, to: selected, calendar: calendar)
                }
            }
            switch editor {
            case "new":
                create(start: CalendarLayout.newStart(on: selected, now: .now, calendar: calendar))
            case "first":
                if let item = context.timed(on: selected).first(where: { $0.end > .now }) ?? context.timed(on: selected).first { open(item) }
            case "allDay":
                if let item = context.allDay(on: selected).first { open(item) }
            default:
                break
            }
        }
    }
    #endif
}

private struct CalendarSheet: Identifiable {
    enum Kind {
        case editor(EditorRequest)
        case detail(EKEvent)
        case missing
    }

    let id = UUID()
    let kind: Kind
}
