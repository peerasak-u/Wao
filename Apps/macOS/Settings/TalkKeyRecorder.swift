import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import SwiftUI
import WaoCore

/// A talk key's recorder: fn, modifiers pressed together such as fn ⌃, or an ordinary shortcut.
struct TalkKeyRow: View {
    let key: TalkKey
    var detail: String?
    @Environment(Dictation.self) private var dictation
    @State private var monitor: Any?
    @State private var capture = TalkKeyCapture()
    @State private var refusal: String?

    var body: some View {
        InkRow(title: key.title, detail: detail) {
            PillButton(title: monitor == nil ? dictation.title(of: key) : "กดปุ่มที่ต้องการ…", prominent: monitor != nil) {
                if monitor == nil { start() } else { stop() }
            }
            // The other key's recorder has the keys.
            .disabled(dictation.keysPaused && monitor == nil)
        }
        .onDisappear(perform: stop)
        if let refusal { InkNote(refusal, warning: true) }
    }

    /// Keys go to the recorder, not to dictation or the window, until a key is set or Esc.
    private func start() {
        refusal = nil
        capture = TalkKeyCapture()
        dictation.keysPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            MainActor.assumeIsolated { take(event) }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        dictation.keysPaused = false
    }

    private func take(_ event: NSEvent) {
        let outcome = if event.type == .flagsChanged {
            capture.flagsChanged(keyCode: event.keyCode, modifiers: Set(event.modifierFlags))
        } else {
            capture.keyDown(isEscape: Int(event.keyCode) == kVK_Escape)
        }
        switch outcome {
        case nil: return
        case .cancelled: stop()
        case .keyWithFn: refusal = "fn ใช้คู่ได้กับ ⌃ ⌥ ⇧ ⌘ เท่านั้น"
        case .modifiers(let chord):
            guard TalkBinding.accepts(chord) else {
                refusal = "ปุ่มเดียวใช้ได้เฉพาะ fn ลองกดคู่กับปุ่มอื่น"
                return
            }
            guard dictation.bindings[key.other] != .modifiers(chord) else {
                refusal = takenByOther
                return
            }
            dictation.bindings[key] = .modifiers(chord)
            refusal = nil
            stop()
        case .key:
            guard !event.isARepeat, let shortcut = KeyboardShortcuts.Shortcut(event: event) else { return }
            if let reason = refusal(of: shortcut, event: event) {
                refusal = reason
                return
            }
            KeyboardShortcuts.setShortcut(shortcut, for: key.shortcutName)
            dictation.bindings[key] = .shortcut
            refusal = nil
            stop()
        }
    }

    private var takenByOther: String { "ปุ่มนี้เป็น\(key.other.title)อยู่แล้ว" }

    private static let functionKeys: Set<NSEvent.SpecialKey> = [
        .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20,
    ]

    private func refusal(of shortcut: KeyboardShortcuts.Shortcut, event: NSEvent) -> String? {
        // A letter with only ⇧ is a capital, and would open the microphone mid-word.
        if shortcut.modifiers.subtracting(.shift).isEmpty, !(event.specialKey.map(Self.functionKeys.contains) ?? false) {
            return "กดคู่กับ ⌃ ⌥ หรือ ⌘ หรือใช้ fn"
        }
        let other = key.other
        if dictation.bindings[other] == .shortcut, shortcut == KeyboardShortcuts.getShortcut(for: other.shortcutName) {
            return takenByOther
        }
        if shortcut.isTakenBySystem { return "macOS ใช้ปุ่มนี้อยู่แล้ว" }
        return nil
    }
}
