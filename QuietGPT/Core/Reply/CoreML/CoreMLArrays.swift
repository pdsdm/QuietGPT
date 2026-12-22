import Accelerate
import CoreML
import CoreVideo
import Foundation

nonisolated enum CoreMLArrays {
    static func plain(_ shape: [Int]) throws -> MLMultiArray {
        try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .float16)
    }

    static func surface(heads: Int, rows: Int, width: Int) throws -> MLMultiArray {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        let status = CVPixelBufferCreate(nil, width, heads * rows, kCVPixelFormatType_OneComponent16Half, attributes, &buffer)
        guard status == kCVReturnSuccess, let buffer else { throw TextEngineError.failed }
        let array = MLMultiArray(pixelBuffer: buffer, shape: [1, heads, rows, width].map { NSNumber(value: $0) })
        clear(array)
        return array
    }

    static func clear(_ array: MLMultiArray) {
        array.withUnsafeMutableBytes { raw, _ in
            _ = memset(raw.baseAddress!, 0, raw.count)
        }
    }

    static func write(_ values: [Float16], into array: MLMultiArray) {
        let width = array.shape[array.shape.count - 1].intValue
        let rows = values.count / width
        array.withUnsafeMutableBufferPointer(ofType: Float16.self) { target, strides in
            let stride = strides[strides.count - 2]
            let column = strides[strides.count - 1]
            values.withUnsafeBufferPointer { source in
                for r in 0..<rows {
                    copy(source.baseAddress! + r * width, 1, to: target.baseAddress! + r * stride, column, count: width)
                }
            }
        }
    }

    static func copyRows(_ source: MLMultiArray, into target: MLMultiArray, rows: Int) {
        copyRows(source, into: target, pairs: (0..<rows).map { ($0, $0) })
    }

    static func copyRows(_ source: MLMultiArray, into target: MLMultiArray, pairs: [(from: Int, to: Int)]) {
        let heads = source.shape[1].intValue
        let width = source.shape[3].intValue
        source.withUnsafeBufferPointer(ofType: Float16.self) { from in
            let s = source.strides.map(\.intValue)
            target.withUnsafeMutableBufferPointer(ofType: Float16.self) { to, t in
                for h in 0..<heads {
                    for pair in pairs {
                        copy(from.baseAddress! + h * s[1] + pair.from * s[2], s[3], to: to.baseAddress! + h * t[1] + pair.to * t[2], t[3], count: width)
                    }
                }
            }
        }
    }

    static func copyColumns(_ source: MLMultiArray, into target: MLMultiArray, columns: [Int]) {
        let channels = target.shape[1].intValue
        let s = source.strides.map(\.intValue)
        source.withUnsafeBufferPointer(ofType: Float16.self) { from in
            target.withUnsafeMutableBufferPointer(ofType: Float16.self) { to, t in
                for channel in 0..<channels {
                    let a = channel * s[1]
                    let b = channel * t[1]
                    for (index, column) in columns.enumerated() {
                        to[b + index * t[2]] = from[a + column * s[2]]
                    }
                }
            }
        }
    }

    static func readRow(_ array: MLMultiArray, row: Int, into target: UnsafeMutablePointer<Float16>) {
        let s = array.strides.map(\.intValue)
        let width = array.shape[2].intValue
        array.withUnsafeBufferPointer(ofType: Float16.self) { source in
            copy(source.baseAddress! + row * s[1], s[2], to: target, 1, count: width)
        }
    }

    static func floats(_ array: MLMultiArray, row: Int, into target: UnsafeMutablePointer<Float>) {
        let s = array.strides.map(\.intValue)
        let width = array.shape[2].intValue
        array.withUnsafeBufferPointer(ofType: Float16.self) { source in
            let base = source.baseAddress! + row * s[1]
            if s[2] == 1 {
                var input = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: base), height: 1, width: vImagePixelCount(width), rowBytes: width * 2)
                var output = vImage_Buffer(data: target, height: 1, width: vImagePixelCount(width), rowBytes: width * 4)
                vImageConvert_Planar16FtoPlanarF(&input, &output, 0)
            } else {
                for i in 0..<width {
                    target[i] = Float(base[i * s[2]])
                }
            }
        }
    }

    static func write(_ values: UnsafePointer<Float>, row: Int, into array: MLMultiArray) {
        let width = array.shape[2].intValue
        array.withUnsafeMutableBufferPointer(ofType: Float16.self) { target, strides in
            let base = target.baseAddress! + row * strides[1]
            if strides[2] == 1 {
                var input = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: values), height: 1, width: vImagePixelCount(width), rowBytes: width * 4)
                var output = vImage_Buffer(data: base, height: 1, width: vImagePixelCount(width), rowBytes: width * 2)
                vImageConvert_PlanarFtoPlanar16F(&input, &output, 0)
            } else {
                for i in 0..<width {
                    base[i * strides[2]] = Float16(values[i])
                }
            }
        }
    }

    private static func copy(_ source: UnsafePointer<Float16>, _ step: Int, to target: UnsafeMutablePointer<Float16>, _ targetStep: Int, count: Int) {
        if step == 1, targetStep == 1 {
            target.update(from: source, count: count)
        } else {
            for i in 0..<count {
                target[i * targetStep] = source[i * step]
            }
        }
    }
}

nonisolated final class QuantizedTable {
    private let data: Data
    private let scales: [Float]
    let width: Int

    init(file: URL, scale: URL, rows: Int, width: Int) throws {
        data = try Data(contentsOf: file, options: .alwaysMapped)
        scales = try Data(contentsOf: scale).withUnsafeBytes { $0.bindMemory(to: Float16.self).map(Float.init) }
        self.width = width
        guard data.count == rows * width, scales.count == rows else { throw TextEngineError.notReady }
    }

    func read(_ row: Int32, into target: UnsafeMutablePointer<Float>) {
        data.withUnsafeBytes { raw in
            let table = raw.bindMemory(to: Int8.self).baseAddress!
            var scale = scales[Int(row)]
            vDSP_vflt8(table + Int(row) * width, 1, target, 1, vDSP_Length(width))
            vDSP_vsmul(target, 1, &scale, target, 1, vDSP_Length(width))
        }
    }
}
