import SwiftUI
import UIKit

struct MetalTitle: View {
    var text = BrandFont.name

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if size.width > 1, size.height > 1 {
                let relief = LetterRelief.make(text, size: size)
                MetalTime { time in
                    Rectangle()
                        .fill(.white)
                        .colorEffect(Self.shader(relief, size: size, time: time, light: scheme == .light))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    static func prepare() async {
        let size = CGSize(width: 300, height: 74)
        try? await shader(LetterRelief.make(BrandFont.name, size: size), size: size, time: 0, light: false).compile(as: .colorEffect)
    }

    private static func shader(_ relief: LetterRelief, size: CGSize, time: Double, light: Bool) -> Shader {
        ShaderLibrary.metalTitle(
            .float2(size), .float(time * 0.8), .float(light ? 1 : 0),
            .float2(Double(relief.width), Double(relief.height)), .data(relief.data)
        )
    }
}

struct LetterRelief {
    let width: Int
    let height: Int
    let data: Data

    private static var cache: [String: LetterRelief] = [:]

    static func make(_ text: String, size: CGSize) -> LetterRelief {
        let key = "\(text) \(Int(size.width)) \(Int(size.height))"
        if let ready = cache[key] { return ready }
        let relief = build(text, size: size)
        cache[key] = relief
        return relief
    }

    private static func build(_ text: String, size: CGSize) -> LetterRelief {
        let scale = min(2, 900 / size.width)
        let width = max(8, Int(size.width * scale)), height = max(8, Int(size.height * scale))
        let sheet = CGSize(width: width, height: height)
        let weight = 0.07
        func attributed(_ points: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: BrandFont.uiFont(size: points, weight: .semibold) ?? .systemFont(ofSize: points, weight: .black),
                .foregroundColor: UIColor.white,
                .strokeColor: UIColor.white,
                .strokeWidth: -weight * 100,
                .kern: points * 0.03,
            ])
        }
        let probe = attributed(100).size().width
        let points = min(sheet.height * 0.72, 100 * sheet.width * 0.94 / probe)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(size: sheet, format: format).image { _ in
            let word = attributed(points)
            let bounds = word.size()
            word.draw(at: CGPoint(x: (sheet.width - bounds.width) / 2, y: (sheet.height - bounds.height) / 2))
        }
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            if let image = picture.cgImage { context?.draw(image, in: CGRect(origin: .zero, size: sheet)) }
        }
        let field = field(pixels, width: width, height: height, points: points, weight: weight)
        return LetterRelief(width: width, height: height, data: field.withUnsafeBytes { Data($0) })
    }

    private static func field(_ pixels: [UInt8], width: Int, height: Int, points: Double, weight: Double) -> [Float16] {
        let count = width * height
        var inside = [Float](repeating: 0, count: count)
        var outside = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let alpha = Float(pixels[index]) / 255
            inside[index] = alpha >= 1 ? 1e9 : max(0, alpha - 0.5) * max(0, alpha - 0.5)
            outside[index] = alpha <= 0 ? 1e9 : max(0, 0.5 - alpha) * max(0, 0.5 - alpha)
        }
        distances(&inside, width: width, height: height)
        distances(&outside, width: width, height: height)
        let unit = Float(height) * 0.5
        let radius = Float(points * (0.088 + weight * 0.5))
        let top = (radius / unit) * (radius / unit) * 1.25
        var values = [Float](repeating: 0, count: count)
        for index in 0..<count {
            if inside[index] > outside[index] {
                let x = min(1, inside[index].squareRoot() / radius)
                values[index] = top * (1 - (1 - x) * (1 - x))
            } else {
                values[index] = -min(1, outside[index].squareRoot() / unit * 2 * (radius / unit))
            }
        }
        let reach = max(1, Int((points * 0.0125).rounded()))
        for _ in 0..<3 { blur(&values, width: width, height: height, reach: reach) }
        return values.map { Float16($0) }
    }

    private static func distances(_ field: inout [Float], width: Int, height: Int) {
        let longest = max(width, height)
        var line = [Float](repeating: 0, count: longest)
        var result = line
        var places = [Int](repeating: 0, count: longest)
        var edges = [Float](repeating: 0, count: longest + 1)
        func pass(_ count: Int) {
            var k = 0
            places[0] = 0
            edges[0] = -1e20
            edges[1] = 1e20
            for index in 1..<count {
                var cross: Float = 0
                while true {
                    let place = places[k]
                    cross = (line[index] + Float(index * index) - line[place] - Float(place * place)) / Float(2 * index - 2 * place)
                    if cross <= edges[k], k > 0 { k -= 1 } else { break }
                }
                k += 1
                places[k] = index
                edges[k] = cross
                edges[k + 1] = 1e20
            }
            k = 0
            for index in 0..<count {
                while edges[k + 1] < Float(index) { k += 1 }
                let gap = Float(index - places[k])
                result[index] = gap * gap + line[places[k]]
            }
        }
        for x in 0..<width {
            for y in 0..<height { line[y] = field[y * width + x] }
            pass(height)
            for y in 0..<height { field[y * width + x] = result[y] }
        }
        for y in 0..<height {
            for x in 0..<width { line[x] = field[y * width + x] }
            pass(width)
            for x in 0..<width { field[y * width + x] = result[x] }
        }
    }

    private static func blur(_ values: inout [Float], width: Int, height: Int, reach: Int) {
        let share = 1 / Float(2 * reach + 1)
        var copy = values
        for y in 0..<height {
            let row = y * width
            var sum: Float = 0
            for x in -reach...reach { sum += values[row + min(width - 1, max(0, x))] }
            for x in 0..<width {
                copy[row + x] = sum * share
                sum += values[row + min(width - 1, x + reach + 1)] - values[row + max(0, x - reach)]
            }
        }
        for x in 0..<width {
            var sum: Float = 0
            for y in -reach...reach { sum += copy[min(height - 1, max(0, y)) * width + x] }
            for y in 0..<height {
                values[y * width + x] = sum * share
                sum += copy[min(height - 1, y + reach + 1) * width + x] - copy[max(0, y - reach) * width + x]
            }
        }
    }
}
