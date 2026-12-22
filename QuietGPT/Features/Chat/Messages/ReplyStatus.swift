import SwiftUI

struct ReplyStatus: View {
    let text: LocalizedStringKey
    let working: Bool

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            MetalLock(finish: .logo, spin: working)
                .frame(width: 34, height: 34)
                .padding(.leading, -5)
            if working, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                    label.foregroundStyle(LinearGradient(
                        colors: [palette.text2, palette.text, palette.text2],
                        startPoint: UnitPoint(x: phase * 2.4 - 1, y: 0.5),
                        endPoint: UnitPoint(x: phase * 2.4 - 0.4, y: 0.5)
                    ))
                }
            } else {
                label.foregroundStyle(palette.text2)
            }
        }
        .frame(height: 32)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(text)
            .font(QuietGPTFont.callout)
            .lineLimit(1)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.3), value: working)
    }
}
