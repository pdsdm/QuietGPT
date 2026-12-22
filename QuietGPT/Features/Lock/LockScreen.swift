import SwiftUI

struct LockScreen: View {
    private static let speed = 1.6

    @Binding var authenticating: Bool
    let onUnlock: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var failed = 0
    @State private var asked = false
    @State private var passed = false
    @State private var elapsed = 0.0

    private var waits: Bool {
        asked && !authenticating && !passed
    }

    var body: some View {
        let pose = SplashPose(at: elapsed)
        ZStack {
            palette.background.ignoresSafeArea()

            LockStage(lock: MetalLock(open: pose.open, turn: pose.turn, tilts: true, fluid: true), drop: pose.drop) {
                VStack(spacing: 6) {
                    Text("QuietGPT is locked")
                        .font(QuietGPTFont.title)
                        .foregroundStyle(palette.text)
                    Text("Your chats are encrypted on this iPhone.")
                        .font(QuietGPTFont.subheadline)
                        .foregroundStyle(palette.text2)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .opacity(waits ? 1 : 0)
            }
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

            VStack(spacing: 8) {
                Spacer()
                AsciiButton("Unlock with Face ID") { authenticate(biometricsOnly: true) }
                Button("Use passcode") { authenticate(biometricsOnly: false) }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .opacity(waits ? 1 : 0)
            .allowsHitTesting(waits)
            .accessibilityHidden(!waits)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(.easeOut(duration: 0.25), value: waits)
        .sensoryFeedback(.error, trigger: failed)
        .onAppear { askOnce() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                asked = false
                passed = false
                elapsed = 0
            }
            askOnce()
        }
        .task(id: passed) {
            guard passed else { return }
            await close()
            if !Task.isCancelled { onUnlock() }
        }
    }

    private func close() async {
        guard !reduceMotion else {
            elapsed = SplashPose.settled
            try? await Task.sleep(for: .milliseconds(250))
            return
        }
        await MetalLock.prepare(.chrome)
        await DisplayFrames.play(to: SplashPose.settled / Self.speed) { time in
            let next = min(SplashPose.settled, time * Self.speed)
            if elapsed < SplashPose.closed, next >= SplashPose.closed { Haptics.arrive() }
            elapsed = next
        }
    }

    private func askOnce() {
        guard !asked, scenePhase == .active else { return }
        asked = true
        authenticate(biometricsOnly: false)
    }

    private func authenticate(biometricsOnly: Bool) {
        guard !authenticating, !passed else { return }
        switch LockAuthentication.check(biometricsOnly: biometricsOnly) {
        case .unprotected:
            passed = true
        case .unavailable:
            failed += 1
        case .ready(let context, let policy):
            authenticating = true
            Task {
                if await LockAuthentication.passes(context, policy, reason: "Unlock your chats") {
                    passed = true
                } else {
                    failed += 1
                }
                authenticating = false
            }
        }
    }
}
