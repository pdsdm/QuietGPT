import SwiftUI

/// Only the idle chat and the introduction run this shader.
struct Mercury: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var epoch = Date()
    @State private var touch = CGPoint(x: 2, y: 2)
    @State private var held = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || phase != .active)) { frame in
                let t = reduced ? 0 : frame.date.timeIntervalSince(epoch)
                Rectangle()
                    .colorEffect(ShaderLibrary.mercury(
                        .float2(proxy.size), .float(t), .float2(touch),
                        .float(scheme == .light ? 1 : 0)
                    ))
            }
            .scaleEffect(held && !reduced ? 1.065 : 1)
            .animation(.spring(duration: 0.45, bounce: 0.32), value: held)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !reduced, side > 0 else { return }
                    held = true
                    touch = CGPoint(x: (value.location.x - proxy.size.width / 2) / (side * 0.395),
                                    y: (value.location.y - proxy.size.height / 2) / (side * 0.395))
                }
                .onEnded { _ in
                    held = false
                    touch = CGPoint(x: 2, y: 2)
                })
        }
        .accessibilityHidden(true)
    }
}
