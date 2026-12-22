import SwiftUI

struct SplashScreen: View {
    static let duration: Duration = .seconds(2.6)
    static let shortDuration: Duration = .seconds(0.6)

    var leaving = false

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = 1.0
    @State private var turn = -1.1
    @State private var showsName = false

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 12) {
                MetalLock(finish: .ascii, open: open, turn: turn)
                    .frame(width: 320, height: 320)
                MetalTitle()
                    .frame(height: 74)
                    .padding(.horizontal, 48)
                    .opacity(showsName ? 1 : 0)
                    .blur(radius: showsName ? 0 : 8)
            }
            .opacity(leaving ? 0 : 1)
            .scaleEffect(leaving ? 1.03 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BrandFont.name)
        .onAppear {
            guard !reduceMotion else {
                open = 0
                turn = -0.42
                showsName = true
                return
            }
            withAnimation(.spring(response: 1.1, dampingFraction: 0.85)) { turn = -0.42 }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.62).delay(0.85)) { open = 0 }
            withAnimation(.easeOut(duration: 0.6).delay(1.1)) { showsName = true }
        }
        .task {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(1010))
            if !Task.isCancelled { Haptics.arrive() }
        }
    }
}

#Preview {
    SplashScreen()
}
