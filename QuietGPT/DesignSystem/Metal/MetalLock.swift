import SwiftUI
import UIKit

struct MetalLock: View, Animatable {
    enum Finish {
        case chrome
        case ascii
        case logo
    }

    var finish = Finish.chrome
    var open = 0.0
    var turn = -0.42
    var sway = 0.06
    var spin = false
    var tilts = false
    var fluid = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette
    @State private var engine = Engine()

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(open, turn) }
        set {
            open = newValue.first
            turn = newValue.second
        }
    }

    var body: some View {
        MetalTime(interval: fluid ? 1.0 / 60 : 1.0 / 30, paused: finish == .logo && !spin && engine.settled) { time in
            let pose = engine.pose(time: time, open: open, turn: turn, sway: sway, spin: spin, finish: finish, tilt: tilts ? FieldInput.shared.tilt : .zero)
            Rectangle()
                .fill(finish == .ascii ? palette.text : .white)
                .visualEffect { [finish, scheme] content, proxy in
                    content.colorEffect(Self.shader(finish, size: proxy.size, time: time, light: scheme == .light, pose: pose))
                }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { if tilts { FieldInput.shared.start() } }
        .onDisappear { if tilts { FieldInput.shared.stop() } }
    }

    nonisolated private static func shader(_ finish: Finish, size: CGSize, time: Double, light: Bool, pose: Pose) -> Shader {
        let theme = Shader.Argument.float(light ? 1 : 0)
        let turn = Shader.Argument.float2(pose.yaw, pose.pitch)
        let shackle = Shader.Argument.float2(pose.lift, pose.swing)
        switch finish {
        case .ascii:
            return ShaderLibrary.asciiLock(.float2(size), .float(time), theme, .float2(GlyphAtlas.cell), turn, shackle, .float(pose.flash), .image(GlyphAtlas.image))
        case .chrome, .logo:
            return ShaderLibrary.metalLock(.float2(size), .float(time), theme, .float(finish == .logo ? 1 : 0), turn, shackle, .float(pose.flash))
        }
    }

    static func prepare(_ finish: Finish) async {
        try? await shader(finish, size: CGSize(width: 320, height: 320), time: 0, light: false, pose: Pose()).compile(as: .colorEffect)
    }

    struct Pose: Sendable {
        var yaw = 0.0
        var pitch = 0.16
        var lift = 0.0
        var swing = 0.0
        var flash = 0.0
    }

    private final class Engine {
        private var last: Double?
        private var speed = 0.0
        private var angle = 0.0
        private var closedAt: Double?
        private var wasOpen = false
        private(set) var settled = false

        func pose(time: Double, open: Double, turn: Double, sway: Double, spin: Bool, finish: Finish, tilt: CGPoint) -> Pose {
            let dt = min(0.05, max(0, time - (last ?? time)))
            last = time
            var pose = Pose()
            if finish == .logo {
                speed += ((spin ? 4.6 : 0) - speed) * min(1, dt * 3)
                if spin || speed > 0.6 {
                    angle += speed * dt
                    settled = false
                } else {
                    let rest = (angle / (2 * .pi)).rounded() * 2 * .pi
                    angle += (rest - angle) * min(1, dt * 5)
                    settled = abs(rest - angle) < 0.002
                }
                pose.yaw = angle - 0.5
                return pose
            }
            let q = min(1.15, max(0, open))
            if q > 0.5 {
                wasOpen = true
                closedAt = nil
            } else if wasOpen, q < 0.04 {
                wasOpen = false
                closedAt = time
            }
            pose.lift = q * 0.44
            pose.swing = smooth(0.72, 1, q) * -0.45
            pose.yaw = turn + sway * sin(time * 0.8) + tilt.x * 0.5
            pose.pitch = 0.16 + tilt.y * 0.25
            if let closedAt, time - closedAt < 1 {
                pose.flash = max(0, time - closedAt)
            }
            return pose
        }
    }
}

nonisolated enum GlyphAtlas {
    static let cell = CGSize(width: 4.6, height: 7.4)
    private static let glyphs: [String] = " .:-=+*o#%@|/-\\".map(String.init)

    static let image: Image = {
        let scale: CGFloat = 4
        let size = CGSize(width: cell.width * scale, height: cell.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let sheet = CGSize(width: (size.width * CGFloat(glyphs.count)).rounded(), height: size.height.rounded())
        let picture = UIGraphicsImageRenderer(size: sheet, format: format).image { _ in
            let font = UIFont.monospacedSystemFont(ofSize: size.height * 0.92, weight: .semibold)
            for (index, glyph) in glyphs.enumerated() {
                let text = NSAttributedString(string: glyph, attributes: [.font: font, .foregroundColor: UIColor.white])
                let bounds = text.size()
                text.draw(at: CGPoint(x: (CGFloat(index) + 0.5) * size.width - bounds.width / 2, y: (size.height - bounds.height) / 2))
            }
        }
        return Image(uiImage: picture)
    }()
}
