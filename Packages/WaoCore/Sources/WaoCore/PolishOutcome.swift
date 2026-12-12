import Foundation

/// Why a backend gave no usable answer.
public enum PolishFailure: Error, Equatable, Sendable {
    case badKey
    case quota
    case offline
    case http(Int)
    case notInstalled(binary: String)
    case notLoggedIn(binary: String)
    /// The CLI exited with an error; `message` is the last line it printed, if any.
    case exited(code: Int32, message: String)

    /// Short Thai, for "เรียบเรียงไม่สำเร็จ: {reason}".
    public var reason: String {
        switch self {
        case .badKey: "คีย์ API ไม่ถูกต้อง"
        case .quota: "เครดิตหมดหรือเรียกถี่เกินไป"
        case .offline: "ต่ออินเทอร์เน็ตไม่ได้"
        case .http(let code): "เซิร์ฟเวอร์ตอบ \(code)"
        case .notInstalled(let binary): "ไม่พบ \(binary) ในเครื่อง"
        case .notLoggedIn(let binary): "ยังไม่ได้เข้าสู่ระบบ \(binary)"
        case .exited(let code, let message): message.isEmpty ? "โปรแกรมหยุดกลางคัน (\(code))" : message
        }
    }
}

/// Why an answer was not taken as the user's text.
public enum PolishRejection: Equatable, Sendable {
    case empty
    case lengthChanged
    /// Part of what was said is missing with nothing in its place, as when a list swallows the sentence before it.
    case wordsDropped
    /// Words nobody said, as when the model leaks its instructions into the answer.
    case wordsAdded
    /// The speaker's words in another order: a word, phrase or sentence the model moved.
    case wordsMoved
    case languageChanged
    case chatty
}

public enum PolishFallback: Equatable, Sendable {
    case notConfigured
    case timedOut
    case failed(PolishFailure)
    case rejected(PolishRejection)
}

/// What one polish came to. Every case has text to paste, and every fallback a notice, so text is never lost and a
/// fallback is never silent.
public enum PolishOutcome: Equatable, Sendable {
    case polished(String)
    case fellBack(PolishFallback)
    /// Esc. The raw text was already pasted.
    case cancelled

    public func text(raw: String) -> String {
        if case .polished(let text) = self { text } else { raw }
    }

    public var notice: PolishNotice? {
        switch self {
        case .polished, .cancelled: nil
        case .fellBack(.notConfigured): .needsSetup
        case .fellBack(.timedOut): .timedOut
        case .fellBack(.failed(let failure)): .failed(reason: failure.reason)
        case .fellBack(.rejected): .failed(reason: "ผลลัพธ์ไม่ตรงกับที่พูด")
        }
    }
}

/// What the pill says when the raw text was pasted instead of the polished one.
public enum PolishNotice: Equatable, Sendable {
    case needsSetup
    case timedOut
    case failed(reason: String)

    public var text: String {
        switch self {
        case .needsSetup: "ยังไม่ได้ตั้งค่าการเรียบเรียง"
        case .timedOut: "เรียบเรียงไม่ทัน วางข้อความเดิมแล้ว"
        case .failed(let reason): "เรียบเรียงไม่สำเร็จ: \(reason) วางข้อความเดิมแล้ว"
        }
    }
}
