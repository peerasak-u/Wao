import Foundation
import WaoCore

/// The licences and notices of what the app ships or downloads, for its credits screen.
public enum Notice: CaseIterable, Hashable, Sendable {
    case openThaiEdge, typhoonASR, poopey, typhoonEngine, lomasubOpen, whisperCpp, onnxRuntime, onnxRuntimeThirdParty, poodPim, unicode

    /// Read on demand: ONNX Runtime's third-party notices alone run to 341 KB.
    public func text() -> String {
        switch self {
        case .openThaiEdge: Self.resource("OpenThai2.1-ASR-Edge-LICENSE")
        case .typhoonASR: Self.resource("Typhoon-ASR-Edge-LICENSE")
        case .poopey: Self.resource("Paxa-PoopeyASR-50M-LICENSE")
        case .typhoonEngine: Self.resource("typhoon-ThirdPartyNotices")
        case .lomasubOpen: Self.resource("lomasub-open-LICENSE")
        case .whisperCpp: Self.resource("whisper.cpp-LICENSE")
        case .onnxRuntime: Self.resource("onnxruntime-LICENSE")
        case .onnxRuntimeThirdParty: Self.resource("onnxruntime-ThirdPartyNotices")
        case .poodPim: BundledLists.notice
        // The last section of the same file, which ships beside emoji.txt in the keyboard.
        case .unicode: BundledLists.notice.components(separatedBy: "\n----\n").last ?? ""
        }
    }

    private static func resource(_ name: String) -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { preconditionFailure("\(name).txt missing from the WaoInference bundle; run tools/fetch_onnxruntime.sh, tools/build_typhoon.sh and tools/fetch_whisper.sh") }
        // Microsoft's files have CRLF line endings.
        return text.replacingOccurrences(of: "\r\n", with: "\n")
    }
}

extension Notice {
    /// What the notice covers, and its licence.
    public var title: String {
        switch self {
        case .openThaiEdge: "OpenThai2.1 ASR Edge · OpenThai Community License 1.0"
        case .typhoonASR: "Typhoon ASR Edge · CC-BY-SA-4.0"
        case .poopey: "Paxa PoopeyASR-50M · CC-BY-SA-4.0 และ Apache-2.0"
        case .typhoonEngine: "typhoon-asr · Apache-2.0"
        case .lomasubOpen: "Lomasub-open · Apache-2.0"
        case .whisperCpp: "whisper.cpp · MIT"
        case .onnxRuntime: "ONNX Runtime · MIT"
        case .onnxRuntimeThirdParty: "ONNX Runtime · Third-party"
        case .poodPim: "PoodPim · MIT"
        case .unicode: "Unicode · License V3"
        }
    }
}
