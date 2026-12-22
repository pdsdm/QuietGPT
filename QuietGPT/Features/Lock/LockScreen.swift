import LocalAuthentication
import SwiftUI

struct LockScreen: View {
    @Binding var authenticating: Bool
    var onUnlock: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var failed = 0
    @State private var asked = false
    @State private var open = 0.0

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 22) {
                    MetalLock(open: open, turn: -0.42 + open * 0.34, tilts: true)
                        .frame(width: 320, height: 320)
                        .keyframeAnimator(initialValue: 0.0, trigger: failed) { content, offset in
                            content.offset(x: offset)
                        } keyframes: { _ in
                            KeyframeTrack {
                                SpringKeyframe(-12, duration: 0.08)
                                SpringKeyframe(10, duration: 0.08)
                                SpringKeyframe(-6, duration: 0.08)
                                SpringKeyframe(0, duration: 0.2)
                            }
                        }
                    VStack(spacing: 6) {
                        Text("QuietGPT is locked")
                            .font(QuietGPTFont.title)
                            .foregroundStyle(palette.text)
                        Text("Your chats are encrypted on this iPhone.")
                            .font(QuietGPTFont.subheadline)
                            .foregroundStyle(palette.text2)
                    }
                }
                Spacer()
                VStack(spacing: 8) {
                    AsciiButton("Unlock with Face ID") { authenticate(biometricsOnly: true) }
                    Button("Use passcode") { authenticate(biometricsOnly: false) }
                        .buttonStyle(QuietButtonStyle())
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .sensoryFeedback(.error, trigger: failed)
        .onAppear { askOnce() }
        .onChange(of: scenePhase) { askOnce() }
    }

    private func askOnce() {
        guard !asked, scenePhase == .active else { return }
        asked = true
        authenticate(biometricsOnly: false)
    }

    private func authenticate(biometricsOnly: Bool) {
        guard !authenticating else { return }
        let context = LAContext()
        let policy: LAPolicy = biometricsOnly ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var error: NSError?

        guard context.canEvaluatePolicy(policy, error: &error) else {
            if !context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
                onUnlock()
            } else {
                failed += 1
            }
            return
        }

        authenticating = true
        Task {
            let success = (try? await context.evaluatePolicy(policy, localizedReason: "Unlock your chats")) ?? false
            if success {
                withAnimation(Motion.release) { open = 1 }
                Haptics.arrive()
                try? await Task.sleep(for: .milliseconds(620))
                authenticating = false
                onUnlock()
            } else {
                authenticating = false
                failed += 1
            }
        }
    }
}
