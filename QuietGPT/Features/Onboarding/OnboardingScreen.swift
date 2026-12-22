import SwiftUI
import UIKit

struct OnboardingScreen: View {
    var onFinish: (_ useLock: Bool) -> Void

    @Environment(\.palette) private var palette
    @State private var page = 0
    @State private var appeared = false
    @State private var slide = 0.0

    private static let pageCount = 4

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            MetalSea(edge: 0.5)

            VStack(spacing: 0) {
                indicator
                    .padding(.top, 12)

                ZStack {
                    switch page {
                    case 0: intro.transition(pageTransition)
                    case 1: rules.transition(pageTransition)
                    case 2: proof.transition(pageTransition)
                    default: lock.transition(pageTransition)
                    }
                }
                .frame(maxHeight: .infinity)

                actions
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .animation(Motion.soft, value: page)
        .onAppear {
            withAnimation(Motion.soft.delay(0.1)) { appeared = true }
        }
    }

    private var pageTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 40)).combined(with: AnyTransition(.blurReplace)),
            removal: .opacity.combined(with: .offset(x: -40)).combined(with: AnyTransition(.blurReplace))
        )
    }

    private var indicator: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.pageCount, id: \.self) { index in
                Capsule()
                    .fill(index == page ? palette.text : palette.line)
                    .frame(width: index == page ? 20 : 6, height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(page + 1) of \(Self.pageCount)")
    }

    private var intro: some View {
        VStack(spacing: 14) {
            MetalLock(finish: .ascii, tilts: true)
                .frame(width: 280, height: 280)
            MetalTitle()
                .frame(height: 92)
                .padding(.horizontal, -6)
            Text("Your rules. One tap.")
                .font(QuietGPTFont.lead)
                .foregroundStyle(palette.text2)
                .multilineTextAlignment(.center)
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 12)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("You write\nthe rules.")
                .font(QuietGPTFont.display)
                .tracking(-1)
                .foregroundStyle(palette.text)

            RuleDemo()

            Text("Your rules work in the QuietGPT keyboard, in any app. To add it, go to Settings > General > Keyboard > Keyboards > Add New Keyboard > QuietGPT.")
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var proof: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Nothing leaves\nthis phone.")
                .font(QuietGPTFont.display)
                .tracking(-1)
                .foregroundStyle(palette.text)
            ProofLines(lines: [
                (String(localized: "account"), String(localized: "none")),
                (String(localized: "cloud"), String(localized: "none")),
                (String(localized: "tracking"), String(localized: "none")),
                (String(localized: "airplane mode"), String(localized: "works")),
                (String(localized: "sent"), NetworkMeter.format(NetworkWatch.shared.total.sentBytes))
            ])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lock: some View {
        VStack(spacing: 18) {
            MetalLock(open: 1 - slide, turn: -0.42 + (1 - slide) * 0.34, tilts: true)
                .frame(width: 280, height: 280)
            Text("Lock your chats")
                .font(QuietGPTFont.display)
                .tracking(-1)
                .foregroundStyle(palette.text)
            Text("Only your face opens QuietGPT. You can change this later in Settings.")
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 290)
        }
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 8) {
            switch page {
            case 0:
                LiquidButton("Begin") { page = 1 }
                    .transition(.blurReplace)
            case 1:
                ShrinkButton("Open Settings") {
                    page = 2
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .transition(.blurReplace)
                Button("Later") { page = 2 }
                    .buttonStyle(QuietButtonStyle())
                    .transition(.opacity)
            case 2:
                ShrinkButton("Continue") { page = 3 }
                    .transition(.blurReplace)
            default:
                MetalSlider(title: String(localized: "Slide to lock"), done: String(localized: "Locked"), value: $slide, height: 68) {
                    onFinish(true)
                }
                .transition(.blurReplace)
                Button("Not now") { onFinish(false) }
                    .buttonStyle(QuietButtonStyle())
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 120, alignment: .bottom)
    }
}

private struct RuleDemo: View {
    @Environment(\.palette) private var palette
    @State private var applied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            line("your rule", "Do not use emoji. Use short sentences.")
            Rectangle()
                .fill(palette.line)
                .frame(height: 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(applied ? "one tap" : "you write")
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(palette.text2)
                    .contentTransition(.opacity)
                ZStack(alignment: .topLeading) {
                    if applied {
                        Text("Can you send me the file by tomorrow? Thanks.")
                            .foregroundStyle(palette.text)
                            .transition(.blurReplace)
                    } else {
                        Text("hey!! can u send me the file by tomorrow pls 🙏")
                            .foregroundStyle(palette.text2)
                            .transition(.blurReplace)
                    }
                }
                .font(QuietGPTFont.lead)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
            }
        }
        .animation(Motion.soft, value: applied)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(applied ? 3.2 : 1.8))
                if !Task.isCancelled { applied.toggle() }
            }
        }
    }

    private func line(_ label: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(QuietGPTFont.mono)
                .foregroundStyle(palette.text2)
            Text(text)
                .font(QuietGPTFont.callout)
                .foregroundStyle(palette.text)
        }
    }
}

private struct ProofLines: View {
    let lines: [(label: String, value: String)]

    @Environment(\.palette) private var palette
    @State private var visible = 0

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack {
                    Text(line.label)
                        .foregroundStyle(palette.text2)
                    Spacer()
                    ScrambleText(final: line.value, active: index < visible)
                        .foregroundStyle(palette.text)
                }
                .font(QuietGPTFont.mono)
                .frame(height: 46)
                .overlay(alignment: .bottom) {
                    if index < lines.count - 1 {
                        Rectangle().fill(palette.line).frame(height: 1)
                    }
                }
                .opacity(index < visible ? 1 : 0)
                .offset(y: index < visible ? 0 : 6)
            }
        }
        .task {
            for index in 1...lines.count {
                try? await Task.sleep(for: .milliseconds(220))
                if Task.isCancelled { return }
                withAnimation(Motion.soft) { visible = index }
            }
        }
    }
}
