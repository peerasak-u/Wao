import AVFoundation
import Observation
import WaoCore

/// Records a few seconds and plays them back, in memory, so the user can hear what dictation hears.
@MainActor @Observable
final class MicrophoneTest {
    enum Phase: Equatable {
        case idle
        case recording(since: Date)
        case playing
    }

    static let length: TimeInterval = 10

    private(set) var phase = Phase.idle
    /// The microphone's loudness while recording, 0...1.
    private(set) var level: Float = 0
    private(set) var error: String?

    @ObservationIgnored private var recorder = Recorder()
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var player: (engine: AVAudioEngine, node: AVAudioPlayerNode)?

    init() {
        listen(to: recorder)
    }

    /// Only the recorder in use is heard: one set aside can still call back.
    private func listen(to recorder: Recorder) {
        recorder.onLevel = { [weak self, weak recorder] level in
            Task { @MainActor in
                guard let self, self.recorder === recorder else { return }
                self.level = level
            }
        }
        // Ends the recording, not a playback that has started since.
        recorder.onInterrupted = { [weak self, weak recorder] in
            guard let self, self.recorder === recorder, case .recording = phase else { return }
            stop()
        }
    }

    func record(from device: AudioDeviceID?) {
        guard phase == .idle else { return }
        // One that CoreAudio left hanging is set aside for good.
        if recorder.isWedged {
            recorder = Recorder()
            listen(to: recorder)
        }
        do {
            try recorder.start(device: device)
        } catch {
            self.error = "เปิดไมโครโฟนไม่สำเร็จ: \(error.localizedDescription)"
            return
        }
        error = nil
        phase = .recording(since: .now)
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.length))
            if !Task.isCancelled { self?.stop() }
        }
    }

    /// Ends the recording early and plays what it heard, or ends the playback.
    func stop() {
        deadline?.cancel()
        switch phase {
        case .recording:
            level = 0
            play(recorder.stop())
        case .playing:
            endPlayback()
        case .idle:
            break
        }
    }

    /// Leaves nothing open, for when the pane goes away.
    func cancel() {
        deadline?.cancel()
        if case .recording = phase { _ = recorder.stop() }
        level = 0
        endPlayback()
    }

    private func play(_ samples: [Float]) {
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(AudioFile.sampleRate), channels: 1)!
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else {
            phase = .idle
            return
        }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            self.error = "เล่นเสียงไม่สำเร็จ: \(error.localizedDescription)"
            phase = .idle
            return
        }
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                if self?.player?.node === node { self?.endPlayback() }
            }
        }
        node.play()
        player = (engine, node)
        phase = .playing
    }

    private func endPlayback() {
        player?.node.stop()
        player?.engine.stop()
        player = nil
        phase = .idle
    }
}
