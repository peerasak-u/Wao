import AppKit

// AppKit's own lifecycle: a menu bar app with one window, opened on demand, and a panel that must never take focus.
MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.run()
}
