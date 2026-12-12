import AppKit
import WaoCore

extension Set<Modifier> {
    /// fn as the event's flags say; only the fn key's own event can be trusted for it.
    init(_ flags: NSEvent.ModifierFlags) {
        let pairs: [(NSEvent.ModifierFlags, Modifier)] = [
            (.function, .fn), (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
        ]
        self.init(pairs.filter { flags.contains($0.0) }.map(\.1))
    }
}

/// Watches every app's key events for the talk keys made of modifiers, such as fn, which a hot key cannot be.
@MainActor
final class ChordMonitor {
    /// Empty stops watching.
    var chords: [TalkKey: Set<Modifier>] {
        get { watched.chords }
        set {
            guard newValue != watched.chords else { return }
            watched = TalkChords(newValue)
            install()
        }
    }

    var onInput: (TalkInput) -> Void = { _ in }
    private var watched = TalkChords([:])
    private var monitors: [Any] = []
    private var trustPoll: Timer?

    /// Other apps' key events reach a global monitor only once the app is trusted for Accessibility, and one added
    /// before then may stay deaf after; so, while untrusted, it is added again as soon as trust comes.
    private func install() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        trustPoll?.invalidate()
        trustPoll = nil
        guard !chords.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            monitors.append(local)
        }
        guard !Paster.isTrusted else { return }
        trustPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Paster.isTrusted else { return }
                self.install()
            }
        }
    }

    private func handle(_ event: NSEvent) {
        let inputs = switch event.type {
        case .flagsChanged: watched.flagsChanged(keyCode: event.keyCode, modifiers: Set(event.modifierFlags), at: Date())
        case .keyDown: watched.keyDown(at: Date())
        default: [TalkInput]()
        }
        inputs.forEach(onInput)
    }
}
