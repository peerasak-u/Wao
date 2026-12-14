import Accelerate
import Foundation

/// The small network behind `SpokenList`. For every character of a dictation it scores whether that character is
/// plain text, part of the words that number an item or stand for a bullet, part of an item, or part of what is said
/// after the last item. tools/spoken_lists/train.py trains it, writes `spoken-lists.bin` and describes the file.
struct SpokenListModel {
    static let tags = 9

    /// A dictation counts as a list only when the best list beats "no list" by this much.
    let threshold: Float
    private let ids: [Unicode.Scalar: Int]
    private let heads, near, stride: Int
    private let letters: [Float]
    private let nearby, down, up, mix, score: Layer
    private let blocks: [Block]
    private let after: Norm

    private struct Block {
        let local: Local, beforeAttention: Norm, attention: Layer, out: Layer, beforeWide: Norm, wide: Layer, narrow: Layer
    }

    /// Absent or unreadable, dictations stay as they were spoken.
    static func bundled() -> SpokenListModel? {
        Bundle.module.url(forResource: "spoken-lists", withExtension: "bin")
            .flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
            .flatMap(SpokenListModel.init)
    }

    init?(_ data: Data) {
        guard data.prefix(8).elementsEqual("WAOLIST1".utf8) else { return nil }
        var file = Reader(data: data, at: 8)
        let sizes = file.integers(8)
        guard sizes.count == 8, sizes.allSatisfy({ (1...4096).contains($0) }) else { return nil }
        let (dim, layers, wide, local, alphabet) = (sizes[0], sizes[1], sizes[3], sizes[6], sizes[7])
        (heads, near, stride) = (sizes[2], sizes[4], sizes[5])
        guard dim % (2 * heads) == 0 else { return nil }
        threshold = file.floats(1).first ?? .infinity
        // 0 pads and 1 is anything the alphabet leaves out.
        ids = Dictionary(zip(file.integers(alphabet).compactMap { Unicode.Scalar(UInt32($0)) }, 2...), uniquingKeysWith: { $1 })
        letters = file.matrix(alphabet + 2, near)
        nearby = file.layer(5 * near, near)
        down = file.layer((2 * stride + 1) * near, dim)
        var blocks: [Block] = []
        for _ in 0..<layers {
            blocks.append(Block(
                local: Local(byRow: file.layer(local, dim)),
                beforeAttention: file.norm(dim), attention: file.layer(dim, 3 * dim, bias: false), out: file.layer(dim, dim, bias: false),
                beforeWide: file.norm(dim), wide: file.layer(dim, wide), narrow: file.layer(wide, dim)))
        }
        self.blocks = blocks
        after = file.norm(dim)
        up = file.layer(dim, near * stride)
        mix = file.layer(5 * near, near)
        score = file.layer(near, Self.tags)
        guard file.complete else { return nil }
    }

    /// `tags` scores for each character.
    func callAsFunction(_ text: [Unicode.Scalar]) -> [Float] {
        let count = (text.count + stride - 1) / stride * stride
        var x = [Float](repeating: 0, count: count * near)
        for (i, c) in text.enumerated() {
            let id = ids[c] ?? (c.isASCII ? ids[Unicode.Scalar(c.value | 32) ?? c] : nil) ?? 1
            x.replaceSubrange(i * near..<(i + 1) * near, with: letters[id * near..<(id + 1) * near])
        }
        let padding = text.count * near..<count * near
        x = vDSP.add(x, gelu(nearby(around(x, reach: 2, step: 1))))
        x.replaceSubrange(padding, with: repeatElement(0, count: padding.count))

        var y = down(around(x, reach: stride, step: stride))
        for block in blocks {
            y = vDSP.add(y, block.local(y))
            y = vDSP.add(y, block.out(attend(block.attention(block.beforeAttention(y)))))
            y = vDSP.add(y, block.narrow(gelu(block.wide(block.beforeWide(y)))))
        }
        x = vDSP.add(x, up(after(y)))
        x.replaceSubrange(padding, with: repeatElement(0, count: padding.count))
        x = vDSP.add(x, gelu(mix(around(x, reach: 2, step: 1))))
        return Array(score(x).prefix(text.count * Self.tags))
    }

    /// Every `step`-th row together with the `reach` rows on each side of it, zeros beyond the ends.
    private func around(_ x: [Float], reach: Int, step: Int) -> [Float] {
        let edge = [Float](repeating: 0, count: reach * near), padded = edge + x + edge
        var out: [Float] = []
        out.reserveCapacity(x.count / step * (2 * reach + 1))
        for row in Swift.stride(from: 0, to: x.count / near, by: step) {
            out += padded[row * near..<(row + 2 * reach + 1) * near]
        }
        return out
    }

    /// Self-attention with rotary positions. `x` holds the queries, keys and values of each row side by side.
    private func attend(_ x: [Float]) -> [Float] {
        let dim = after.gain.count, rows = x.count / (3 * dim), width = dim / heads, half = width / 2
        var cosines: [Float] = [], sines: [Float] = []
        for row in 0..<rows {
            for i in 0..<half {
                let angle = Double(row) * pow(10_000, -Double(i) / Double(half))
                cosines.append(Float(cos(angle)))
                sines.append(Float(sin(angle)))
            }
        }
        func part(_ offset: Int, turned: Bool) -> [Float] {
            var out = [Float](repeating: 0, count: rows * width)
            for row in 0..<rows {
                let from = row * 3 * dim + offset, to = row * width
                for i in 0..<half {
                    let (a, b) = (x[from + i], x[from + half + i])
                    let (c, s) = turned ? (cosines[row * half + i], sines[row * half + i]) : (1, 0)
                    out[to + i] = a * c - b * s
                    out[to + half + i] = a * s + b * c
                }
            }
            return out
        }
        var out = [Float](repeating: 0, count: rows * dim)
        let (r, w) = (vDSP_Length(rows), vDSP_Length(width))
        for head in 0..<heads {
            let query = part(head * width, turned: true), key = part(dim + head * width, turned: true)
            let value = part(2 * dim + head * width, turned: false)
            var turnedKey = [Float](repeating: 0, count: key.count), match = [Float](repeating: 0, count: rows * rows)
            vDSP_mtrans(key, 1, &turnedKey, 1, w, r)
            vDSP_mmul(query, 1, turnedKey, 1, &match, 1, r, r, w)
            vDSP.multiply(1 / Float(width).squareRoot(), match, result: &match)
            for row in 0..<rows {
                let span = row * rows..<(row + 1) * rows
                let top = vDSP.maximum(match[span])
                vDSP.add(-top, match[span], result: &match[span])
                vForce.exp(match[span], result: &match[span])
                vDSP.divide(match[span], vDSP.sum(match[span]), result: &match[span])
            }
            var mixed = [Float](repeating: 0, count: rows * width)
            vDSP_mmul(match, 1, value, 1, &mixed, 1, r, w, r)
            for row in 0..<rows {
                out.replaceSubrange(row * dim + head * width..<row * dim + (head + 1) * width, with: mixed[row * width..<(row + 1) * width])
            }
        }
        return out
    }

    private func gelu(_ x: [Float]) -> [Float] {
        let scale = (2 / Float.pi).squareRoot()
        let bent = vForce.tanh(x.map { scale * ($0 + 0.044715 * $0 * $0 * $0) })
        return zip(x, bent).map { 0.5 * $0 * (1 + $1) }
    }
}

/// `x` times a weight matrix, plus a bias, for every row of `x`.
private struct Layer {
    let inputs, outputs: Int
    /// `inputs` rows of `outputs`.
    let weights: [Float]
    let bias: [Float]

    func callAsFunction(_ x: [Float]) -> [Float] {
        let rows = x.count / inputs
        var out = [Float](repeating: 0, count: rows * outputs)
        vDSP_mmul(x, 1, weights, 1, &out, 1, vDSP_Length(rows), vDSP_Length(outputs), vDSP_Length(inputs))
        if !bias.isEmpty {
            for row in 0..<rows { vDSP.add(out[row * outputs..<(row + 1) * outputs], bias, result: &out[row * outputs..<(row + 1) * outputs]) }
        }
        return out
    }
}

/// Every column of `x` mixed with itself in the rows around it.
private struct Local {
    /// For each row in reach, from the first to the last, one weight per column.
    let byRow: Layer

    func callAsFunction(_ x: [Float]) -> [Float] {
        let width = byRow.outputs, rows = x.count / width, reach = byRow.inputs / 2
        var out: [Float] = []
        out.reserveCapacity(x.count)
        for row in 0..<rows {
            var sum = byRow.bias
            for k in 0..<byRow.inputs where (0..<rows).contains(row + k - reach) {
                let near = row + k - reach
                vDSP.add(multiplication: (x[near * width..<(near + 1) * width], byRow.weights[k * width..<(k + 1) * width]), sum, result: &sum)
            }
            out += sum
        }
        return out
    }
}

private struct Norm {
    let gain, bias: [Float]

    func callAsFunction(_ x: [Float]) -> [Float] {
        var out = x
        let width = gain.count
        for at in Swift.stride(from: 0, to: x.count, by: width) {
            let row = x[at..<at + width], mean = vDSP.mean(row)
            let scale = 1 / (vDSP.meanSquare(row) - mean * mean + 1e-5).squareRoot()
            for i in 0..<width { out[at + i] = (x[at + i] - mean) * scale * gain[i] + bias[i] }
        }
        return out
    }
}

/// Little-endian numbers, one after another. Weights are whole bytes with one scale for each output.
private struct Reader {
    let data: Data
    var at: Int
    private(set) var short = false
    var complete: Bool { !short && at == data.count }

    init(data: Data, at: Int) {
        (self.data, self.at) = (data, at)
    }

    private mutating func values<T>(_ count: Int, _: T.Type) -> [T] {
        let size = count * MemoryLayout<T>.stride
        guard !short, at + size <= data.count else {
            short = true
            return []
        }
        defer { at += size }
        return data.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: at + $0 * MemoryLayout<T>.stride, as: T.self) } }
    }

    mutating func integers(_ count: Int) -> [Int] { values(count, UInt32.self).map(Int.init) }
    mutating func floats(_ count: Int) -> [Float] { values(count, Float.self) }
    mutating func norm(_ width: Int) -> Norm { Norm(gain: floats(width), bias: floats(width)) }

    mutating func matrix(_ rows: Int, _ columns: Int) -> [Float] {
        let scales = floats(rows), bytes = values(rows * columns, Int8.self)
        guard !short else { return [] }
        return (0..<rows * columns).map { Float(bytes[$0]) * scales[$0 / columns] }
    }

    mutating func layer(_ inputs: Int, _ outputs: Int, bias: Bool = true) -> Layer {
        let byOutput = matrix(outputs, inputs)
        var weights = byOutput
        if !short { vDSP_mtrans(byOutput, 1, &weights, 1, vDSP_Length(inputs), vDSP_Length(outputs)) }
        return Layer(inputs: inputs, outputs: outputs, weights: weights, bias: bias ? floats(outputs) : [])
    }
}
