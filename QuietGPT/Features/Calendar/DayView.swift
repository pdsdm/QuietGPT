import SwiftUI

struct DayView: View {
    let context: CalendarContext

    @Environment(\.palette) private var palette
    @State private var sync = ScrollSync()

    var body: some View {
        VStack(spacing: 0) {
            CalendarPager(index: context.weekIndex(of: context.selected), range: CalendarContext.weekSpan) { week in
                context.stepWeek(week - context.weekIndex(of: context.selected))
            } page: { week in
                strip(week)
            }
            .frame(height: 66)
            .overlay { WeekArrows(height: 66, step: context.stepWeek) }
            .padding(.bottom, 8)
            Hairline()
            DayPager(context: context, hourHeight: 58, sync: sync)
        }
    }

    private func strip(_ week: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(context.weekDays(week), id: \.self) { day in
                let selected = context.calendar.isDate(day, inSameDayAs: context.selected)
                Button {
                    Haptics.tick()
                    context.select(day)
                } label: {
                    DayNumber(day: day, weekday: day.formatted(.dateTime.weekday(.narrow)), selected: selected, today: context.isToday(day))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 34)
    }
}

struct DayPager: View {
    let context: CalendarContext
    let hourHeight: CGFloat
    let sync: ScrollSync?

    var body: some View {
        CalendarPager(index: context.index(of: context.selected), range: CalendarContext.daySpan) { index in
            context.select(context.day(index))
        } page: { index in
            DayPage(day: context.day(index), context: context, hourHeight: hourHeight, sync: sync)
        }
    }
}
