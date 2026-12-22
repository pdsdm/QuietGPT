import SwiftUI

struct CalendarAccessView: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let action: LocalizedStringKey
    let run: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Calendar")
                .font(QuietGPTFont.largeTitle)
                .foregroundStyle(palette.text)
                .padding(.top, 24)
                .accessibilityAddTraits(.isHeader)
            MetalLock(tilts: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(title)
                .font(QuietGPTFont.lead)
                .foregroundStyle(palette.text)
            Text(message)
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
                .padding(.top, 8)
            ShrinkButton(action, action: run)
                .padding(.top, 24)
                .padding(.bottom, 32)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
