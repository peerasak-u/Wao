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

    func testAFreshInstallGetsFnAndAnOlderOneKeepsItsShortcut() {
        XCTAssertEqual(TalkBinding.stored(nil, hasStoredShortcut: false), .standard)
        XCTAssertEqual(TalkBinding.stored(nil, hasStoredShortcut: true), .shortcut)
        for binding in [TalkBinding.shortcut, .modifiers([.fn, .shift])] {
            let data = try? JSONEncoder().encode(binding)
            XCTAssertEqual(TalkBinding.stored(data, hasStoredShortcut: true), binding)
            XCTAssertEqual(TalkBinding.stored(data, hasStoredShortcut: false), binding)
        }
        XCTAssertEqual(TalkBinding.stored(Data("{".utf8), hasStoredShortcut: false), .standard, "unreadable")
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
