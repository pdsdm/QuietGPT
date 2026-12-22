import SwiftUI

struct DrawnStyle: Identifiable, Equatable {
    var value: RewriteStyle
    var isPerson = false

    var id: UUID { value.id }
}

struct KeyboardDrawing: View {
    private static let rowHeight: CGFloat = 38
    private static let rowGap: CGFloat = 8
    private static let gap: CGFloat = 5
    private static var bodyHeight: CGFloat { (rowHeight + rowGap) * 4 }

    let language: KeyLanguage
    let chips: [DrawnStyle]
    let tiles: [DrawnStyle]
    let active: UUID?
    let showsAsk: Bool
    let showsAskChip: Bool
    @Binding var showsPanel: Bool
    let onTap: (DrawnStyle) -> Void
    let onUndo: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var style: KeyStyle { .current(scheme) }

    var body: some View {
        VStack(spacing: 6) {
            topRow
                .frame(height: 46)
            ZStack {
                if showsPanel {
                    panel
                        .transition(.opacity.combined(with: .offset(y: 14)))
                } else {
                    keys
                        .transition(.opacity.combined(with: .offset(y: 14)))
                }
            }
            .frame(height: Self.bodyHeight, alignment: .top)
        }
        .padding(EdgeInsets(top: 8, leading: 5, bottom: 10, trailing: 5))
        .background(Color(style.background), in: .rect(cornerRadius: Radius.large, style: .continuous))
        .animation(reduceMotion ? nil : Motion.quick, value: showsPanel)
        .animation(reduceMotion ? nil : Motion.quick, value: chips)
        .animation(reduceMotion ? nil : Motion.quick, value: active)
        .dynamicTypeSize(.large)
    }

    private var topRow: some View {
        HStack(spacing: 6) {
            Button {
                Haptics.tick()
                showsPanel.toggle()
            } label: {
                LockMark()
                    .fill(Color(style.text))
                    .frame(width: 21, height: 21)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .accessibilityLabel(showsPanel ? Text("Show the keys") : Text("Show the panel"))

            if showsPanel {
                Text(BrandFont.name)
                    .font(BrandFont.font(size: 17, weight: .semibold))
                    .foregroundStyle(Color(style.text))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if active != nil {
                    Button(action: onUndo) {
                        KeyChip(title: String(localized: "Undo"), height: 38)
                            .frame(height: 44)
                    }
                    .buttonStyle(PressableStyle())
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(chips) { item in
                            chip(item)
                        }
                        if showsAskChip {
                            Button {
                                showsPanel = true
                            } label: {
                                KeyChip(title: String(localized: "Ask"), height: 38)
                                    .frame(height: 44)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func chip(_ item: DrawnStyle) -> some View {
        let isActive = item.id == active
        return Button {
            onTap(item)
        } label: {
            KeyChip(title: item.value.title, active: isActive, height: 38, ink: .white) {
                ActiveMetal()
            }
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle(scale: 0.93))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var panel: some View {
        VStack(spacing: 8) {
            if showsAsk {
                Text("Ask for any change")
                    .font(BrandFont.font(size: 15))
                    .foregroundStyle(Color(style.secondary))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .overlay { Capsule().strokeBorder(KeyboardInk.outline(scheme), lineWidth: 1.5) }
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(tiles) { item in
                        tile(item)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 5)
        .padding(.top, 2)
    }

    private func tile(_ item: DrawnStyle) -> some View {
        let isActive = item.id == active
        return Button {
            onTap(item)
        } label: {
            StyleTile(title: item.value.title, symbol: item.value.symbol(isPerson: item.isPerson), active: isActive, ink: .white) {
                ActiveMetal()
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var keys: some View {
        GeometryReader { proxy in
            let unit = min(33.5, (proxy.size.width - Self.gap * 9) / 10)
            let rows = language.letterRows
            let side = min(46, (proxy.size.width - unit * 7 - Self.gap * 8) / 2)
            let part = (proxy.size.width - Self.gap * 2) / 8.2
            VStack(spacing: Self.rowGap) {
                row(rows[0], width: unit)
                row(rows[1], width: unit)
                HStack(spacing: Self.gap) {
                    symbolKey("shift", width: side)
                    ForEach(rows[2], id: \.self) { key($0, width: unit) }
                    symbolKey("delete.left", width: side)
                }
                HStack(spacing: Self.gap) {
                    key("123", width: part * 1.6, size: 15)
                    key(language.spaceTitle, width: part * 5, size: 15)
                    key(language.returnTitle, width: part * 1.6, size: 15)
                }
            }
            .padding(.top, Self.rowGap)
            .frame(width: proxy.size.width)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Keys"))
        .accessibilityValue(Text(language.tag))
    }

    private func row(_ letters: [String], width: CGFloat) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(letters, id: \.self) { key($0, width: width) }
        }
    }

    private func key(_ title: String, width: CGFloat, size: CGFloat = 20) -> some View {
        Text(title)
            .font(.system(size: size))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .modifier(KeyFace(width: width, height: Self.rowHeight, style: style))
    }

    private func symbolKey(_ name: String, width: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: 15))
            .modifier(KeyFace(width: width, height: Self.rowHeight, style: style))
    }
}

private struct KeyFace: ViewModifier {
    let width: CGFloat
    let height: CGFloat
    let style: KeyStyle

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color(style.text))
            .frame(width: max(0, width), height: height)
            .background(Color(style.key), in: .rect(cornerRadius: KeyStyle.radius, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 0, y: 1)
    }
}

private struct ActiveMetal: View {
    var body: some View {
        MetalTime { time in
            MetalBar(kind: .capsule, time: time)
        }
    }
}
