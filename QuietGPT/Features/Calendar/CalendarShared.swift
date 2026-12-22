import SwiftUI

enum CalendarMode: String, CaseIterable {
    case day
    case week
    case month

    static let key = "calendarView"

    var title: String {
        switch self {
        case .day: String(localized: "Day")
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        }
    }
}

struct CalendarContext {
    let store: CalendarStore
    let calendar: Calendar
    let anchor: Date
    let selected: Date
    let now: Date
    let select: (Date) -> Void
    let open: (CalendarItem) -> Void
    let create: (Date) -> Void

    static let daySpan = -1095...1095
    static let weekSpan = -156...156

    func day(_ index: Int) -> Date {
        CalendarLayout.adding(days: index, to: anchor, calendar: calendar)
    }

    func index(of day: Date) -> Int {
        CalendarLayout.days(from: anchor, to: day, calendar: calendar)
    }

    var anchorWeek: Date {
        CalendarMath.weekStart(for: anchor, calendar: calendar)
    }

    func week(_ index: Int) -> Date {
        CalendarLayout.adding(days: index * 7, to: anchorWeek, calendar: calendar)
    }

    func weekIndex(of day: Date) -> Int {
        CalendarLayout.days(from: anchorWeek, to: CalendarMath.weekStart(for: day, calendar: calendar), calendar: calendar) / 7
    }

    func weekDays(_ index: Int) -> [Date] {
        let start = week(index)
        return (0..<7).map { CalendarLayout.adding(days: $0, to: start, calendar: calendar) }
    }

    func timed(on day: Date) -> [CalendarItem] {
        CalendarMath.timed(store.items(on: day), on: day, calendar: calendar)
    }

    func allDay(on day: Date) -> [CalendarItem] {
        CalendarMath.allDay(store.items(on: day), on: day, calendar: calendar)
    }

    func isToday(_ day: Date) -> Bool {
        calendar.isDate(day, inSameDayAs: now)
    }

    func stepWeek(_ delta: Int) {
        select(CalendarLayout.adding(days: delta * 7, to: selected, calendar: calendar))
    }
}

extension CalendarItem {
    var name: String {
        title.isEmpty ? String(localized: "No title") : title
    }
}

struct CalendarPager<Page: View>: View {
    let index: Int
    let range: ClosedRange<Int>
    let moved: (Int) -> Void
    let page: (Int) -> Page

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: Int?
    @State private var byHand = false

    init(index: Int, range: ClosedRange<Int>, moved: @escaping (Int) -> Void, @ViewBuilder page: @escaping (Int) -> Page) {
        self.index = index
        self.range = range
        self.moved = moved
        self.page = page
        _position = State(initialValue: index)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(range, id: \.self) { value in
                    page(value)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $position)
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in
            switch phase {
            case .tracking, .interacting:
                byHand = true
            case .animating:
                byHand = false
            case .idle:
                if byHand, let position, position != index { moved(position) }
                byHand = false
            default:
                break
            }
        }
        .onChange(of: position) { _, value in
            if byHand, let value, value != index { moved(value) }
        }
        .onChange(of: index) { old, new in
            guard position != new else { return }
            byHand = false
            if abs(new - old) == 1, !reduceMotion {
                withAnimation(Motion.soft) { position = new }
            } else {
                position = new
            }
        }
    }
}

struct WeekArrows: View {
    let height: CGFloat
    let step: (Int) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            arrow("chevron.left", label: "Previous week", width: 34, delta: -1)
            Spacer(minLength: 0)
            arrow("chevron.right", label: "Next week", width: 30, delta: 1)
        }
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, width: CGFloat, delta: Int) -> some View {
        Button {
            Haptics.tick()
            step(delta)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.text)
                .frame(width: width, height: height)
                .background(palette.background)
                .contentShape(.rect.inset(by: -5))
        }
        .buttonStyle(PressableStyle(scale: 0.75))
        .accessibilityLabel(label)
    }
}

struct DayNumber: View {
    let day: Date
    let weekday: String
    let selected: Bool
    let today: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 6) {
            Text(weekday)
                .font(BrandFont.font(size: 13))
                .foregroundStyle(palette.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(day.formatted(.dateTime.day()))
                .font(BrandFont.font(size: 18))
                .monospacedDigit()
                .foregroundStyle(selected ? palette.background : today ? palette.blue : palette.text)
                .frame(width: 40, height: 40)
                .background(selected ? palette.text : .clear, in: .circle)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity)
        .frame(height: 66)
        .contentShape(.rect)
    }
}
