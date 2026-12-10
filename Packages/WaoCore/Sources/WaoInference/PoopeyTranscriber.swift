import Accelerate
import Foundation
import WaoCore

/// Paxa PoopeyASR-50M on ONNX Runtime, as Paxa's onnx_transcribe.py (Apache-2.0) runs it: log-mel features, the
/// whole-clip graph, and a CTC reading of each syllable's characters. Audio over 30 s is cut at its quietest point
/// 15 to 30 s into each piece, the longest the model was trained on.
///
/// The graph ships in the app and holds no weights: every tensor is read in place from Paxa's model.int8.safetensors,
/// downloaded beside config.json (tools/build_poopey_graph.py).
public final class PoopeyTranscriber: SpeechRecognizer, @unchecked Sendable {
    public static let graph = "paxa-poopeyasr-50m.int8"
    public static let weights = "model.int8.safetensors"
    static let maxPiece = 30 * MelFeaturizer.sampleRate
    static let minPiece = 15 * MelFeaturizer.sampleRate

    private struct Config: Decodable {
        let nch: Int
        let chars: [String]
    }

    private let session: Session
    private let chars: [String]
    private let features = PoopeyFeatures()
    private let lock = NSLock()
    private var lexicon: Lexicon

    public init(modelDirectory: URL, lexicon: Lexicon, threads: Int = 2) throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: modelDirectory.appendingPathComponent("config.json")))
        guard config.chars.count == config.nch + 1 else { throw ORTError(description: "config.json: \(config.chars.count) chars for \(config.nch) classes") }
        guard let url = Bundle.module.url(forResource: Self.graph, withExtension: "onnx") else {
            preconditionFailure("\(Self.graph).onnx missing from the WaoInference bundle; run tools/build_poopey_graph.py")
        }
        guard FileManager.default.fileExists(atPath: modelDirectory.appendingPathComponent(Self.weights).path) else {
            throw ORTError(description: "\(Self.weights) missing from \(modelDirectory.path)")
        }
        // Folds each int8 weight's dequantization into the graph once, at load, as Paxa's own runner does: on a Mac it
        // took ~120 MB less memory than dequantizing on every run, and ran faster.
        session = try Session(
            graph: Data(contentsOf: url), weights: modelDirectory, threads: threads,
            config: ["session.disable_quant_qdq": "1"])
        chars = config.chars
        self.lexicon = lexicon
    }

    public func use(_ lexicon: Lexicon) {
        lock.withLock { self.lexicon = lexicon }
    }

    /// The model has no language prompt and no beam: `language` and `decoding` change nothing.
    public func transcribe(_ audio: [Float], language: Language, decoding: Decoding = .beam) throws -> Transcription {
        let lexicon = lock.withLock { self.lexicon }
        var featureSeconds = 0.0, encoderSeconds = 0.0, decoderSeconds = 0.0
        var texts: [String] = [], tokens: [Int] = []
        let cuts = Self.cutPoints(audio)
        for (a, b) in zip(cuts, cuts.dropFirst()) {
            let clock = ContinuousClock()
            var t = clock.now
            func lap() -> Double {
                let now = clock.now
                defer { t = now }
                let d = now - t
                return Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18
            }
            let (rows, count) = features(audio[a..<b])
            featureSeconds += lap()
            guard count >= 2 else { continue }
            let out = try session.run(
                [("features", Tensor(floats: rows, shape: [Int64(count), Int64(PoopeyFeatures.melCount)]))],
                outputs: ["logits", "slots"])
            let logits = try out[0].elements(Float.self)
            let slots = try out[1].elements(Int64.self)
            encoderSeconds += lap()
            let (text, read) = self.read(logits: logits, slots: slots)
            if !text.isEmpty { texts.append(text.trimmingCharacters(in: .whitespaces)) }
            tokens += read
            decoderSeconds += lap()
        }
        return Transcription(
            text: lexicon.cleanup(texts.joined(separator: " ")), tokens: tokens,
            audioSeconds: Double(audio.count) / Double(MelFeaturizer.sampleRate),
            featureSeconds: featureSeconds, encoderSeconds: encoderSeconds, decoderSeconds: decoderSeconds)
    }

    /// Each place's best character, repeats merged and blanks (0) and unknowns (1) dropped, gathered per syllable.
    private func read(logits: [Float], slots: [Int64]) -> (String, [Int]) {
        let classes = chars.count
        var bySlot: [Int64: String] = [:]
        var tokens: [Int] = []
        var previous = 0
        for (place, slot) in slots.enumerated() {
            var best = 0
            let row = place * classes
            for k in 1..<classes where logits[row + k] > logits[row + best] { best = k }
            if best != previous && best > 1 {
                bySlot[slot, default: ""] += chars[best]
                tokens.append(best)
            }
            previous = best
        }
        return (bySlot.keys.sorted().map { bySlot[$0]! }.joined(), tokens)
    }

    /// Sample positions from 0 to `audio.count`, cutting it into pieces of at most 30 s, each at the quietest 0.1 s
    /// between 15 and 30 s into its piece.
    static func cutPoints(_ audio: [Float]) -> [Int] {
        let hop = MelFeaturizer.sampleRate / 10
        var cuts = [0]
        while audio.count - cuts.last! > maxPiece {
            let a = cuts.last! + minPiece
            let b = cuts.last! + maxPiece - hop
            let windows = (b - a) / hop
            var quietest = 0
            var lowest = Float.infinity
            for w in 0..<windows {
                var meanSquare: Float = 0
                audio.withUnsafeBufferPointer { vDSP_measqv($0.baseAddress! + a + w * hop, 1, &meanSquare, vDSP_Length(hop)) }
                if meanSquare < lowest { (lowest, quietest) = (meanSquare, w) }
            }
            cuts.append(a + quietest * hop + hop / 2)
        }
        return cuts + [audio.count]
    }
}

/// The model's features, as infer.py's Mel: 128 Slaney mels to 8 kHz of the power spectrum of 400-sample periodic
/// Hann frames every 160 samples, reflection-padded, log10, floored 8 below the clip's peak, then (x + 4) / 4.
struct PoopeyFeatures: Sendable {
    static let melCount = 128
    static let fftSize = 400
    static let hop = 160
    static let bins = fftSize / 2 + 1

    private let window: [Float]
    private let cosines: [Double]
    private let sines: [Double]
    private let filterbank: [Float]

    init() {
        let n = Self.fftSize
        window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
        var cosines = [Double](repeating: 0, count: n * Self.bins), sines = cosines
        for i in 0..<n {
            for k in 0..<Self.bins {
                let angle = 2 * Double.pi * Double((i * k) % n) / Double(n)
                cosines[i * Self.bins + k] = cos(angle)
                sines[i * Self.bins + k] = sin(angle)
            }
        }
        self.cosines = cosines
        self.sines = sines
        filterbank = Self.slaneyFilterbank()
    }

    /// Row-major `[count, 128]`, `count` = samples / 160.
    func callAsFunction(_ audio: ArraySlice<Float>) -> (rows: [Float], count: Int) {
        let count = audio.count / Self.hop
        guard count > 0 else { return ([], 0) }
        let seconds = max(100, (count + 99) / 100 * 100)
        var x = [Float](repeating: 0, count: max(audio.count, seconds * Self.hop))
        for (i, s) in audio.enumerated() { x[i] = s }
        let pad = Self.fftSize / 2
        var padded = [Float](repeating: 0, count: x.count + 2 * pad)
        for i in 0..<pad {
            padded[pad - 1 - i] = x[i + 1]
            padded[pad + x.count + i] = x[x.count - 2 - i]
        }
        for i in 0..<x.count { padded[pad + i] = x[i] }

        var frames = [Double](repeating: 0, count: count * Self.fftSize)
        for m in 0..<count {
            // Windowed in Float, then transformed in Double, as numpy does it.
            for i in 0..<Self.fftSize { frames[m * Self.fftSize + i] = Double(padded[m * Self.hop + i] * window[i]) }
        }
        var re = [Double](repeating: 0, count: count * Self.bins), im = re
        let (m, n, p) = (vDSP_Length(count), vDSP_Length(Self.bins), vDSP_Length(Self.fftSize))
        vDSP_mmulD(frames, 1, cosines, 1, &re, 1, m, n, p)
        vDSP_mmulD(frames, 1, sines, 1, &im, 1, m, n, p)
        let power = (0..<re.count).map { Float(re[$0] * re[$0] + im[$0] * im[$0]) }

        var mel = [Float](repeating: 0, count: count * Self.melCount)
        vDSP_mmul(power, 1, filterbank, 1, &mel, 1, m, vDSP_Length(Self.melCount), n)
        var peak = -Float.infinity
        for i in 0..<mel.count {
            mel[i] = log10(max(mel[i], 1e-10))
            peak = max(peak, mel[i])
        }
        let floor = peak - 8
        return (mel.map { (max($0, floor) + 4) / 4 }, count)
    }

    /// `[201, 128]`, row-major: librosa's Slaney mel scale and area normalisation, as `_mel_filters` builds it.
    static func slaneyFilterbank() -> [Float] {
        let logStep = log(6.4) / 27
        func hzToMel(_ f: Double) -> Double { f >= 1000 ? 15 + log(max(f, 1e-10) / 1000) / logStep : 3 * f / 200 }
        func melToHz(_ m: Double) -> Double { m >= 15 ? 1000 * exp(logStep * (m - 15)) : 200 * m / 3 }
        let rate = Double(MelFeaturizer.sampleRate)
        let fft = (0..<bins).map { rate / 2 * Double($0) / Double(bins - 1) }
        let low = hzToMel(0), high = hzToMel(8000)
        let points = (0..<(melCount + 2)).map { melToHz(low + (high - low) * Double($0) / Double(melCount + 1)) }
        var out = [Float](repeating: 0, count: bins * melCount)
        for j in 0..<melCount {
            let scale = 2 / (points[j + 2] - points[j])
            for i in 0..<bins {
                let down = -(points[j] - fft[i]) / (points[j + 1] - points[j])
                let up = (points[j + 2] - fft[i]) / (points[j + 2] - points[j + 1])
                out[i * melCount + j] = Float(max(0, min(down, up)) * scale)
            }
        }
        return out
    }
}
