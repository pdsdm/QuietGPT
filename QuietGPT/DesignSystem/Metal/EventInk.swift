import SwiftUI

struct EventInk: View {
    let color: Color
    var origin = CGPoint.zero
    var width: CGFloat = 390
    var fold = 2.6
    var strength = 0.26

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let base = palette.background.mix(with: color, by: strength)
        MetalTime { time in
            Rectangle()
                .fill(.white)
                .colorEffect(ShaderLibrary.metalInk(
                    .float2(origin), .float(width), .float(time * 0.63), .float(scheme == .light ? 1 : 0),
                    .float(fold), .color(color), .color(base)
                ))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
