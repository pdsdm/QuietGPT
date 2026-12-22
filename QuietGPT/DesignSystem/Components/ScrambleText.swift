import SwiftUI

struct ScrambleText: View {
    let final: String
    var active: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: String = ""

    private static let glyphs: [Character] = Array(".·:-=+*#%")

    var body: some View {
        Text(shown.isEmpty ? final : shown)
            .accessibilityLabel(final)
            .task(id: "\(active) \(final)") {
                guard active, !reduceMotion else {
                    shown = final
                    return
                }
                let characters = Array(final)
                for step in 0...14 {
                    let settled = Int(Double(characters.count) * Double(step) / 14)
                    shown = String(characters.enumerated().map { index, character in
                        index < settled || character == " " ? character : Self.glyphs.randomElement() ?? character
                    })
                    try? await Task.sleep(for: .milliseconds(45))
                    if Task.isCancelled { return }
                }
                shown = final
            }
    }
}
