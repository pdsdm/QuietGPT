import SwiftUI

struct WeekView: View {
    let context: CalendarContext
    let openDay: (Date) -> Void

    @Environment(\.palette) private var palette
    @State private var sync = ScrollSync()

    private static let hours: CGFloat = 15

    var body: some View {
        GeometryReader { proxy in
            let hourHeight = max(33, (proxy.size.height - 67) / Self.hours)
            CalendarPager(index: context.weekIndex(of: context.selected), range: CalendarContext.weekSpan) { week in
                context.stepWeek(week - context.weekIndex(of: context.selected))
            } page: { week in
                WeekPage(week: week, context: context, sync: sync, hourHeight: hourHeight, openDay: openDay)
            }
            .overlay(alignment: .top) { WeekArrows(height: 66, step: context.stepWeek) }
        }
    }
}

private struct WeekPage: View {
    let week: Int
    let context: CalendarContext
    let sync: ScrollSync
    let hourHeight: CGFloat
    let openDay: (Date) -> Void

    @Environment(\.palette) private var palette

    private static let leading: CGFloat = 34
    private static let trailing: CGFloat = 30
    private static let top: CGFloat = 9

    private var current: Bool {
        week == context.weekIndex(of: context.selected)
    }

    var body: some View {
        let days = context.weekDays(week)
        VStack(spacing: 0) {
            header(days)
            Hairline()
            allDay(days)
            GeometryReader { proxy in
                SyncedScroll(sync: sync, current: current, hourHeight: hourHeight, start: 8) { window in
                    grid(days, width: proxy.size.width, hourHeight: hourHeight, window: window)
                }
            }
        }
    }

    private func header(_ days: [Date]) -> some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                Button {
                    Haptics.tick()
                    openDay(day)
                } label: {
                    DayNumber(day: day, weekday: day.formatted(.dateTime.weekday(.abbreviated)).localizedCapitalized, selected: context.calendar.isDate(day, inSameDayAs: context.selected), today: context.isToday(day))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(String(localized: "Open \(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))"))
            }
        }
        .padding(.leading, Self.leading)
        .padding(.trailing, Self.trailing)
    }

    @ViewBuilder private func allDay(_ days: [Date]) -> some View {
        let columns = days.map { context.allDay(on: $0) }
        if columns.contains(where: { !$0.isEmpty }) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.offset) { position, items in
                    VStack(spacing: 2) {
                        ForEach(items.prefix(2)) { item in
                            Button {
                                context.open(item)
                            } label: {
                                Text(item.name)
                                    .font(BrandFont.font(size: 11, weight: .medium))
                                    .foregroundStyle(item.end <= context.now ? palette.text2 : palette.text)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 4)
                                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 20, alignment: .leading)
                                    .background {
                                        EventFill(color: palette.events[item.color], look: item.end <= context.now ? .past : .plain, origin: .zero, width: 1, fold: 1)
                                    }
                                    .clipShape(.rect(cornerRadius: 7, style: .continuous))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityLabel(String(localized: "All day: \(item.name)"))
                        }
                        if items.count > 2 {
                            Button {
                                openDay(days[position])
                            } label: {
                                Text(verbatim: "+\(items.count - 2)")
                                    .font(BrandFont.font(size: 11))
                                    .foregroundStyle(palette.text2)
                                    .frame(maxWidth: .infinity, minHeight: 20)
                            }
                        }
                    }
                    .padding(.horizontal, 1)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 5)
            .padding(.leading, Self.leading)
            .padding(.trailing, Self.trailing)
            Hairline()
        }
    }

    private struct Block {
        let item: CalendarItem
        let rect: CGRect
        let room: CGFloat
    }

    private func layout(_ days: [Date], column: CGFloat, hourHeight: CGFloat) -> [[Block]] {
        days.enumerated().map { position, day in
            let placed = CalendarMath.placed(context.timed(on: day), title: Int((17 / hourHeight * 60).rounded(.up)))
            let rects = placed.map { entry in
                let from = CGFloat(CalendarLayout.minutes(of: entry.item.start, on: day, calendar: context.calendar))
                let to = CGFloat(CalendarLayout.minutes(of: entry.item.end, on: day, calendar: context.calendar))
                let lane = CalendarMath.lane(entry, width: column - 2, gap: 0, inset: 6)
                return CGRect(x: Self.leading + CGFloat(position) * column + 1 + lane.x, y: from / 60 * hourHeight + 1, width: lane.width, height: max(17, (to - from) / 60 * hourHeight - 2))
            }
            return placed.enumerated().map { index, entry in
                Block(item: entry.item, rect: rects[index], room: CalendarMath.room(for: index, in: rects))
            }
        }
    }

    private func grid(_ days: [Date], width: CGFloat, hourHeight: CGFloat, window: InkWindow) -> some View {
        let column = max(0, (width - Self.leading - Self.trailing) / 7)
        let height = hourHeight * 24
        let columns = layout(days, column: column, hourHeight: hourHeight)
        let visible = columns.joined().filter { $0.item.end > context.now && window.onScreen($0.rect.minY, $0.rect.height) }.count
        let calm = visible > InkWindow.most || !current
        return ZStack(alignment: .topLeading) {
            ForEach(0...24, id: \.self) { hour in
                HStack(spacing: 0) {
                    Text(String(format: "%02d", hour))
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(palette.text2)
                        .frame(width: Self.leading)
                    Rectangle()
                        .fill(palette.line)
                        .frame(height: 1)
                }
                .frame(width: width - Self.trailing, height: 16)
                .offset(y: CGFloat(hour) * hourHeight - 8)
                .accessibilityHidden(true)
            }
            ForEach(Array(days.enumerated()), id: \.element) { position, day in
                Color.clear
                    .contentShape(.rect)
                    .frame(width: column, height: height)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(palette.line)
                            .frame(width: 1)
                    }
                    .onTapGesture { point in
                        create(on: day, minutes: CalendarLayout.slot(at: point.y, hourHeight: hourHeight))
                    }
                    .accessibilityElement()
                    .accessibilityLabel(String(localized: "New event on \(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { create(on: day, minutes: 9 * 60) }
                    .offset(x: Self.leading + CGFloat(position) * column)
            }
            ForEach(columns.joined().map(\.self), id: \.item.id) { block in
                let past = block.item.end <= context.now
                let look: EventFill.Look = past ? .past : !window.shows(block.rect.minY, block.rect.height) ? .plain : calm ? .still : .ink
                WeekBlock(item: block.item, size: block.rect.size, room: block.room, look: look, origin: CGPoint(x: block.rect.minX, y: block.rect.minY + Self.top), width: width) {
                    context.open(block.item)
                }
                .offset(x: block.rect.minX, y: block.rect.minY)
            }
            if let position = days.firstIndex(where: context.isToday) {
                let minutes = CGFloat(CalendarLayout.minutes(of: context.now, on: days[position], calendar: context.calendar))
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(palette.blue)
                        .frame(height: 2)
                    Circle()
                        .fill(palette.blue)
                        .frame(width: 8, height: 8)
                        .offset(x: -3)
                }
                .frame(width: column, height: 8)
                .offset(x: Self.leading + CGFloat(position) * column, y: minutes / 60 * hourHeight - 4)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Now, \(context.now.clockText)"))
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .padding(.top, Self.top)
        .padding(.bottom, 24)
    }

    private func create(on day: Date, minutes: Int) {
        Haptics.press()
        context.create(CalendarLayout.date(on: day, minutes: minutes, calendar: context.calendar))
    }
}

private struct WeekBlock: View {
    let item: CalendarItem
    let size: CGSize
    let room: CGFloat
    let look: EventFill.Look
    let origin: CGPoint
    let width: CGFloat
    let action: () -> Void

    @Environment(\.palette) private var palette

    private var lines: Int {
        max(1, Int((min(size.height, room) - 4) / 13.2))
    }

    var body: some View {
        Button(action: action) {
            Text(item.name)
                .font(BrandFont.font(size: 11, weight: .medium))
                .lineLimit(lines)
                .foregroundStyle(look == .past ? palette.text2 : palette.text)
                .shadow(color: look == .past ? .clear : palette.background, radius: 1.5)
                .shadow(color: look == .past ? .clear : palette.background.opacity(0.7), radius: 3)
                .padding(.leading, 4)
                .padding(.trailing, 2)
                .padding(.top, size.height < 24 ? 1 : 4)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background {
                    EventFill(color: palette.events[item.color], look: look, origin: origin, width: width, fold: 5)
                }
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.background, lineWidth: 1.5) }
                .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(item.name), \(item.start.clockText) – \(item.end.clockText)")
    }
}
