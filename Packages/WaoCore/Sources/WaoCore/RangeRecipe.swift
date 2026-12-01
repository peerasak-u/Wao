import CryptoKit
import Foundation

/// How to make files out of a download pinned by hash, by copying byte ranges of it behind a fixed header.
/// `tools/build_typhoon_recipe.py` writes one for typhoon-ai's checkpoints: a `.nemo` holds its tensors uncompressed,
/// so the app never reads the pickle around them. A recipe holds names, shapes, offsets and hashes, and no weights.
public struct RangeRecipe: Decodable, Sendable {
    public struct Source: Decodable, Sendable {
        public let size: UInt64
        public let sha256: String
        public let outputs: [Output]
    }

    public struct Output: Decodable, Sendable {
        public let path: String
        public let size: UInt64
        public let sha256: String
        /// A safetensors header; the ranges of the download, `[offset, length]`, follow it.
        let header: String?
        let ranges: [[UInt64]]?
        /// Or the whole file, spelled out.
        let text: String?

        /// Writes the file through a temporary one and keeps it only if it hashes to what the recipe says.
        public func assemble(from source: URL, to destination: URL) throws {
            let temporary = destination.appendingPathExtension("partial")
            FileManager.default.createFile(atPath: temporary.path, contents: nil)
            do {
                let output = try FileHandle(forWritingTo: temporary)
                defer { try? output.close() }
                var hash = SHA256()
                func put(_ data: Data) throws {
                    hash.update(data: data)
                    try output.write(contentsOf: data)
                }
                if let text { try put(Data(text.utf8)) }
                if let header {
                    let header = Data(header.utf8)
                    try put(withUnsafeBytes(of: UInt64(header.count).littleEndian) { Data($0) })
                    try put(header)
                }
                if let ranges, !ranges.isEmpty {
                    let input = try FileHandle(forReadingFrom: source)
                    defer { try? input.close() }
                    for range in ranges {
                        try input.seek(toOffset: range[0])
                        var remaining = range[1]
                        while remaining > 0 {
                            try autoreleasepool {
                                let chunk = try input.read(upToCount: Int(min(remaining, 4 << 20))) ?? Data()
                                guard !chunk.isEmpty else { throw StoreError("\(source.lastPathComponent) ends before \(path)") }
                                try put(chunk)
                                remaining -= UInt64(chunk.count)
                            }
                        }
                    }
                }
                guard hash.finalize().hex == sha256 else { throw StoreError("\(path) came out with the wrong SHA-256") }
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
            _ = try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }

    public let sources: [String: Source]
}

extension Sequence where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

extension URL {
    /// Of the file's contents, read in pieces.
    func sha256() throws -> String {
        let input = try FileHandle(forReadingFrom: self)
        defer { try? input.close() }
        var hash = SHA256()
        var done = false
        while !done {
            try autoreleasepool {
                let chunk = try input.read(upToCount: 4 << 20) ?? Data()
                hash.update(data: chunk)
                done = chunk.isEmpty
            }
        }
        return hash.finalize().hex
    }
}
