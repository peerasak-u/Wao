import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import SwiftUI
import WaoCore

/// ปุ่มพูด: one recorder for fn, modifiers pressed together such as fn ⌃, and ordinary shortcuts.
struct TalkKeyRow: View {
    @Environment(Dictation.self) private var dictation
    @State private var monitor: Any?
    @State private var capture = TalkKeyCapture()
    @State private var refusal: String?

    var body: some View {
        InkRow(title: "ปุ่มพูด") {
            PillButton(title: monitor == nil ? dictation.talkKeyTitle : "กดปุ่มที่ต้องการ…", prominent: monitor != nil) {
                if monitor == nil { start() } else { stop() }
            }
        }
        .onDisappear(perform: stop)
        if let refusal { InkNote(refusal, warning: true) }
        if case .modifiers(let chord) = dictation.binding, chord.contains(.fn) {
            InkNote("ถ้ากด 🌐 แล้วเปลี่ยนภาษา ให้ตั้ง “กดปุ่ม 🌐 เพื่อ” เป็น “ไม่ต้องทำอะไร” ในการตั้งค่าระบบ › แป้นพิมพ์ แล้วเปลี่ยนภาษาด้วย ⌃Space")
        }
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
            dictation.binding = .modifiers(chord)
            refusal = nil
            stop()
        case .key:
            guard !event.isARepeat, let shortcut = KeyboardShortcuts.Shortcut(event: event) else { return }
            if let reason = Self.refusal(of: shortcut, event: event) {
                refusal = reason
                return
            }
            KeyboardShortcuts.setShortcut(shortcut, for: .talk)
            dictation.binding = .shortcut
            refusal = nil
            stop()
        }
    }

    private static let functionKeys: Set<NSEvent.SpecialKey> = [
        .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20,
    ]

    private static func refusal(of shortcut: KeyboardShortcuts.Shortcut, event: NSEvent) -> String? {
        // A letter with only ⇧ is a capital, and would open the microphone mid-word.
        if shortcut.modifiers.subtracting(.shift).isEmpty, !(event.specialKey.map(functionKeys.contains) ?? false) {
            return "กดคู่กับ ⌃ ⌥ หรือ ⌘ หรือใช้ fn"
        }
        if shortcut == KeyboardShortcuts.getShortcut(for: .polish) { return "ปุ่มนี้เป็นปุ่มเรียบเรียงอยู่แล้ว" }
        if shortcut.isTakenBySystem { return "macOS ใช้ปุ่มนี้อยู่แล้ว" }
        return nil
    }
}
