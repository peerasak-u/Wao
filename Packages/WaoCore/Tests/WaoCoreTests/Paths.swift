import Foundation
import XCTest

enum Paths {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let samples = repo.appendingPathComponent("samples")
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

    /// Typhoon laid out as the app lays it out, from `WAO_TYPHOON_DIR` or `.model-cache/typhoon-asr-edge`.
    static func typhoonDirectory() throws -> URL {
        let url = ProcessInfo.processInfo.environment["WAO_TYPHOON_DIR"].map { URL(fileURLWithPath: $0) }
            ?? repo.appendingPathComponent(".model-cache/typhoon-asr-edge")
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("edge/model.safetensors").path) else {
            throw XCTSkip("no Typhoon model at \(url.path); wao-transcribe --fetch-typhoon puts it there")
        }
        return url
    }

    /// OpenThai2.1 ASR Edge laid out as the app lays it out, from `WAO_OPENTHAI_EDGE_DIR` or `.model-cache/openthai2.1-asr-edge`.
    static func openThaiEdgeDirectory() throws -> URL {
        let url = ProcessInfo.processInfo.environment["WAO_OPENTHAI_EDGE_DIR"].map { URL(fileURLWithPath: $0) }
            ?? repo.appendingPathComponent(".model-cache/openthai2.1-asr-edge")
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("edge/model.safetensors").path) else {
            throw XCTSkip("no OpenThai2.1 ASR Edge model at \(url.path); wao-transcribe --fetch-openthai-edge puts it there")
        }
        return url
    }

    /// Paxa PoopeyASR-50M as the app downloads it, from `WAO_POOPEY_DIR` or `.model-cache/paxa-poopeyasr-50m`.
    static func poopeyDirectory() throws -> URL {
        let url = ProcessInfo.processInfo.environment["WAO_POOPEY_DIR"].map { URL(fileURLWithPath: $0) }
            ?? repo.appendingPathComponent(".model-cache/paxa-poopeyasr-50m")
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("model.int8.safetensors").path) else {
            throw XCTSkip("no Paxa PoopeyASR-50M model at \(url.path); wao-transcribe --fetch-poopey puts it there")
        }
        return url
    }

    /// lomasub-open laid out as the app lays it out, from `WAO_LOMASUB_DIR` or `.model-cache/lomasub-open`.
    static func lomasubDirectory() throws -> URL {
        let url = ProcessInfo.processInfo.environment["WAO_LOMASUB_DIR"].map { URL(fileURLWithPath: $0) }
            ?? repo.appendingPathComponent(".model-cache/lomasub-open")
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("ggml-lomasub-open-q4_0.bin").path) else {
            throw XCTSkip("no lomasub-open model at \(url.path); wao-transcribe --fetch-lomasub puts it there")
        }
        return url
    }
}
