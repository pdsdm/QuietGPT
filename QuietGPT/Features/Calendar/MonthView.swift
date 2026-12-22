import SwiftUI

struct MonthView: View {
    let context: CalendarContext
    let step: (Int) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int
    @State private var drag: CGFloat = 0

    private static let row: CGFloat = 52

    init(context: CalendarContext, step: @escaping (Int) -> Void) {
        self.context = context
        self.step = step
        _shown = State(initialValue: CalendarLayout.months(from: context.anchor, to: context.selected, calendar: context.calendar))
    }

    private var index: Int {
        CalendarLayout.months(from: context.anchor, to: context.selected, calendar: context.calendar)
    }

    private func month(_ index: Int) -> Date {
        context.calendar.date(byAdding: .month, value: index, to: CalendarLayout.monthStart(for: context.anchor, calendar: context.calendar)) ?? context.anchor
    }

    private func height(_ index: Int) -> CGFloat {
        CGFloat(CalendarLayout.monthGrid(for: month(index), calendar: context.calendar).count / 7) * Self.row
    }

    private func position(_ page: Int) -> CGFloat {
        page == shown ? 0 : page < shown ? -height(page) : height(shown)
    }

    var body: some View {
        VStack(spacing: 0) {
            weekdays
            ZStack(alignment: .top) {
                ForEach(shown - 1...shown + 1, id: \.self) { page in
                    grid(page)
                        .frame(height: height(page), alignment: .top)
                        .offset(y: position(page) + drag)
                        .transition(.identity)
                        .accessibilityHidden(page != shown)
                }
            }
            .frame(height: height(shown), alignment: .top)
            .padding(.horizontal, 14)
            .contentShape(.rect)
            .clipped()
            .highPriorityGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { touch in
                        drag = touch.translation.height
                    }
                    .onEnded { touch in
                        let size = height(shown)
                        let ahead = touch.predictedEndTranslation.height
                        if abs(touch.translation.height) > size * 0.3 || abs(ahead) > size * 0.5 {
                            Haptics.tick()
                            step(ahead < 0 ? 1 : -1)
                        } else {
                            withAnimation(reduceMotion ? nil : Motion.soft) { drag = 0 }
                        }
                    }
            )
            .padding(.bottom, 8)
            Hairline()
            DayPager(context: context, hourHeight: 52, sync: nil)
        }
        .onChange(of: index) { old, new in
            if abs(new - old) == 1, !reduceMotion {
                withAnimation(Motion.soft) {
                    shown = new
                    drag = 0
                }
            } else {
                shown = new
                drag = 0
            }
        }
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(context.weekDays(0), id: \.self) { day in
                Text(day.formatted(.dateTime.weekday(.abbreviated)).localizedCapitalized)
                    .font(BrandFont.font(size: 13))
                    .foregroundStyle(palette.text2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .accessibilityHidden(true)
    }

    private func grid(_ page: Int) -> some View {
        let first = month(page)
        let days = CalendarLayout.monthGrid(for: first, calendar: context.calendar)
        return VStack(spacing: 0) {
            ForEach(0..<days.count / 7, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(days[row * 7..<row * 7 + 7], id: \.self) { day in
                        cell(day, inside: context.calendar.isDate(day, equalTo: first, toGranularity: .month))
                    }
                }
            }
        }
    }

    private func cell(_ day: Date, inside: Bool) -> some View {
        let selected = inside && context.calendar.isDate(day, inSameDayAs: context.selected)
        let today = context.isToday(day)
        let items = inside ? context.store.items(on: day) : []
        return Button {
            Haptics.tick()
            context.select(day)
        } label: {
            ZStack {
                Circle()
                    .fill(selected ? palette.text : .clear)
                    .frame(width: 40, height: 40)
                Text(day.formatted(.dateTime.day()))
                    .font(BrandFont.font(size: 18, weight: today ? .medium : .regular))
                    .monospacedDigit()
                    .foregroundStyle(selected ? palette.background : !inside ? palette.text2.opacity(0.45) : today ? palette.blue : palette.text)
                HStack(spacing: 3) {
                    ForEach(items.prefix(4)) { item in
                        Circle()
                            .fill(palette.events[item.color])
                            .frame(width: 5, height: 5)
                    }
                }
                .opacity(selected ? 0 : 1)
                .offset(y: 18.5)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(maxWidth: .infinity)
            .frame(height: Self.row)
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(String(localized: "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(items.count) events"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
