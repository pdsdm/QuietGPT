import Accelerate
import CoreML
import Foundation
import llama
import os

nonisolated final class CoreMLCore: @unchecked Sendable {
    private struct Part {
        let chunk: CoreMLBundle.Chunk
        let model: MLModel
        let attention: [Int]
        let conv: [Int]
        let kinds: [String]
    }

    private struct Snapshot {
        let tokens: [Int32]
        let arrays: [String: Data]
        let draft: CoreMLDrafter.Memory?
    }

    private struct Inputs {
        let hidden: MLMultiArray
        let gather: MLMultiArray
        var cos: [String: MLMultiArray] = [:]
        var sin: [String: MLMultiArray] = [:]
        var mask: [String: MLMultiArray] = [:]
    }

    private struct Pass {
        let hidden: MLMultiArray
        let outputs: [MLFeatureProvider]
    }

    private struct Logits {
        let parts: [(array: MLMultiArray, start: Int)]
    }

    private static let backend: Void = llama_backend_init()
    private static let logger = Logger(subsystem: "QuietGPT", category: "coreml")

    let queue = DispatchQueue(label: "QuietGPT.coreml", qos: .userInitiated)
    private let warmQueue = DispatchQueue(label: "QuietGPT.coreml.warm", qos: .utility)
    static let reserve = 768
    static let keptSnapshots = 4
    let folder: URL
    private let compiledFolder: URL
    private let units: MLComputeUnits

    private(set) var bundle: CoreMLBundle?
    private var parts: [Part] = []
    private var heads: [(model: MLModel, start: Int, end: Int)] = []
    private var keys: [Int: MLMultiArray] = [:]
    private var values: [Int: MLMultiArray] = [:]
    private var convs: [Int: MLMultiArray] = [:]
    private var inverse: [String: [Float]] = [:]
    private var inputs: Inputs?
    private var headInput: MLMultiArray?
    private var embedding: QuantizedTable?
    private var drafter: CoreMLDrafter?
    var draftNodes = 31
    private var vocabModel: OpaquePointer?
    private var vocab: OpaquePointer?
    private var logits: [Float] = []

    private(set) var pos = 0
    private(set) var size = 0
    private(set) var predictSeconds = 0.0
    private(set) var draftSeconds = 0.0
    private(set) var headSeconds = 0.0
    private var cached: [Int32] = []
    private var cachedConversation: UUID?
    private var cachedTurns = -1
    private var cachedPrefix: String?
    private var snapshots: [Snapshot] = []

    init(folder: URL, compiledFolder: URL, units: MLComputeUnits = .cpuAndNeuralEngine) {
        self.folder = folder
        self.compiledFolder = compiledFolder
        self.units = units
    }

    deinit {
        unload()
    }

    var isLoaded: Bool {
        bundle != nil
    }

    var context: Int {
        bundle == nil ? 0 : size
    }

    var sizes: [Int] {
        bundle?.sizes ?? []
    }

    func unload() {
        parts = []
        heads = []
        keys = [:]
        values = [:]
        convs = [:]
        inputs = nil
        headInput = nil
        embedding = nil
        drafter = nil
        if let vocabModel { llama_model_free(vocabModel) }
        vocabModel = nil
        vocab = nil
        bundle = nil
        snapshots = []
        pos = 0
        size = 0
        forgetAll()
    }

    func forget(_ conversationID: UUID) {
        guard cachedConversation == conversationID else { return }
        forgetAll()
    }

    func forgetAll() {
        cached = []
        cachedConversation = nil
        cachedTurns = -1
        cachedPrefix = nil
    }

    func load() throws {
        guard bundle == nil else { return }
        _ = Self.backend
        let bundle = try CoreMLBundle.load(from: folder)
        precondition(bundle.ring, "Core ML bundle without a ring buffer")
        try FileManager.default.createDirectory(at: compiledFolder, withIntermediateDirectories: true)
        var store = compiledFolder.deletingLastPathComponent()
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? store.setResourceValues(values)
        size = bundle.sizes[0]
        try loadParts(bundle)
        heads = try bundle.head.chunks.map { (try model(CoreMLBundle.Graph(file: $0.file, function: nil)), $0.start, $0.end) }
        let spec = bundle.spec
        for (kind, rope) in spec.rope {
            inverse[kind] = CoreMLMath.inverseFrequencies(theta: rope.theta, partial: rope.partial, headDim: spec.headDim)
        }
        try makeCaches(bundle, keeping: 0)
        headInput = try CoreMLArrays.plain([1, bundle.shapes.step, spec.hiddenSize])
        embedding = try QuantizedTable(file: folder.appending(path: bundle.embedding.file), scale: folder.appending(path: bundle.embedding.scale), rows: bundle.embedding.vocab, width: bundle.embedding.hidden)
        logits = [Float](repeating: 0, count: bundle.head.vocab)
        if let draft = bundle.draft {
            drafter = try CoreMLDrafter(spec: draft, model: model(CoreMLBundle.Graph(file: draft.file, function: nil)), bundle: bundle, folder: folder)
        }

        var params = llama_model_default_params()
        params.vocab_only = true
        guard let vocabModel = llama_model_load_from_file(folder.appending(path: "tokenizer.gguf").path, params) else {
            throw TextEngineError.notReady
        }
        self.vocabModel = vocabModel
        vocab = llama_model_get_vocab(vocabModel)
        self.bundle = bundle
        try reset()
    }

    private func loadParts(_ bundle: CoreMLBundle) throws {
        parts = try bundle.chunks.map { chunk in
            guard let graph = bundle.graph(chunk, size: size) else { throw TextEngineError.notReady }
            return Part(
                chunk: chunk,
                model: try model(graph),
                attention: bundle.attentionLayers(chunk),
                conv: bundle.convLayers(chunk),
                kinds: bundle.attentionKinds(chunk)
            )
        }
    }

    private func makeCaches(_ bundle: CoreMLBundle, keeping rows: Int) throws {
        let spec = bundle.spec
        var newKeys: [Int: MLMultiArray] = [:]
        var newValues: [Int: MLMultiArray] = [:]
        for layer in 0..<spec.layerTypes.count {
            if bundle.isAttention(layer) {
                let length = bundle.cacheLength(bundle.kind(layer), size: size)
                let k = try CoreMLArrays.surface(heads: spec.numKvHeads, rows: length, width: spec.headDim)
                let v = try CoreMLArrays.surface(heads: spec.numKvHeads, rows: length, width: spec.headDim)
                if let oldK = keys[layer], let oldV = values[layer] {
                    let oldLength = oldK.shape[2].intValue
                    let count = oldLength == length ? length : min(rows, length, oldLength)
                    CoreMLArrays.copyRows(oldK, into: k, rows: count)
                    CoreMLArrays.copyRows(oldV, into: v, rows: count)
                }
                newKeys[layer] = k
                newValues[layer] = v
            } else if convs[layer] == nil {
                convs[layer] = try CoreMLArrays.plain([1, spec.hiddenSize, spec.convKernel - 1])
            }
        }
        keys = newKeys
        values = newValues
        let step = bundle.shapes.step
        var set = Inputs(hidden: try CoreMLArrays.plain([1, step, spec.hiddenSize]), gather: try CoreMLArrays.plain([1, spec.convKernel - 1 + step, spec.convKernel * step]))
        for kind in CoreMLBundle.attentionKinds where spec.rope[kind] != nil {
            set.cos[kind] = try CoreMLArrays.plain([1, step, spec.headDim])
            set.sin[kind] = try CoreMLArrays.plain([1, step, spec.headDim])
            set.mask[kind] = try CoreMLArrays.plain([1, 1, step, bundle.cacheLength(kind, size: size) + step])
        }
        inputs = set
    }

    func resize(to newSize: Int) throws {
        guard let bundle, newSize != size, bundle.sizes.contains(newSize), pos <= newSize else { return }
        let started = Date()
        let old = size
        parts = []
        size = newSize
        do {
            try makeCaches(bundle, keeping: pos)
            try loadParts(bundle)
        } catch {
            unload()
            throw error
        }
        let seconds = Date().timeIntervalSince(started)
        Self.logger.notice("Context \(old) to \(newSize) at \(self.pos) tokens in \(seconds, format: .fixed(precision: 2), privacy: .public) s")
    }

    func target(for need: Int) -> Int? {
        sizes.first { need <= $0 }
    }

    func adapt() {
        guard isLoaded, sizes.count > 1 else { return }
        let used = cachedConversation == nil ? 0 : pos
        let need = used + Self.reserve
        var next = size
        if need > size {
            next = target(for: need) ?? sizes[sizes.count - 1]
        } else if let smaller = sizes.first(where: { need <= $0 - 256 }), smaller < size {
            next = smaller
        }
        guard next != size else { return }
        if used == 0 {
            pos = 0
        }
        do {
            try resize(to: next)
        } catch {
            Self.logger.error("Context change failed: \(String(describing: error), privacy: .public)")
        }
    }

    func prewarm() {
        guard let bundle, bundle.sizes.count > 1 else { return }
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let system = ProcessInfo.processInfo.operatingSystemVersionString.filter { $0.isNumber || $0 == "." }
        let install = Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent
        let marker = compiledFolder.appending(path: "warm-\(build)-\(system)-\(install)")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        let graphs = bundle.sizes.dropFirst().flatMap { size in
            bundle.chunks.compactMap { bundle.graph($0, size: size) }
        }
        warmQueue.async { [self] in
            let started = Date()
            for graph in graphs {
                do {
                    try autoreleasepool { _ = try model(graph) }
                } catch {
                    Self.logger.error("Warm failed for \(graph.function ?? "main", privacy: .public): \(String(describing: error), privacy: .public)")
                    return
                }
            }
            FileManager.default.createFile(atPath: marker.path, contents: nil)
            let seconds = Date().timeIntervalSince(started)
            Self.logger.notice("Larger contexts warmed in \(seconds, format: .fixed(precision: 1), privacy: .public) s")
        }
    }

    func reset() throws {
        pos = 0
        for array in Array(keys.values) + Array(values.values) + Array(convs.values) {
            CoreMLArrays.clear(array)
        }
        drafter?.reset()
    }

    func tokenize(_ text: String) throws -> [Int32] {
        guard let vocab else { throw TextEngineError.notReady }
        return LlamaVocab.tokenize(text, vocab: vocab)
    }

    func piece(_ token: Int32) -> [UInt8] {
        guard let vocab else { return [] }
        return LlamaVocab.piece(token, vocab: vocab)
    }

    func isEnd(_ token: Int32) -> Bool {
        if bundle?.spec.eosTokenIds.contains(token) == true { return true }
        guard let vocab else { return false }
        return llama_vocab_is_eog(vocab, token)
    }

    func feed(_ ids: [Int32], isCancelled: () -> Bool = { false }) throws -> [Float] {
        guard let last = try advance(ids, isCancelled: isCancelled) else { throw TextEngineError.failed }
        return try autoreleasepool {
            try read(head(last.hidden), row: last.row)
            return logits
        }
    }

    func step(_ token: Int32) throws -> [Float] {
        try feed([token])
    }

    func warm(prefix text: String) throws {
        try load()
        let prefix = Array(try tokenize(text).dropLast(2))
        guard !prefix.isEmpty, !snapshots.contains(where: { $0.tokens == prefix }) else { return }
        forgetAll()
        let reused = try restoreLongest(for: prefix)
        _ = try advance(Array(prefix[reused...]))
        save(prefix)
    }

    private func save(_ tokens: [Int32]) {
        guard pos == tokens.count else { return }
        snapshots.removeAll { $0.tokens == tokens }
        snapshots.append(Snapshot(tokens: tokens, arrays: cacheArrays().mapValues(save), draft: drafter?.memory))
        if snapshots.count > Self.keptSnapshots { snapshots.removeFirst() }
    }

    private func restoreLongest(for ids: [Int32]) throws -> Int {
        try reset()
        let found = snapshots.indices.filter { snapshots[$0].tokens.count <= size && ids.starts(with: snapshots[$0].tokens) }.max { snapshots[$0].tokens.count < snapshots[$1].tokens.count }
        guard let found else { return 0 }
        let snapshot = snapshots.remove(at: found)
        snapshots.append(snapshot)
        guard restore(snapshot) else {
            snapshots.removeLast()
            try reset()
            return 0
        }
        return snapshot.tokens.count
    }

    private func usedRows(_ array: MLMultiArray) -> Int? {
        let shape = array.shape.map(\.intValue)
        guard shape.count == 4, shape[2] == context, array.strides.last?.intValue == 1 else { return nil }
        return min(pos, shape[2])
    }

    private func save(_ array: MLMultiArray) -> Data {
        guard let rows = usedRows(array) else {
            return array.withUnsafeMutableBytes { raw, _ in Data(raw) }
        }
        let heads = array.shape[1].intValue
        let width = array.shape[3].intValue
        var data = Data(count: heads * rows * width * 2)
        array.withUnsafeMutableBufferPointer(ofType: Float16.self) { source, strides in
            data.withUnsafeMutableBytes { raw in
                let target = raw.bindMemory(to: Float16.self).baseAddress!
                for h in 0..<heads {
                    for r in 0..<rows {
                        (target + (h * rows + r) * width).update(from: source.baseAddress! + h * strides[1] + r * strides[2], count: width)
                    }
                }
            }
        }
        return data
    }

    func begin(prefix text: String, ids: [Int32], isCancelled: () -> Bool = { false }) throws -> Int {
        let prefix = try tokenize(text)
        let isPrefix = prefix.count < ids.count && ids.starts(with: prefix)
        let reused = try restoreLongest(for: isPrefix ? prefix : ids)
        guard isPrefix, reused < prefix.count else {
            guard reused == ids.count else { return reused }
            try reset()
            return 0
        }
        _ = try advance(Array(prefix[reused...]), isCancelled: isCancelled)
        save(prefix)
        return prefix.count
    }

    private func restore(_ snapshot: Snapshot) -> Bool {
        pos = snapshot.tokens.count
        if let draft = snapshot.draft { drafter?.restore(draft) }
        for (name, array) in cacheArrays() {
            guard let data = snapshot.arrays[name] else { return false }
            if let rows = usedRows(array) {
                let heads = array.shape[1].intValue
                let width = array.shape[3].intValue
                guard data.count == heads * rows * width * 2 else { return false }
                array.withUnsafeMutableBufferPointer(ofType: Float16.self) { target, strides in
                    data.withUnsafeBytes { raw in
                        let source = raw.bindMemory(to: Float16.self).baseAddress!
                        for h in 0..<heads {
                            for r in 0..<rows {
                                (target.baseAddress! + h * strides[1] + r * strides[2]).update(from: source + (h * rows + r) * width, count: width)
                            }
                        }
                    }
                }
            } else {
                array.withUnsafeMutableBytes { raw, _ in
                    data.withUnsafeBytes { source in
                        raw.copyMemory(from: UnsafeRawBufferPointer(rebasing: source.prefix(raw.count)))
                    }
                }
            }
        }
        return true
    }

    private func cacheArrays() -> [String: MLMultiArray] {
        var arrays: [String: MLMultiArray] = [:]
        for (layer, array) in keys { arrays["k\(layer)"] = array }
        for (layer, array) in values { arrays["v\(layer)"] = array }
        for (layer, array) in convs { arrays["c\(layer)"] = array }
        return arrays
    }

    private func advance(_ ids: [Int32], isCancelled: () -> Bool = { false }) throws -> (hidden: MLMultiArray, row: Int)? {
        guard let bundle else { throw TextEngineError.notReady }
        guard pos + ids.count <= size else { throw TextEngineError.tooLong }
        let width = bundle.shapes.step
        var last: (hidden: MLMultiArray, row: Int)?
        for start in stride(from: 0, to: ids.count, by: width) {
            if isCancelled() { throw CancellationError() }
            let block = Array(ids[start..<min(start + width, ids.count)])
            last = try autoreleasepool {
                let pass = try forward(DraftTree(chain: block))
                try commit(pass, rows: Array(block.indices))
                return (pass.hidden, block.count - 1)
            }
        }
        return last
    }

    private func forward(_ tree: DraftTree) throws -> Pass {
        guard let bundle, let inputs, let embedding else { throw TextEngineError.failed }
        let width = bundle.shapes.step
        guard tree.count <= width else { throw TextEngineError.failed }
        fill(inputs, tree: tree, bundle: bundle, embedding: embedding)
        var hidden = inputs.hidden
        var outputs: [MLFeatureProvider] = []
        for part in parts {
            var features: [String: MLFeatureValue] = ["hidden": MLFeatureValue(multiArray: hidden), "gather": MLFeatureValue(multiArray: inputs.gather)]
            for kind in part.kinds {
                features["cos_\(kind)"] = MLFeatureValue(multiArray: inputs.cos[kind]!)
                features["sin_\(kind)"] = MLFeatureValue(multiArray: inputs.sin[kind]!)
                features["mask_\(kind)"] = MLFeatureValue(multiArray: inputs.mask[kind]!)
            }
            for layer in part.attention {
                features["k_\(layer)"] = MLFeatureValue(multiArray: keys[layer]!)
                features["v_\(layer)"] = MLFeatureValue(multiArray: values[layer]!)
            }
            for layer in part.conv {
                features["conv_\(layer)"] = MLFeatureValue(multiArray: convs[layer]!)
            }
            let provider = try MLDictionaryFeatureProvider(dictionary: features)
            let out = try timed(\.predictSeconds) { try part.model.prediction(from: provider) }
            guard let next = out.featureValue(for: "hidden_out")?.multiArrayValue else { throw TextEngineError.failed }
            outputs.append(out)
            hidden = next
        }
        return Pass(hidden: hidden, outputs: outputs)
    }

    private func timed(_ total: ReferenceWritableKeyPath<CoreMLCore, Double>, _ work: () throws -> MLFeatureProvider) throws -> MLFeatureProvider {
        let started = DispatchTime.now().uptimeNanoseconds
        defer { self[keyPath: total] += Double(DispatchTime.now().uptimeNanoseconds - started) / 1e9 }
        return try work()
    }

    private func fill(_ set: Inputs, tree: DraftTree, bundle: CoreMLBundle, embedding: QuantizedTable) {
        let width = bundle.shapes.step
        var row = [Float](repeating: 0, count: embedding.width)
        for index in 0..<width {
            if index < tree.count {
                embedding.read(tree.tokens[index], into: &row)
            } else if index == tree.count {
                row = [Float](repeating: 0, count: embedding.width)
            }
            CoreMLArrays.write(row, row: index, into: set.hidden)
        }
        CoreMLArrays.write(CoreMLMath.gather(tree: tree, rows: width, kernel: bundle.spec.convKernel), into: set.gather)
        let positions = (0..<width).map { pos + ($0 < tree.count ? tree.depths[$0] : 0) }
        for (kind, inverse) in inverse {
            guard let cosArray = set.cos[kind], let sinArray = set.sin[kind], let maskArray = set.mask[kind] else { continue }
            let (cosines, sines) = CoreMLMath.rope(inverse: inverse, positions: positions)
            CoreMLArrays.write(cosines, into: cosArray)
            CoreMLArrays.write(sines, into: sinArray)
            let mask = CoreMLMath.mask(
                sliding: kind == CoreMLBundle.slidingAttention,
                length: bundle.cacheLength(kind, size: size),
                rows: width,
                pos: pos,
                window: bundle.spec.slidingWindow,
                tree: tree
            )
            CoreMLArrays.write(mask, into: maskArray)
        }
    }

    private func commit(_ pass: Pass, rows: [Int]) throws {
        guard let bundle else { throw TextEngineError.notReady }
        let state = bundle.spec.convKernel - 1
        let columns = Array((Array(0..<state) + rows.map { state + $0 }).suffix(state))
        var taps: [Int: MLMultiArray] = [:]
        for (part, out) in zip(parts, pass.outputs) {
            for layer in part.attention {
                guard let k = out.featureValue(for: "k_\(layer)_out")?.multiArrayValue, let v = out.featureValue(for: "v_\(layer)_out")?.multiArrayValue else { throw TextEngineError.failed }
                let length = bundle.cacheLength(bundle.kind(layer), size: size)
                let pairs = rows.enumerated().map { (from: $0.element, to: CoreMLMath.cacheRow(position: pos + $0.offset, length: length)) }
                CoreMLArrays.copyRows(k, into: keys[layer]!, pairs: pairs)
                CoreMLArrays.copyRows(v, into: values[layer]!, pairs: pairs)
            }
            for layer in part.conv {
                guard let window = out.featureValue(for: "conv_\(layer)_window")?.multiArrayValue else { throw TextEngineError.failed }
                CoreMLArrays.copyColumns(window, into: convs[layer]!, columns: columns)
            }
            for layer in part.chunk.layers where bundle.draft?.taps.contains(layer) == true {
                taps[layer] = out.featureValue(for: "tap_\(layer)")?.multiArrayValue
            }
        }
        drafter?.remember(taps, rows: rows, from: pos)
        pos += rows.count
    }

    private func head(_ hidden: MLMultiArray) throws -> Logits {
        let provider = try MLDictionaryFeatureProvider(dictionary: ["hidden": MLFeatureValue(multiArray: hidden)])
        return Logits(parts: try heads.map { part in
            let result = try timed(\.headSeconds) { try part.model.prediction(from: provider) }
            guard let out = result.featureValue(for: "logits")?.multiArrayValue else { throw TextEngineError.failed }
            return (out, part.start)
        })
    }

    private func read(_ result: Logits, row: Int) {
        logits.withUnsafeMutableBufferPointer { target in
            for part in result.parts {
                CoreMLArrays.floats(part.array, row: row, into: target.baseAddress! + part.start)
            }
        }
    }

    private func draft(from anchor: Int32, sampler: CoreMLSampler, recent: ArraySlice<Int32>, room: Int) throws -> DraftTree {
        let nodes = min(draftNodes, (bundle?.shapes.step ?? 1) - 1)
        guard let drafter, let embedding, let headInput, let bundle, nodes > 0, room > 1 else { return DraftTree(root: anchor) }
        let output = try drafter.run(anchor: anchor, at: pos, embedding: embedding) { try timed(\.draftSeconds, $0) }
        var scales: [Float] = []
        var row = [Float](repeating: 0, count: bundle.spec.hiddenSize)
        for index in 0...drafter.depth {
            CoreMLArrays.floats(output, row: index, into: &row)
            var size: Float = 0
            vDSP_rmsqv(row, 1, &size, vDSP_Length(row.count))
            size = max(size, 1e-6)
            vDSP_vsdiv(row, 1, &size, &row, 1, vDSP_Length(row.count))
            CoreMLArrays.write(row, row: index, into: headInput)
            scales.append(size)
        }
        let result = try head(headInput)
        return drafter.tree(root: anchor, nodes: nodes) { depth in
            read(result, row: depth)
            var scale = scales[depth]
            vDSP_vsmul(logits, 1, &scale, &logits, 1, vDSP_Length(logits.count))
            return logits.withUnsafeMutableBufferPointer { values in
                sampler.penalize(values, recent: recent)
                return CoreMLSampler.top(UnsafeBufferPointer(values), count: CoreMLDrafter.choices)
            }
        }
    }

    private func model(_ graph: CoreMLBundle.Graph) throws -> MLModel {
        let package = folder.appending(path: graph.file)
        let compiled = compiledFolder.appending(path: package.deletingPathExtension().lastPathComponent + ".mlmodelc")
        if !FileManager.default.fileExists(atPath: compiled.path) {
            let temporary = try Self.compile(package)
            try? FileManager.default.removeItem(at: compiled)
            try FileManager.default.moveItem(at: temporary, to: compiled)
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        configuration.functionName = graph.function
        let loaded: MLModel
        do {
            loaded = try MLModel(contentsOf: compiled, configuration: configuration)
        } catch {
            guard !Self.lacksSpace(Self.freeSpace()) else { throw TextEngineError.noSpace }
            try? FileManager.default.removeItem(at: compiled)
            try FileManager.default.moveItem(at: try Self.compile(package), to: compiled)
            loaded = try MLModel(contentsOf: compiled, configuration: configuration)
        }
        let footprint = EngineMetrics.memory().0
        Self.logger.notice("Loaded \(graph.file, privacy: .public) \(graph.function ?? "main", privacy: .public): footprint \(footprint) MB")
        return loaded
    }

    static func lacksSpace(_ free: Int64?) -> Bool {
        free.map { $0 < 3_000_000_000 } ?? false
    }

    private static func freeSpace() -> Int64? {
        (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    private static func compile(_ package: URL) throws -> URL {
        let semaphore = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<URL, Error> = .failure(TextEngineError.notReady)
        Task.detached {
            do {
                result = .success(try await MLModel.compileModel(at: package))
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return try result.get()
    }

    func generate(
        conversation: UUID,
        turns: Int,
        prefix: String,
        full: (Int) -> String,
        next: String,
        maxTokens: Int,
        thinkBudget: Int = 0,
        contextLimit: Int = .max,
        sampler: inout CoreMLSampler,
        isCancelled: () -> Bool,
        yield: (String) -> Void
    ) throws -> EngineMetrics {
        var metrics = EngineMetrics()
        predictSeconds = 0
        draftSeconds = 0
        headSeconds = 0
        if !isLoaded {
            let started = Date()
            try load()
            metrics.loadSeconds = Date().timeIntervalSince(started)
        }
        let room = { (size: Int) in min(maxTokens, size / 4) }
        var reuse = cachedConversation == conversation && cachedTurns == turns && cachedPrefix == prefix && !cached.isEmpty
        var tokens: [Int32] = []
        var fresh: [Int32] = []
        if reuse {
            let added = try tokenize(next)
            let total = cached.count + added.count
            if total + room(context) > context, let bigger = sizes.first(where: { total + room($0) <= $0 }), bigger <= contextLimit {
                try resize(to: bigger)
            }
            if total + room(context) <= context {
                fresh = added
                tokens = cached + added
                metrics.reusedTokens = cached.count
            } else {
                reuse = false
            }
        }
        let prefillStart = Date()
        if !reuse {
            forgetAll()
            tokens = try tokenize(full(0))
            let count = tokens.count
            if count + room(context) > context {
                let bigger = sizes.first(where: { count + room($0) <= $0 }) ?? sizes[sizes.count - 1]
                if bigger > contextLimit {
                    throw TextEngineError.tooLong
                }
                if bigger > context {
                    pos = 0
                    try resize(to: bigger)
                }
            }
            let dropped = try CoreMLMath.droppedTurns(turns: turns) { dropped in
                if dropped > 0 {
                    tokens = try tokenize(full(dropped))
                }
                return tokens.count + room(context) <= context
            }
            guard let dropped else {
                try reset()
                throw TextEngineError.tooLong
            }
            metrics.droppedTurns = dropped
            let reused = try begin(prefix: prefix, ids: tokens, isCancelled: isCancelled)
            fresh = Array(tokens[reused...])
            metrics.reusedTokens = reused
        }
        metrics.promptTokens = tokens.count
        cachedConversation = nil
        let limit = min(maxTokens, context - tokens.count)
        do {
            logits = try feed(fresh, isCancelled: isCancelled)
        } catch {
            forgetAll()
            try? reset()
            throw error
        }
        metrics.prefillSeconds = Date().timeIntervalSince(prefillStart)

        let closing = thinkBudget > 0 ? try tokenize("</think>") : []
        var generated: [Int32] = []
        var bytes: [UInt8] = []
        var thinkOpen = thinkBudget > 0
        var forced: [Int32] = []
        var ended = false
        func choose() -> Int32? {
            if forced.isEmpty, thinkOpen, generated.count >= thinkBudget {
                forced = closing
                thinkOpen = false
            }
            if !forced.isEmpty { return forced.removeFirst() }
            let token = logits.withUnsafeMutableBufferPointer { sampler.sample($0, recent: generated[...]) }
            return isEnd(token) ? nil : token
        }
        func accept(_ token: Int32) {
            tokens.append(token)
            generated.append(token)
            bytes += piece(token)
            if thinkOpen, String(decoding: bytes.suffix(24), as: UTF8.self).contains("</think>") {
                thinkOpen = false
            }
        }
        let decodeStart = Date()
        var upcoming = limit > 0 ? choose() : nil
        while let anchor = upcoming, !isCancelled() {
            accept(anchor)
            if metrics.firstTokenSeconds == nil {
                metrics.firstTokenSeconds = Date().timeIntervalSince(prefillStart)
            }
            guard pos < context else { break }
            do {
                try autoreleasepool {
                    let room = min(limit - generated.count, context - pos - 1)
                    let tree = try draft(from: anchor, sampler: sampler, recent: generated[...], room: room)
                    let pass = try forward(tree)
                    let result = try head(pass.hidden)
                    var node = 0
                    var path = [0]
                    upcoming = nil
                    while generated.count < limit, pos + path.count <= context {
                        read(result, row: node)
                        guard let token = choose() else {
                            ended = true
                            break
                        }
                        guard let child = tree.child(of: node, token: token), pos + path.count < context else {
                            upcoming = token
                            break
                        }
                        accept(token)
                        path.append(child)
                        node = child
                    }
                    try commit(pass, rows: path)
                    metrics.passes += 1
                }
            } catch {
                forgetAll()
                try? reset()
                throw error
            }
            if let text = String(validating: bytes, as: UTF8.self) {
                yield(text)
            }
            if ended { break }
        }
        metrics.generatedTokens = generated.count
        metrics.decodeSeconds = Date().timeIntervalSince(decodeStart)
        if pos == tokens.count {
            cached = tokens
            cachedConversation = conversation
            cachedTurns = turns + 2
            cachedPrefix = prefix
        }
        (metrics.footprintMB, metrics.peakMB) = EngineMetrics.memory()
        metrics.thermal = EngineMetrics.thermal()
        metrics.predictSeconds = predictSeconds
        metrics.headSeconds = headSeconds
        metrics.draftSeconds = draftSeconds
        metrics.context = context
        #if DEBUG
        let summary = metrics.summary
        EngineMetrics.log.withLock { $0.append(summary) }
        #endif
        return metrics
    }
}
