import SwiftUI

struct DayPage: View {
    let day: Date
    let context: CalendarContext
    let hourHeight: CGFloat
    let sync: ScrollSync?

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    private static let top: CGFloat = 16
    private static let side: CGFloat = 20
    private static let gutter: CGFloat = 54

    var body: some View {
        VStack(spacing: 0) {
            allDay
            GeometryReader { proxy in
                SyncedScroll(sync: sync, current: context.calendar.isDate(day, inSameDayAs: context.selected), hourHeight: hourHeight, start: start) { window in
                    timeline(width: proxy.size.width, window: window)
                }
            }
        }
    }

    @ViewBuilder private var allDay: some View {
        let items = context.allDay(on: day)
        if !items.isEmpty {
            VStack(spacing: 4) {
                ForEach(items.prefix(3)) { item in
                    Button {
                        context.open(item)
                    } label: {
                        Text(item.name)
                            .font(BrandFont.font(size: 16, weight: .medium))
                            .foregroundStyle(item.end <= context.now ? palette.text2 : palette.text)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .background {
                                EventFill(color: palette.events[item.color], look: item.end <= context.now ? .past : .plain, origin: .zero, width: 1, fold: 1)
                            }
                            .clipShape(.rect(cornerRadius: Radius.small, style: .continuous))
                            .contentShape(.rect.inset(by: -4))
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .accessibilityLabel(String(localized: "All day: \(item.name)"))
                }
                if items.count > 3 {
                    Text(verbatim: "+\(items.count - 3)")
                        .font(QuietGPTFont.footnote)
                        .foregroundStyle(palette.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 10)
            .padding(.leading, Self.side + Self.gutter)
            .padding(.trailing, Self.side)
            .padding(.bottom, 8)
        }
    }

    private func y(_ minutes: Int) -> CGFloat {
        CGFloat(minutes) / 60 * hourHeight
    }

    private var start: CGFloat {
        let minutes: Int
        if context.isToday(day) {
            minutes = CalendarLayout.minutes(of: context.now, on: day, calendar: context.calendar) - 90
        } else {
            minutes = (context.timed(on: day).first.map { CalendarLayout.minutes(of: $0.start, on: day, calendar: context.calendar) } ?? 9 * 60) - 60
        }
        return max(0, CGFloat(minutes) / 60)
    }

    private var now: Int? {
        context.isToday(day) ? CalendarLayout.minutes(of: context.now, on: day, calendar: context.calendar) : nil
    }

    private func timeline(width: CGFloat, window: InkWindow) -> some View {
        let inner = max(0, width - Self.side * 2)
        return ZStack(alignment: .topLeading) {
            hours
            free
            blocks(width: inner, page: width, window: window)
            if let now {
                nowLine(now)
            }
        }
        .frame(width: inner, height: y(24 * 60), alignment: .topLeading)
        .padding(.horizontal, Self.side)
        .padding(.top, Self.top)
        .padding(.bottom, 40)
    }

    private var hours: some View {
        ForEach(0...24, id: \.self) { hour in
            let near = now.map { abs(y(hour * 60) - y($0)) < 15 } ?? false
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(palette.line)
                    .frame(height: 1)
                Text(hour == 24 ? "24:00" : CalendarMath.clock(hour * 60))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(palette.text2)
                    .padding(.trailing, 8)
                    .background(palette.background)
                    .opacity(near ? 0 : 1)
            }
            .frame(height: 16)
            .offset(y: y(hour * 60) - 8)
            .accessibilityHidden(true)
        }
    }

    private var free: some View {
        let slots = CalendarMath.free(context.timed(on: day), on: day, calendar: context.calendar)
        return ForEach(slots, id: \.lowerBound) { slot in
            let middle = (y(slot.lowerBound) + y(slot.upperBound)) / 2
            let gap = now.map { middle - y($0) } ?? 100
            Text("Free \(CalendarMath.length(slot.upperBound - slot.lowerBound))")
                .font(BrandFont.font(size: 15))
                .foregroundStyle(palette.text2)
                .padding(.vertical, 3)
                .padding(.trailing, 12)
                .background(palette.background)
                .frame(height: 24)
                .offset(x: Self.gutter, y: middle - 12 + (abs(gap) < 16 ? (gap < 0 ? -20 - gap : 20 - gap) : 0))
        }
    }

    private func blocks(width: CGFloat, page: CGFloat, window: InkWindow) -> some View {
        let placed = CalendarMath.placed(context.timed(on: day), title: Int((25 / hourHeight * 60).rounded(.up)))
        let next = context.isToday(day) ? placed.map(\.item).first { $0.start > context.now }?.id : nil
        let frames = placed.map { entry in
            let from = CalendarLayout.minutes(of: entry.item.start, on: day, calendar: context.calendar)
            let to = CalendarLayout.minutes(of: entry.item.end, on: day, calendar: context.calendar)
            let lane = CalendarMath.lane(entry, width: width - Self.gutter, gap: 4, inset: 18)
            let height = max(entry.item.id == next ? 52 : 30, y(to - from) - 3)
            return (item: entry.item, stacked: entry.depth > 0, rect: CGRect(x: Self.gutter + lane.x, y: y(from) + 1, width: lane.width, height: height))
        }
        let rects = frames.map(\.rect)
        let visible = frames.filter { $0.item.end > context.now && window.onScreen($0.rect.minY, $0.rect.height) }.count
        let calm = visible > InkWindow.most || !context.calendar.isDate(day, inSameDayAs: context.selected)
        return ForEach(Array(frames.enumerated()), id: \.element.item.id) { index, entry in
            let past = entry.item.end <= context.now
            let look: EventFill.Look = past ? .past : !window.shows(entry.rect.minY, entry.rect.height) ? .plain : calm ? .still : .ink
            DayBlock(
                item: entry.item,
                size: entry.rect.size,
                room: CalendarMath.room(for: index, in: rects),
                stacked: entry.stacked,
                radius: entry.item.id == next ? 14 : Radius.small,
                look: look,
                origin: CGPoint(x: entry.rect.minX + Self.side, y: entry.rect.minY + Self.top),
                width: page
            ) {
                context.open(entry.item)
            }
            .offset(x: entry.rect.minX, y: entry.rect.minY)
        }
    }

    private func nowLine(_ minutes: Int) -> some View {
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(palette.blue)
                .frame(height: 2)
            Text(CalendarMath.clock(minutes))
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.blue)
                .padding(.trailing, 8)
                .background(palette.background)
        }
        .frame(height: 16)
        .offset(y: y(minutes) - 8)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Now, \(CalendarMath.clock(minutes))"))
    }
}

private struct DayBlock: View {
    let item: CalendarItem
    let size: CGSize
    let room: CGFloat
    let stacked: Bool
    let radius: CGFloat
    let look: EventFill.Look
    let origin: CGPoint
    let width: CGFloat
    let action: () -> Void

    @Environment(\.palette) private var palette

    private var time: String {
        "\(item.start.clockText) – \(item.end.clockText)"
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(BrandFont.font(size: 16, weight: .medium))
                    .lineLimit(1)
                if min(size.height, room) > 45 {
                    Text(time)
                        .font(.system(size: 13, design: .monospaced))
                        .lineLimit(1)
                        .opacity(0.8)
                }
            }
            .foregroundStyle(look == .past ? palette.text2 : palette.text)
            .shadow(color: look == .past ? .clear : palette.background, radius: 2)
            .shadow(color: look == .past ? .clear : palette.background.opacity(0.7), radius: 4)
            .padding(.horizontal, 12)
            .padding(.vertical, min(size.height, room) > 45 ? 7 : size.height > 45 ? 4 : 2)
            .frame(width: size.width, height: size.height, alignment: size.height > 45 || room < size.height ? .topLeading : .leading)
            .background {
                EventFill(color: palette.events[item.color], look: look, origin: origin, width: width, fold: 2.6)
            }
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
            .background {
                if stacked {
                    RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
                        .fill(palette.background)
                        .padding(-2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityLabel("\(item.name), \(time)")
    }
}

extension Date {
    var clockText: String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return CalendarMath.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }
}
