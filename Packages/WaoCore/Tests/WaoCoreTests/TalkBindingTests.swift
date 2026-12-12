import WaoCore
import XCTest

final class TalkBindingTests: XCTestCase {
    func testFnOnItsOwnIsTheStandard() {
        XCTAssertEqual(TalkBinding.standard, .modifiers([.fn]))
    }

    func testALoneModifierOtherThanFnIsRefused() {
        XCTAssertTrue(TalkBinding.accepts([.fn]))
        XCTAssertTrue(TalkBinding.accepts([.fn, .control]))
        XCTAssertTrue(TalkBinding.accepts([.control, .option]))
        for lone in [Modifier.control, .option, .shift, .command] {
            XCTAssertFalse(TalkBinding.accepts([lone]), "\(lone)")
        }
        XCTAssertFalse(TalkBinding.accepts([]))
    }

    func testTitlesReadInTheMacsOrder() {
        XCTAssertEqual(Modifier.title([.fn]), "fn")
        XCTAssertEqual(Modifier.title([.control, .fn]), "fn ⌃")
        XCTAssertEqual(Modifier.title([.command, .option, .control]), "⌃⌥⌘")
    }

    func testAFreshInstallTalksOnFnAndAnOlderOneKeepsItsShortcut() {
        XCTAssertEqual(TalkBindings.stored({ _ in nil }, hasStoredTalkShortcut: false), TalkBindings(main: .standard, second: .shortcut))
        XCTAssertEqual(TalkBindings.stored({ _ in nil }, hasStoredTalkShortcut: true), TalkBindings(main: .shortcut, second: .shortcut))
        for binding in [TalkBinding.shortcut, .modifiers([.fn, .shift])] {
            let data = try? JSONEncoder().encode(binding)
            for hasShortcut in [true, false] {
                XCTAssertEqual(TalkBindings.stored({ _ in data }, hasStoredTalkShortcut: hasShortcut), TalkBindings(main: binding, second: binding))
            }
        }
        XCTAssertEqual(TalkBindings.stored({ _ in Data("{".utf8) }, hasStoredTalkShortcut: false), TalkBindings(main: .standard, second: .shortcut),
                       "unreadable")
    }

    func testEachKeyIsSetOnItsOwn() {
        var bindings = TalkBindings(main: .standard, second: .shortcut)
        bindings[.second] = .modifiers([.fn, .shift])
        XCTAssertEqual(bindings, TalkBindings(main: .modifiers([.fn]), second: .modifiers([.fn, .shift])))
        XCTAssertEqual(bindings.chords, [.main: [.fn], .second: [.fn, .shift]])
        bindings[.main] = .shortcut
        XCTAssertEqual(bindings.chords, [.second: [.fn, .shift]])
    }
}

final class TalkChordsTests: XCTestCase {
    private static let shift: UInt16 = 56, fn = Modifier.fnKeyCode
    private let now = Date(timeIntervalSinceReferenceDate: 0)

    /// One flags-changed event per entry, as in `ModifierChordDetectorTests`; nil is a key going down.
    private func inputs(_ chords: [TalkKey: Set<Modifier>], _ steps: [(UInt16, Set<Modifier>)?]) -> [[TalkInput]] {
        var watched = TalkChords(chords)
        return steps.map { step in
            guard let (keyCode, modifiers) = step else { return watched.keyDown(at: now) }
            return watched.flagsChanged(keyCode: keyCode, modifiers: modifiers, at: now)
        }
    }

    func testShiftJoiningFnDropsTheTalkRecordingBeforeThePolishOneStarts() {
        let steps = inputs([.main: [.fn], .second: [.fn, .shift]],
                           [(Self.fn, [.fn]), (Self.shift, [.fn, .shift]), (Self.shift, [.fn]), (Self.fn, [])])
        XCTAssertEqual(steps, [[.keyDown(.main, at: now)],
                               [.pressedWithOtherKey(.main), .keyDown(.second, at: now)],
                               [.keyUp(.second, at: now)],
                               []])

        var machine = TalkKeyMachine(activation: .pushToTalk)
        let effects = steps.prefix(2).map { $0.flatMap { machine.handle($0) } }
        XCTAssertEqual(effects, [[.startRecording], [.discardRecording, .startRecording]])
        XCTAssertTrue(machine.willPolish, "the recording that goes on is the polish key's")
        XCTAssertEqual(steps[2].flatMap { machine.handle($0) }, [.stopAndTranscribe])
    }

    func testTheEndComesFirstWhicheverKeyIsTheBiggerChord() {
        let steps = inputs([.main: [.fn, .shift], .second: [.fn]], [(Self.fn, [.fn]), (Self.shift, [.fn, .shift])])
        XCTAssertEqual(steps, [[.keyDown(.second, at: now)], [.pressedWithOtherKey(.second), .keyDown(.main, at: now)]])
    }

    func testShiftThenFnStartsOnlyThePolishKey() {
        let steps = inputs([.main: [.fn], .second: [.fn, .shift]],
                           [(Self.shift, [.shift]), (Self.fn, [.fn, .shift]), (Self.fn, [.shift]), (Self.shift, [])])
        XCTAssertEqual(steps, [[], [.keyDown(.second, at: now)], [.keyUp(.second, at: now)], []])
    }

    func testAKeyDuringAChordCancelsOnlyTheKeyThatIsDown() {
        let steps = inputs([.main: [.fn], .second: [.fn, .shift]], [(Self.fn, [.fn]), nil, (Self.fn, [])])
        XCTAssertEqual(steps, [[.keyDown(.main, at: now)], [.pressedWithOtherKey(.main)], []])
    }

    func testNoChordsHearNothing() {
        XCTAssertEqual(inputs([:], [(Self.fn, [.fn]), nil, (Self.fn, [])]), [[], [], []])
    }
}

final class ModifierChordDetectorTests: XCTestCase {
    private static let control: UInt16 = 59, option: UInt16 = 58, command: UInt16 = 55, fn = Modifier.fnKeyCode

    /// One flags-changed event per entry: the key that changed and every modifier flag after it.
    private func events(_ chord: Set<Modifier>, _ steps: [(UInt16, Set<Modifier>)?]) -> [ChordEvent] {
        var detector = ModifierChordDetector(chord: chord)
        return steps.compactMap { step in
            guard let (keyCode, modifiers) = step else { return detector.keyDown() }
            return detector.flagsChanged(keyCode: keyCode, modifiers: modifiers)
        }
    }

    func testFnPressedAndReleased() {
        XCTAssertEqual(events([.fn], [(Self.fn, [.fn]), (Self.fn, [])]), [.down, .up])
    }

    func testTheChordFiresInEitherOrder() {
        let chord: Set<Modifier> = [.fn, .control]
        XCTAssertEqual(events(chord, [(Self.control, [.control]), (Self.fn, [.fn, .control]), (Self.fn, [.control]), (Self.control, [])]),
                       [.down, .up], "⌃ then fn")
        XCTAssertEqual(events(chord, [(Self.fn, [.fn]), (Self.control, [.fn, .control]), (Self.control, [.fn]), (Self.fn, [])]),
                       [.down, .up], "fn then ⌃")
    }

    func testAKeyDuringTheChordCancelsAndSwallowsTheRelease() {
        XCTAssertEqual(events([.fn], [(Self.fn, [.fn]), nil, nil, (Self.fn, [])]), [.down, .cancel], "fn ←")
        XCTAssertEqual(events([.fn], [(Self.fn, [.fn]), nil, (Self.fn, []), (Self.fn, [.fn]), (Self.fn, [])]),
                       [.down, .cancel, .down, .up], "the next press is a press again")
    }

    func testAModifierJoiningCancels() {
        XCTAssertEqual(events([.fn], [(Self.fn, [.fn]), (Self.command, [.fn, .command]), (Self.command, [.fn]), (Self.fn, [])]),
                       [.down, .cancel])
    }

    func testABiggerChordNeverFires() {
        XCTAssertEqual(events([.fn], [(Self.command, [.command]), (Self.fn, [.fn, .command]), (Self.command, [.fn]), (Self.fn, [])]),
                       [], "⌘ fn, then ⌘ let go first")
        XCTAssertEqual(events([.fn, .control], [(Self.control, [.control]), (Self.option, [.control, .option]),
                                                (Self.fn, [.fn, .control, .option]), (Self.option, [.fn, .control]), (Self.fn, [.control])]),
                       [])
    }

    /// Arrow and F-key events carry the fn flag with fn up; only the fn key's own events say where it is.
    func testTheFnFlagCountsOnlyOnTheFnKey() {
        XCTAssertEqual(events([.fn, .control], [(Self.control, [.control, .fn]), (Self.control, [])]), [])
        XCTAssertEqual(events([.fn], [(Self.control, [.control, .fn]), (Self.control, [.fn])]), [])
    }

    func testKeysWhileIdleDoNothing() {
        XCTAssertEqual(events([.fn], [nil, (Self.command, [.command]), nil, (Self.command, [])]), [])
    }
}

final class TalkKeyCaptureTests: XCTestCase {
    private static let control: UInt16 = 59, command: UInt16 = 55, fn = Modifier.fnKeyCode

    func testModifiersPressedTogetherAreCapturedOnRelease() {
        var capture = TalkKeyCapture()
        XCTAssertNil(capture.flagsChanged(keyCode: Self.fn, modifiers: [.fn]))
        XCTAssertNil(capture.flagsChanged(keyCode: Self.control, modifiers: [.fn, .control]))
        XCTAssertNil(capture.flagsChanged(keyCode: Self.fn, modifiers: [.control]), "the whole chord, not what is left")
        XCTAssertEqual(capture.flagsChanged(keyCode: Self.control, modifiers: []), .modifiers([.fn, .control]))
    }

    func testAKeyWithModifiersIsAShortcutAndItsReleaseIsNotAChord() {
        var capture = TalkKeyCapture()
        _ = capture.flagsChanged(keyCode: Self.command, modifiers: [.command])
        XCTAssertEqual(capture.keyDown(isEscape: false), .key)
        XCTAssertNil(capture.flagsChanged(keyCode: Self.command, modifiers: []))
    }

    func testAKeyWithFnIsRefusedAndFnAloneStillCapturesAfterIt() {
        var capture = TalkKeyCapture()
        _ = capture.flagsChanged(keyCode: Self.fn, modifiers: [.fn])
        XCTAssertEqual(capture.keyDown(isEscape: false), .keyWithFn)
        XCTAssertNil(capture.flagsChanged(keyCode: Self.fn, modifiers: []), "fn ← is not fn")
        _ = capture.flagsChanged(keyCode: Self.fn, modifiers: [.fn])
        XCTAssertEqual(capture.flagsChanged(keyCode: Self.fn, modifiers: []), .modifiers([.fn]))
    }

    func testEscAloneCancelsButEscWithAModifierIsAShortcut() {
        var capture = TalkKeyCapture()
        XCTAssertEqual(capture.keyDown(isEscape: true), .cancelled)
        _ = capture.flagsChanged(keyCode: Self.control, modifiers: [.control])
        XCTAssertEqual(capture.keyDown(isEscape: true), .key)
    }

    func testTheFnFlagOnAnArrowIsNotFn() {
        var capture = TalkKeyCapture()
        _ = capture.flagsChanged(keyCode: Self.command, modifiers: [.command, .fn])
        XCTAssertEqual(capture.keyDown(isEscape: false), .key)
    }
}
