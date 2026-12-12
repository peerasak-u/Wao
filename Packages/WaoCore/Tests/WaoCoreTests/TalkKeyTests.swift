import WaoCore
import XCTest

final class TalkKeyTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func run(_ activation: TalkActivation, _ inputs: [TalkInput]) -> (TalkKeyMachine, [TalkEffect]) {
        var machine = TalkKeyMachine(activation: activation)
        let effects = inputs.flatMap { machine.handle($0) }
        return (machine, effects)
    }

    func testHoldOrToggleIsTheDefault() {
        XCTAssertEqual(TalkKeyMachine().activation, .holdOrToggle)
    }

    func testHoldOrToggleStopsALongHoldOnRelease() {
        let (machine, effects) = run(.holdOrToggle, [.keyDown(.main, at: t0), .keyUp(.main, at: t0 + 1.5)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    func testHoldOrToggleLatchesATapAndTheNextPressStops() {
        let (latched, started) = run(.holdOrToggle, [.keyDown(.main, at: t0), .keyUp(.main, at: t0 + 0.1)])
        XCTAssertEqual(started, [.startRecording])
        XCTAssertEqual(latched.phase, .latched(polish: false))
        XCTAssertTrue(latched.isRecording)

        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .keyUp(.main, at: t0 + 0.1), .keyDown(.main, at: t0 + 3), .keyUp(.main, at: t0 + 3.1),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    /// A microphone that takes seconds to open holds up the key's release; the hold is timed from when it opened.
    func testATapOnASlowMicrophoneStillLatches() {
        let (latched, started) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .recordingStarted(at: t0 + 5), .keyUp(.main, at: t0 + 5.05),
        ])
        XCTAssertEqual(started, [.startRecording])
        XCTAssertEqual(latched.phase, .latched(polish: false))

        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .recordingStarted(at: t0 + 5), .keyUp(.main, at: t0 + 7),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "held on after the microphone opened")
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    func testRecordingStartedChangesNothingOutsideAHold() {
        let (machine, effects) = run(.toggle, [.keyDown(.main, at: t0), .recordingStarted(at: t0 + 5), .keyUp(.main, at: t0 + 9)])
        XCTAssertEqual(effects, [.startRecording])
        XCTAssertEqual(machine.phase, .latched(polish: false))
    }

    func testAutoRepeatWhileHeldIsIgnored() {
        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .keyDown(.main, at: t0 + 0.5), .keyDown(.main, at: t0 + 0.6), .keyUp(.main, at: t0 + 2),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    func testPushToTalkRecordsOnlyWhileHeld() {
        let (machine, effects) = run(.pushToTalk, [.keyDown(.main, at: t0), .keyDown(.main, at: t0 + 0.05), .keyUp(.main, at: t0 + 0.1)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "even a short press stops on release")
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    func testToggleStartsAndStopsOnPresses() {
        let (latched, started) = run(.toggle, [.keyDown(.main, at: t0), .keyUp(.main, at: t0 + 2)])
        XCTAssertEqual(started, [.startRecording], "a long hold does not stop a toggle")
        XCTAssertEqual(latched.phase, .latched(polish: false))

        let (machine, effects) = run(.toggle, [.keyDown(.main, at: t0), .keyUp(.main, at: t0 + 2), .keyDown(.main, at: t0 + 4), .keyUp(.main, at: t0 + 4.1)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    func testCancelDiscardsTheRecordingInEveryMode() {
        for activation in TalkActivation.allCases {
            let (held, heldEffects) = run(activation, [.keyDown(.main, at: t0), .cancel])
            XCTAssertEqual(heldEffects, [.startRecording, .discardRecording], "\(activation)")
            XCTAssertEqual(held.phase, .idle)
            let (machine, effects) = run(activation, [.keyDown(.main, at: t0), .cancel, .keyUp(.main, at: t0 + 1)])
            XCTAssertEqual(effects, [.startRecording, .discardRecording], "the release after a cancel starts nothing")
            XCTAssertEqual(machine.phase, .idle)
        }
    }

    func testTheTalkKeyPressedWithAnotherKeyRecordsNothingInEveryMode() {
        for activation in TalkActivation.allCases {
            let (machine, effects) = run(activation, [
                .keyDown(.main, at: t0), .pressedWithOtherKey(.main), .keyUp(.main, at: t0 + 0.1),
            ])
            XCTAssertEqual(effects, [.startRecording, .discardRecording], "\(activation)")
            XCTAssertEqual(machine.phase, .idle)
            XCTAssertEqual(run(activation, [
                .keyDown(.main, at: t0), .pressedWithOtherKey(.main), .keyDown(.main, at: t0 + 1),
            ]).1, [.startRecording, .discardRecording, .startRecording], "the next press records")
        }
    }

    func testAnotherKeyAfterTheTalkKeyIsLetGoChangesNothing() {
        let (latched, latchedEffects) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .keyUp(.main, at: t0 + 0.1), .pressedWithOtherKey(.main),
        ])
        XCTAssertEqual(latchedEffects, [.startRecording], "typing while a tap records")
        XCTAssertEqual(latched.phase, .latched(polish: false))

        let (transcribing, effects) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .keyUp(.main, at: t0 + 2), .pressedWithOtherKey(.main),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(transcribing.phase, .transcribing(polish: false))
    }

    func testOnlyTheHeldKeyCanBeTurnedIntoAShortcut() {
        let (machine, effects) = run(.pushToTalk, [.keyDown(.second, at: t0), .pressedWithOtherKey(.main)])
        XCTAssertEqual(effects, [.startRecording])
        XCTAssertTrue(machine.isRecording)
    }

    func testNothingStartsUntilTheTranscriptionFinishes() {
        for activation in TalkActivation.allCases {
            var machine = TalkKeyMachine(activation: activation)
            _ = machine.handle(.toggle)
            XCTAssertEqual(machine.handle(.toggle), [.stopAndTranscribe])
            XCTAssertEqual(machine.handle(.keyDown(.main, at: t0)), [], "\(activation)")
            XCTAssertEqual(machine.handle(.cancel), [])
            XCTAssertEqual(machine.handle(.transcriptionFinished(text: "")), [])
            XCTAssertEqual(machine.phase, .idle)
            XCTAssertEqual(machine.handle(.keyDown(.main, at: t0 + 5)), [.startRecording])
        }
    }

    func testToggleFromOutsideTheKeyboardWorksInEveryMode() {
        for activation in TalkActivation.allCases {
            let (machine, effects) = run(activation, [.toggle, .toggle])
            XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "\(activation)")
            XCTAssertEqual(machine.phase, .transcribing(polish: false))
        }
    }

    func testAStrayReleaseOrFinishWhileIdleDoesNothing() {
        let (machine, effects) = run(.holdOrToggle, [.keyUp(.main, at: t0), .transcriptionFinished(text: "ก"), .polishFinished(.polished("ก")), .cancel])
        XCTAssertEqual(effects, [])
        XCTAssertEqual(machine.phase, .idle)
    }

    // MARK: Delivery

    func testATranscriptIsDeliveredOnceAsHeard() {
        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(.main, at: t0), .keyUp(.main, at: t0 + 2), .transcriptionFinished(text: "สวัสดี"),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe, .deliver("สวัสดี", notice: nil)])
        XCTAssertEqual(machine.phase, .idle)
    }

    func testNothingHeardDeliversNothing() {
        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(.second, at: t0), .keyUp(.second, at: t0 + 2), .transcriptionFinished(text: ""),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "no polisher for no text")
        XCTAssertEqual(machine.phase, .idle)
    }

    func testTheSecondKeyPolishesInEveryMode() {
        for activation in TalkActivation.allCases {
            var machine = TalkKeyMachine(activation: activation)
            XCTAssertEqual(machine.handle(.keyDown(.second, at: t0)), [.startRecording])
            XCTAssertTrue(machine.willPolish, "\(activation)")
            _ = machine.handle(.keyUp(.second, at: t0 + 2))
            if machine.isRecording { _ = machine.handle(.keyDown(.second, at: t0 + 3)) }
            XCTAssertEqual(machine.phase, .transcribing(polish: true), "\(activation)")
            XCTAssertEqual(machine.handle(.transcriptionFinished(text: "ข้อหนึ่งกินข้าว")), [.startPolishing(raw: "ข้อหนึ่งกินข้าว")])
            XCTAssertEqual(machine.phase, .polishing(raw: "ข้อหนึ่งกินข้าว"))
            XCTAssertEqual(machine.handle(.polishFinished(.polished("1. กินข้าว"))), [.deliver("1. กินข้าว", notice: nil)])
            XCTAssertEqual(machine.phase, .idle)
        }
    }

    func testAlwaysPolishSwapsTheKeys() {
        var machine = TalkKeyMachine(activation: .holdOrToggle, polishOnMainKey: true)
        _ = machine.handle(.keyDown(.main, at: t0))
        XCTAssertTrue(machine.willPolish, "the main key polishes")
        _ = machine.handle(.keyUp(.main, at: t0 + 2))
        XCTAssertEqual(machine.handle(.transcriptionFinished(text: "ก")), [.startPolishing(raw: "ก")])

        var raw = TalkKeyMachine(activation: .holdOrToggle, polishOnMainKey: true)
        _ = raw.handle(.keyDown(.second, at: t0))
        XCTAssertFalse(raw.willPolish, "the second key pastes as heard")
        _ = raw.handle(.keyUp(.second, at: t0 + 2))
        XCTAssertEqual(raw.handle(.transcriptionFinished(text: "ก")), [.deliver("ก", notice: nil)])
    }

    func testStoppingALatchedRecordingWithThePolishKeyPolishes() {
        for polishOnMainKey in [false, true] {
            let plain: TalkKey = polishOnMainKey ? .second : .main
            let polish: TalkKey = polishOnMainKey ? .main : .second
            var machine = TalkKeyMachine(activation: .holdOrToggle, polishOnMainKey: polishOnMainKey)
            _ = machine.handle(.keyDown(plain, at: t0))
            _ = machine.handle(.keyUp(plain, at: t0 + 0.1))
            XCTAssertEqual(machine.phase, .latched(polish: false))
            XCTAssertEqual(machine.handle(.keyDown(polish, at: t0 + 3)), [.stopAndTranscribe])
            XCTAssertEqual(machine.phase, .transcribing(polish: true), "polishOnMainKey \(polishOnMainKey)")
        }
    }

    func testStoppingWithThePlainKeyKeepsThePolishAskedForAtTheStart() {
        let (machine, effects) = run(.toggle, [.keyDown(.second, at: t0), .keyDown(.main, at: t0 + 3)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing(polish: true))
    }

    func testThePolishKeyPressedDuringAHoldAsksToPolish() {
        let (machine, effects) = run(.pushToTalk, [
            .keyDown(.main, at: t0), .keyDown(.second, at: t0 + 1), .keyUp(.second, at: t0 + 1.5), .keyUp(.main, at: t0 + 2),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "only the held key's release stops")
        XCTAssertEqual(machine.phase, .transcribing(polish: true))
    }

    func testTheMenuToggleNeverPolishes() {
        let (machine, effects) = run(.holdOrToggle, [.toggle, .toggle, .transcriptionFinished(text: "ก")])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe, .deliver("ก", notice: nil)])
        XCTAssertEqual(machine.phase, .idle)
    }

    func testAFallbackDeliversTheRawTextWithItsNotice() {
        for (outcome, notice) in [
            (PolishOutcome.fellBack(.timedOut), PolishNotice.timedOut),
            (.fellBack(.notConfigured), .needsSetup),
            (.fellBack(.failed(.badKey)), .failed(reason: "คีย์ API ไม่ถูกต้อง")),
            (.fellBack(.rejected(.languageChanged)), .failed(reason: "ผลลัพธ์ไม่ตรงกับที่พูด")),
        ] {
            let (machine, effects) = run(.holdOrToggle, [
                .keyDown(.second, at: t0), .keyUp(.second, at: t0 + 2),
                .transcriptionFinished(text: "กินข้าว"), .polishFinished(outcome),
            ])
            XCTAssertEqual(effects.last, .deliver("กินข้าว", notice: notice))
            XCTAssertEqual(machine.phase, .idle)
        }
    }

    func testEscWhilePolishingPastesTheRawTextAndALateAnswerIsIgnored() {
        var (machine, _) = run(.holdOrToggle, [
            .keyDown(.second, at: t0), .keyUp(.second, at: t0 + 2), .transcriptionFinished(text: "กินข้าว"),
        ])
        XCTAssertTrue(machine.wantsEscape)
        XCTAssertEqual(machine.handle(.cancel), [.cancelPolishing, .deliver("กินข้าว", notice: nil)])
        XCTAssertEqual(machine.phase, .idle)
        XCTAssertFalse(machine.wantsEscape)
        XCTAssertEqual(machine.handle(.polishFinished(.polished("1. กินข้าว"))), [], "a late answer pastes nothing")
        XCTAssertEqual(machine.handle(.polishFinished(.cancelled)), [])
        XCTAssertEqual(machine.phase, .idle)
    }

    func testEscWhileTranscribingForThePolisherSkipsIt() {
        var (machine, _) = run(.holdOrToggle, [.keyDown(.second, at: t0), .keyUp(.second, at: t0 + 2)])
        XCTAssertTrue(machine.wantsEscape)
        XCTAssertEqual(machine.handle(.cancel), [])
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
        XCTAssertFalse(machine.wantsEscape)
        XCTAssertEqual(machine.handle(.transcriptionFinished(text: "กินข้าว")), [.deliver("กินข้าว", notice: nil)])
    }

    func testEscBelongsToTheFrontAppWhileAPlainTranscriptionRuns() {
        var (machine, _) = run(.holdOrToggle, [.keyDown(.main, at: t0)])
        XCTAssertTrue(machine.wantsEscape, "recording")
        _ = machine.handle(.keyUp(.main, at: t0 + 2))
        XCTAssertFalse(machine.wantsEscape)
        XCTAssertEqual(machine.handle(.cancel), [])
        XCTAssertEqual(machine.phase, .transcribing(polish: false))
    }

    func testKeysWhilePolishingAreIgnored() {
        var (machine, _) = run(.toggle, [.keyDown(.second, at: t0), .keyDown(.second, at: t0 + 2), .transcriptionFinished(text: "ก")])
        for input in [TalkInput.keyDown(.main, at: t0 + 3), .keyUp(.main, at: t0 + 3.1), .keyDown(.second, at: t0 + 4),
                      .toggle, .recordingStarted(at: t0 + 5), .transcriptionFinished(text: "ข")] {
            XCTAssertEqual(machine.handle(input), [], "\(input)")
        }
        XCTAssertEqual(machine.phase, .polishing(raw: "ก"))
    }
}
