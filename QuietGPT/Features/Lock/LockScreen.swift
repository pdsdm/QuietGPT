import SwiftUI

struct LockScreen: View {
    @Binding var authenticating: Bool
    var mayAsk = true
    var visible = true
    var onUnlock: () -> Void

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
        let pose = UnlockPose(at: elapsed)
        ZStack {
            palette.background.ignoresSafeArea()

            LockStage(lock: MetalLock(open: pose.open, turn: pose.turn, tilts: true, fluid: true)) {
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
        .onChange(of: mayAsk) { askOnce() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                asked = false
                passed = false
                elapsed = 0
            }
            askOnce()
        }
        .task(id: passed && visible) {
            guard passed, visible else { return }
            await open()
        }
    }

    private func open() async {
        Haptics.arrive()
        if reduceMotion {
            elapsed = UnlockPose.length
            try? await Task.sleep(for: .milliseconds(200))
        } else {
            await DisplayFrames.play(to: UnlockPose.length) { elapsed = $0 }
        }
        guard !Task.isCancelled else { return }
        onUnlock()
    }

    private func askOnce() {
        guard !asked, mayAsk, scenePhase == .active else { return }
        asked = true
        authenticate(biometricsOnly: false)
    }

    private func authenticate(biometricsOnly: Bool) {
        guard !authenticating, !passed else { return }
        switch LockAuthentication.check(biometricsOnly: biometricsOnly) {
        case .unprotected:
            onUnlock()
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

nonisolated struct UnlockPose: Equatable {
    static let length = 0.62

    let open: Double
    let turn: Double

    init(at time: Double) {
        let t = max(0, time)
        open = max(0, 1 - exp(-8.5 * t) * (cos(10 * t) + 0.85 * sin(10 * t)))
        let x = min(1, t / 0.6)
        turn = -0.42 + 0.34 * x * x * (3 - 2 * x)
    }
}
