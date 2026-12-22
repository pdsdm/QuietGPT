import EventKit
import SwiftUI

struct EditorRequest {
    let event: EKEvent?
    let start: Date
}

private struct Details: Identifiable {
    let id = UUID()
    let event: EKEvent
}

struct EventEditor: View {
    let store: CalendarStore
    let request: EditorRequest
    let close: () -> Void

    @Environment(\.palette) private var palette
    @State private var draft: EventDraft
    @State private var original: EventDraft
    @State private var slide = 0.0
    @State private var attempt = 0
    @ScaledMetric(relativeTo: .body) private var editHeight: CGFloat = 558
    @State private var failure: String?
    @State private var choosingSave = false
    @State private var choosingDelete = false
    @State private var details: Details?
    @FocusState private var writing: Bool

    init(store: CalendarStore, request: EditorRequest, close: @escaping () -> Void) {
        self.store = store
        self.request = request
        self.close = close
        let calendar = Calendar.current
        let draft: EventDraft
        if let event = request.event {
            let alarms = (event.alarms ?? []).filter { $0.absoluteDate == nil && $0.proximity == .none }.map { Int($0.relativeOffset.rounded()) }
            draft = EventDraft(title: event.title ?? "", allDay: event.isAllDay, start: event.startDate ?? request.start, end: event.endDate ?? request.start, color: store.color(of: event), alerts: alarms, calendar: calendar)
        } else {
            draft = EventDraft(title: "", allDay: false, start: request.start, end: request.start.addingTimeInterval(3600), color: 0, alerts: nil, calendar: calendar)
        }
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    private var isNew: Bool {
        request.event == nil
    }

    private var day: Date {
        draft.allDay ? draft.firstDay : draft.start
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(QuietGPTFont.lead)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                titleField
                Toggle("All day", isOn: $draft.allDay.animation(Motion.soft))
                    .toggleStyle(MetalToggleStyle())
                    .font(QuietGPTFont.body)
                    .foregroundStyle(palette.text)
                    .frame(minHeight: 48)
                if draft.allDay {
                    if draft.firstDay != draft.lastDay {
                        Text("\(draft.firstDay.formatted(.dateTime.day().month(.abbreviated))) – \(draft.lastDay.formatted(.dateTime.day().month(.abbreviated)))")
                            .font(QuietGPTFont.body)
                            .foregroundStyle(palette.text2)
                    }
                } else {
                    stepper
                    durations
                }
                colors
                alerts
                if let failure {
                    Label(failure, systemImage: "exclamationmark.circle")
                        .font(QuietGPTFont.subheadline)
                        .foregroundStyle(palette.danger)
                }
                MetalSlider(title: isNew ? String(localized: "Slide to add") : String(localized: "Slide to save"), done: isNew ? String(localized: "Added") : String(localized: "Saved"), value: $slide) {
                    confirm()
                }
                .id(attempt)
                .confirmationDialog("This event repeats", isPresented: $choosingSave, titleVisibility: .visible) {
                    Button("This event") { save(.thisEvent) }
                    Button("This and future events") { save(.futureEvents) }
                    Button("Cancel", role: .cancel) { rewind() }
                }
                quiet
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.height(editHeight), .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Radius.large)
        .presentationBackground {
            UnevenRoundedRectangle(topLeadingRadius: Radius.large, topTrailingRadius: Radius.large, style: .continuous)
                .fill(palette.background)
                .stroke(palette.line, lineWidth: 1)
                .ignoresSafeArea()
        }
        .onChange(of: choosingSave) { _, shown in
            if !shown, slide == 1 {
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if failure == nil { rewind() }
                }
            }
        }
        .sheet(item: $details, onDismiss: close) { details in
            if isNew {
                EventEditSheet(store: store.store, event: details.event) { saved in
                    if saved { store.added(details.event, color: draft.color) }
                    self.details = nil
                }
                .ignoresSafeArea()
            } else {
                EventDetailSheet(event: details.event) { self.details = nil }
                    .ignoresSafeArea()
            }
        }
    }

    private var titleField: some View {
        VStack(spacing: 10) {
            TextField("", text: $draft.title, prompt: Text("What is it?").foregroundStyle(palette.text2))
                .font(BrandFont.font(size: 28))
                .foregroundStyle(palette.text)
                .tint(palette.text)
                .focused($writing)
                .submitLabel(.done)
                .frame(minHeight: 44)
                .accessibilityLabel("Title")
            Rectangle()
                .fill(palette.text2)
                .frame(height: 1)
        }
    }

    private var span: String {
        let end = draft.start.addingTimeInterval(draft.duration)
        if Calendar.current.isDate(draft.start, inSameDayAs: end) {
            return "\(draft.start.clockText) – \(end.clockText)"
        }
        return "\(draft.start.clockText) – \(end.formatted(.dateTime.day().month(.abbreviated))) \(end.clockText)"
    }

    private var stepper: some View {
        HStack(spacing: 8) {
            step("minus", label: "Earlier", minutes: -15)
            Text(span)
                .font(.system(size: 28, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
                .contentTransition(.numericText())
            step("plus", label: "Later", minutes: 15)
        }
    }

    private func step(_ symbol: String, label: LocalizedStringKey, minutes: Int) -> some View {
        Button {
            Haptics.tick()
            withAnimation(Motion.quick) { draft.shift(minutes: minutes, calendar: .current) }
        } label: {
            Image(systemName: symbol)
                .accessibilityHidden(true)
        }
        .buttonStyle(CircleIconButtonStyle())
        .overlay { Circle().strokeBorder(palette.line, lineWidth: 1.5).allowsHitTesting(false) }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .accessibilityValue(span)
    }

    private var durations: some View {
        HStack(spacing: 8) {
            ForEach([30, 60, 90, 120], id: \.self) { minutes in
                chip(CalendarMath.length(minutes), on: draft.minutes == minutes, stretches: true) {
                    draft.setDuration(minutes: minutes)
                }
            }
        }
    }

    private func chip(_ title: String, on: Bool, stretches: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tick()
            withAnimation(Motion.quick) { action() }
        } label: {
            Text(title)
                .font(BrandFont.font(size: 15, weight: .medium))
                .foregroundStyle(on ? palette.background : palette.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, stretches ? 4 : 16)
                .frame(maxWidth: stretches ? .infinity : nil, minHeight: 44)
                .background(on ? palette.text : .clear, in: .capsule)
                .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1.5).opacity(on ? 0 : 1) }
                .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var colors: some View {
        let names = [String(localized: "Plain"), String(localized: "Blue"), String(localized: "Green"), String(localized: "Yellow"), String(localized: "Red"), String(localized: "Violet")]
        return HStack(spacing: 0) {
            ForEach(0..<EventColors.count, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                Button {
                    Haptics.tick()
                    withAnimation(Motion.quick) { draft.color = index }
                } label: {
                    Circle()
                        .fill(palette.events[index])
                        .frame(width: 28, height: 28)
                        .scaleEffect(draft.color == index ? 0.82 : 1)
                        .overlay { Circle().strokeBorder(palette.events[index], lineWidth: 2.5).frame(width: 36, height: 36).opacity(draft.color == index ? 1 : 0) }
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(names[index])
                .accessibilityAddTraits(draft.color == index ? .isSelected : [])
            }
        }
    }

    private var alerts: some View {
        let titles = draft.allDay
            ? [String(localized: "That day, 09:00"), String(localized: "1 day before"), String(localized: "1 week before")]
            : [String(localized: "At the start"), String(localized: "10 min before"), String(localized: "30 min before"), String(localized: "1 h before"), String(localized: "1 day before")]
        let offsets = EventAlerts.offsets(allDay: draft.allDay)
        return HStack(spacing: 12) {
            Image(systemName: "alarm")
                .font(.system(size: 19))
                .foregroundStyle(palette.text)
                .accessibilityLabel("Alerts")
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(zip(offsets, titles)), id: \.0) { offset, title in
                            chip(title, on: draft.alerts.contains(offset)) {
                                draft.alerts.formSymmetricDifference([offset])
                            }
                            .id(offset)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .clipShape(.capsule)
                .onAppear { showAlert(reader) }
                .onChange(of: draft.allDay) { showAlert(reader) }
            }
        }
    }

    private func showAlert(_ reader: ScrollViewProxy) {
        let offsets = EventAlerts.offsets(allDay: draft.allDay)
        guard let first = offsets.firstIndex(where: draft.alerts.contains) else { return }
        reader.scrollTo(offsets[max(0, first - 1)], anchor: .leading)
    }

    private var quiet: some View {
        HStack(spacing: 0) {
            Button("All details") {
                writing = false
                details = Details(event: request.event ?? store.unsaved(draft))
            }
            .buttonStyle(QuietButtonStyle())
            if !isNew {
                deleteButton
            }
        }
    }

    private var deleteButton: some View {
        Button("Delete") {
            choosingDelete = true
        }
        .buttonStyle(QuietButtonStyle(color: palette.danger))
        .confirmationDialog(repeats ? String(localized: "This event repeats") : String(localized: "Delete this event?"), isPresented: $choosingDelete, titleVisibility: .visible) {
            if repeats {
                Button("This event", role: .destructive) { delete(.thisEvent) }
                Button("This and future events", role: .destructive) { delete(.futureEvents) }
            } else {
                Button("Delete event", role: .destructive) { delete(.thisEvent) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var repeats: Bool {
        request.event.map(store.repeats) ?? false
    }

    private func confirm() {
        writing = false
        failure = nil
        if repeats, draft != original {
            var colorless = draft
            colorless.color = original.color
            if colorless == original {
                save(.futureEvents)
            } else {
                choosingSave = true
            }
        } else {
            save(.thisEvent)
        }
    }

    private func save(_ span: EKSpan) {
        do {
            try store.save(draft, original: original, to: request.event, span: span)
            close()
        } catch {
            fail(String(localized: "QuietGPT can't save this event."))
        }
    }

    private func delete(_ span: EKSpan) {
        guard let event = request.event else { return }
        do {
            try store.remove(event, span: span)
            close()
        } catch {
            fail(String(localized: "QuietGPT can't delete this event."))
        }
    }

    private func fail(_ message: String) {
        withAnimation(Motion.quick) { failure = message }
        rewind()
    }

    private func rewind() {
        slide = 0
        attempt += 1
    }
}
