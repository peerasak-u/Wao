import AppKit
import ApplicationServices

/// Puts the text into the app in front: through the clipboard and ⌘V, which works in every text field.
@MainActor
enum Paster {
    enum Outcome {
        case pasted
        /// Without Accessibility the app cannot press ⌘V, or the user moved to another app: the text waits on the
        /// clipboard.
        case copied
    }

    /// How long the front app gets to read the clipboard before the user's own copy comes back.
    static let restoreAfter: Duration = .seconds(1)

    /// The app the user last worked in other than this one.
    private(set) static var lastFront: NSRunningApplication?

    static func followFrontApp() {
        lastFront = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0 }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                               object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != .current else { return }
            MainActor.assumeIsolated { lastFront = app }
        }
    }

    /// `onlyInto`: the app the text was meant for. If the user has since moved to another, ⌘V there would put the
    /// text in the wrong place, so it waits on the clipboard instead.
    static func deliver(_ text: String, onlyInto expected: NSRunningApplication? = nil) async -> Outcome {
        let pasteboard = NSPasteboard.general
        let movedOn = expected.map { $0.processIdentifier != lastFront?.processIdentifier } ?? false
        guard AXIsProcessTrusted(), !movedOn else {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            return .copied
        }
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // nspasteboard.org's markers: clipboard managers leave text that is only passing through out of their history.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        let ours = pasteboard.changeCount
        await giveFocusBack()
        pressCommandV()
        Task {
            try? await Task.sleep(for: restoreAfter)
            // Something copied since then is the user's, and stays.
            guard pasteboard.changeCount == ours else { return }
            pasteboard.clearContents()
            if !saved.isEmpty { pasteboard.writeObjects(saved) }
        }
        return .pasted
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system's prompt, which leads to Privacy & Security › Accessibility.
    static func askForAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    /// `open waomac://toggle` brings this app forward with the link; with no window of its own in use, ⌘V belongs to
    /// the app the user was typing in.
    private static func giveFocusBack() async {
        guard NSApp.isActive, NSApp.keyWindow == nil, let app = lastFront, !app.isTerminated else { return }
        app.activate()
        let deadline = ContinuousClock.now + .milliseconds(500)
        while !app.isActive, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    private static func pressCommandV() {
        let v: CGKeyCode = 9 // kVK_ANSI_V, the V key's position on any layout
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: down)
            // Only ⌘, even while the user still holds the talk key's modifiers.
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
