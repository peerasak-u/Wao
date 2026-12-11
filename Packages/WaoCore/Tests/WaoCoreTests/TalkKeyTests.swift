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
        let (machine, effects) = run(.holdOrToggle, [.keyDown(at: t0), .keyUp(at: t0 + 1.5)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing)
    }

    func testHoldOrToggleLatchesATapAndTheNextPressStops() {
        let (latched, started) = run(.holdOrToggle, [.keyDown(at: t0), .keyUp(at: t0 + 0.1)])
        XCTAssertEqual(started, [.startRecording])
        XCTAssertEqual(latched.phase, .latched)
        XCTAssertTrue(latched.isRecording)

        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(at: t0), .keyUp(at: t0 + 0.1), .keyDown(at: t0 + 3), .keyUp(at: t0 + 3.1),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing)
    }

    /// A microphone that takes seconds to open holds up the key's release; the hold is timed from when it opened.
    func testATapOnASlowMicrophoneStillLatches() {
        let (latched, started) = run(.holdOrToggle, [
            .keyDown(at: t0), .recordingStarted(at: t0 + 5), .keyUp(at: t0 + 5.05),
        ])
        XCTAssertEqual(started, [.startRecording])
        XCTAssertEqual(latched.phase, .latched)

        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(at: t0), .recordingStarted(at: t0 + 5), .keyUp(at: t0 + 7),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "held on after the microphone opened")
        XCTAssertEqual(machine.phase, .transcribing)
    }

    func testRecordingStartedChangesNothingOutsideAHold() {
        let (machine, effects) = run(.toggle, [.keyDown(at: t0), .recordingStarted(at: t0 + 5), .keyUp(at: t0 + 9)])
        XCTAssertEqual(effects, [.startRecording])
        XCTAssertEqual(machine.phase, .latched)
    }

    func testAutoRepeatWhileHeldIsIgnored() {
        let (machine, effects) = run(.holdOrToggle, [
            .keyDown(at: t0), .keyDown(at: t0 + 0.5), .keyDown(at: t0 + 0.6), .keyUp(at: t0 + 2),
        ])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing)
    }

    func testPushToTalkRecordsOnlyWhileHeld() {
        let (machine, effects) = run(.pushToTalk, [.keyDown(at: t0), .keyDown(at: t0 + 0.05), .keyUp(at: t0 + 0.1)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "even a short press stops on release")
        XCTAssertEqual(machine.phase, .transcribing)
    }

    func testToggleStartsAndStopsOnPresses() {
        let (latched, started) = run(.toggle, [.keyDown(at: t0), .keyUp(at: t0 + 2)])
        XCTAssertEqual(started, [.startRecording], "a long hold does not stop a toggle")
        XCTAssertEqual(latched.phase, .latched)

        let (machine, effects) = run(.toggle, [.keyDown(at: t0), .keyUp(at: t0 + 2), .keyDown(at: t0 + 4), .keyUp(at: t0 + 4.1)])
        XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe])
        XCTAssertEqual(machine.phase, .transcribing)
    }

    func testCancelDiscardsTheRecordingInEveryMode() {
        for activation in TalkActivation.allCases {
            let (held, heldEffects) = run(activation, [.keyDown(at: t0), .cancel])
            XCTAssertEqual(heldEffects, [.startRecording, .discardRecording], "\(activation)")
            XCTAssertEqual(held.phase, .idle)
            let (machine, effects) = run(activation, [.keyDown(at: t0), .cancel, .keyUp(at: t0 + 1)])
            XCTAssertEqual(effects, [.startRecording, .discardRecording], "the release after a cancel starts nothing")
            XCTAssertEqual(machine.phase, .idle)
        }
    }

    func testNothingStartsUntilTheTranscriptionFinishes() {
        for activation in TalkActivation.allCases {
            var machine = TalkKeyMachine(activation: activation)
            _ = machine.handle(.toggle)
            XCTAssertEqual(machine.handle(.toggle), [.stopAndTranscribe])
            XCTAssertEqual(machine.handle(.keyDown(at: t0)), [], "\(activation)")
            XCTAssertEqual(machine.handle(.cancel), [])
            XCTAssertEqual(machine.handle(.transcriptionFinished), [])
            XCTAssertEqual(machine.phase, .idle)
            XCTAssertEqual(machine.handle(.keyDown(at: t0 + 5)), [.startRecording])
        }
    }

    func testToggleFromOutsideTheKeyboardWorksInEveryMode() {
        for activation in TalkActivation.allCases {
            let (machine, effects) = run(activation, [.toggle, .toggle])
            XCTAssertEqual(effects, [.startRecording, .stopAndTranscribe], "\(activation)")
            XCTAssertEqual(machine.phase, .transcribing)
        }
    }

    func testAStrayReleaseOrFinishWhileIdleDoesNothing() {
        let (machine, effects) = run(.holdOrToggle, [.keyUp(at: t0), .transcriptionFinished, .cancel])
        XCTAssertEqual(effects, [])
        XCTAssertEqual(machine.phase, .idle)
    }
}
