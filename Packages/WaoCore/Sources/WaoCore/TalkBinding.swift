import Foundation

/// A modifier key the Mac's talk key can be made of. In display order.
public enum Modifier: String, CaseIterable, Codable, Sendable {
    case fn
    case control
    case option
    case shift
    case command

    public var symbol: String {
        switch self {
        case .fn: "fn"
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        }
    }

    /// "fn", "fn ⌃", "⌃⌥".
    public static func title(_ chord: Set<Modifier>) -> String {
        let symbols = allCases.filter { chord.contains($0) && $0 != .fn }.map(\.symbol).joined()
        return [chord.contains(.fn) ? "fn" : "", symbols].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// kVK_Function. Arrow and F-key events carry the fn flag on their own, so fn counts as held only between this
    /// key's own presses.
    public static let fnKeyCode: UInt16 = 63
}

/// What one of the Mac's talk keys is.
public enum TalkBinding: Codable, Equatable, Sendable {
    /// Modifiers pressed and released on their own, watched by the app.
    case modifiers(Set<Modifier>)
    /// An ordinary key combination, stored and registered by KeyboardShortcuts.
    case shortcut

    public static let standard = TalkBinding.modifiers([.fn])

    /// A lone ⌃, ⌥, ⇧ or ⌘ would open the microphone at every ⌘C or capital letter; fn on its own types nothing.
    public static func accepts(_ chord: Set<Modifier>) -> Bool {
        chord.contains(.fn) || chord.count >= 2
    }
}

/// What each talk key is.
public struct TalkBindings: Equatable, Sendable {
    public var main: TalkBinding
    public var second: TalkBinding

    public init(main: TalkBinding, second: TalkBinding) {
        self.main = main
        self.second = second
    }

    public subscript(key: TalkKey) -> TalkBinding {
        get {
            switch key {
            case .main: main
            case .second: second
            }
        }
        set {
            switch key {
            case .main: main = newValue
            case .second: second = newValue
            }
        }
    }

    /// The keys made of modifiers alone, which the app watches itself.
    public var chords: [TalkKey: Set<Modifier>] {
        TalkKey.allCases.reduce(into: [:]) { chords, key in
            if case .modifiers(let chord) = self[key] { chords[key] = chord }
        }
    }

    /// `stored`: each key's saved binding. With none saved, the main key is fn, unless `hasStoredTalkShortcut`: an
    /// install from before modifier keys has ⌥Space or the user's own key stored, and keeps it. The second key had
    /// ⌥⇧Space from the start and keeps that.
    public static func stored(_ stored: (TalkKey) -> Data?, hasStoredTalkShortcut: Bool) -> TalkBindings {
        func decoded(_ key: TalkKey) -> TalkBinding? {
            stored(key).flatMap { try? JSONDecoder().decode(TalkBinding.self, from: $0) }
        }
        return TalkBindings(main: decoded(.main) ?? (hasStoredTalkShortcut ? .shortcut : .standard),
                            second: decoded(.second) ?? .shortcut)
    }
}

/// The modifiers held, from flags-changed events.
struct HeldModifiers {
    private(set) var set: Set<Modifier> = []

    /// `modifiers`: the event's flags. Its fn flag counts only on the fn key's own event.
    mutating func update(keyCode: UInt16, modifiers: Set<Modifier>) {
        let fn = keyCode == Modifier.fnKeyCode ? modifiers.contains(.fn) : set.contains(.fn)
        set = modifiers.subtracting([.fn]).union(fn ? [.fn] : [])
    }
}

public enum ChordEvent: Equatable, Sendable {
    case down
    case up
    /// Another key or modifier joined the chord: it was a shortcut, not the talk key. No `up` follows.
    case cancel
}

/// Turns key events into presses of a modifier-only talk key.
public struct ModifierChordDetector: Sendable {
    private enum State: Sendable {
        case idle
        case down
        /// Cancelled; waits for a chord modifier to be released.
        case spoiled
    }

    public let chord: Set<Modifier>
    private var held = HeldModifiers()
    private var state = State.idle

    public init(chord: Set<Modifier>) {
        self.chord = chord
    }

    public mutating func flagsChanged(keyCode: UInt16, modifiers: Set<Modifier>) -> ChordEvent? {
        let before = held.set
        held.update(keyCode: keyCode, modifiers: modifiers)
        let now = held.set
        switch state {
        case .idle:
            // Only a press completes the chord; letting go of extras from a bigger chord is not a press.
            guard now == chord, before.isStrictSubset(of: chord) else { return nil }
            state = .down
            return .down
        case .down:
            if !now.isSuperset(of: chord) {
                state = .idle
                return .up
            }
            guard now != chord else { return nil }
            state = .spoiled
            return .cancel
        case .spoiled:
            if !now.isSuperset(of: chord) { state = .idle }
            return nil
        }
    }

    public mutating func keyDown() -> ChordEvent? {
        guard case .down = state else { return nil }
        state = .spoiled
        return .cancel
    }
}

/// Every talk key made of modifiers, watched together. Within one event, a press that ends comes before one that
/// starts: with fn to talk and fn ⇧ to polish, ⇧ joining must drop the fn recording before the fn ⇧ one begins, or
/// the machine would read fn ⇧ as polishing the fn recording it is about to discard.
public struct TalkChords: Sendable {
    private var detectors: [TalkKey: ModifierChordDetector]

    public init(_ chords: [TalkKey: Set<Modifier>]) {
        detectors = chords.mapValues(ModifierChordDetector.init)
    }

    public var chords: [TalkKey: Set<Modifier>] { detectors.mapValues(\.chord) }

    public mutating func flagsChanged(keyCode: UInt16, modifiers: Set<Modifier>, at date: Date) -> [TalkInput] {
        feed(at: date) { $0.flagsChanged(keyCode: keyCode, modifiers: modifiers) }
    }

    public mutating func keyDown(at date: Date) -> [TalkInput] {
        feed(at: date) { $0.keyDown() }
    }

    private mutating func feed(at date: Date, _ event: (inout ModifierChordDetector) -> ChordEvent?) -> [TalkInput] {
        let inputs = TalkKey.allCases.compactMap { key -> TalkInput? in
            guard var detector = detectors[key] else { return nil }
            defer { detectors[key] = detector }
            return switch event(&detector) {
            case .down: .keyDown(key, at: date)
            case .up: .keyUp(key, at: date)
            case .cancel: .pressedWithOtherKey(key)
            case nil: nil
            }
        }
        return inputs.filter { !$0.isKeyDown } + inputs.filter(\.isKeyDown)
    }
}

private extension TalkInput {
    var isKeyDown: Bool {
        if case .keyDown = self { true } else { false }
    }
}

/// Settings' recorder: the modifiers pressed together, or the key pressed with them.
public struct TalkKeyCapture: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// Modifiers pressed and all released with no other key. Refused unless `TalkBinding.accepts` them.
        case modifiers(Set<Modifier>)
        /// An ordinary key, with the modifiers in its event.
        case key
        /// A key with fn held: ordinary shortcuts cannot see fn.
        case keyWithFn
        /// Esc on its own.
        case cancelled
    }

    private var held = HeldModifiers()
    private var peak: Set<Modifier> = []
    /// A key went down during this press, so letting go of its modifiers is not a chord.
    private var keyPressed = false

    public init() {}

    public mutating func flagsChanged(keyCode: UInt16, modifiers: Set<Modifier>) -> Outcome? {
        held.update(keyCode: keyCode, modifiers: modifiers)
        peak.formUnion(held.set)
        guard held.set.isEmpty else { return nil }
        defer { (peak, keyPressed) = ([], false) }
        return peak.isEmpty || keyPressed ? nil : .modifiers(peak)
    }

    public mutating func keyDown(isEscape: Bool) -> Outcome {
        keyPressed = !held.set.isEmpty
        if held.set.contains(.fn) { return .keyWithFn }
        return isEscape && held.set.isEmpty ? .cancelled : .key
    }
}
