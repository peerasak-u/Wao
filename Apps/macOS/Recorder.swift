import AVFoundation
import os
import WaoCore

/// The microphone, open only while recording, converted to the 16 kHz mono every recognizer takes.
final class Recorder: @unchecked Sendable {
    /// One engine between recordings. A new engine for each recording raced CoreAudio, which switches every new engine
    /// to the system default on a thread of its own while `start` switches it to the chosen microphone: after a few
    /// dozen recordings a switch failed, and the next one hung the app.
    private var engine: AVAudioEngine?
    /// The microphone `engine` was opened on; nil for the system default.
    private var engineDevice: AudioDeviceID?
    /// An engine keeps the input format of the device it first opened, so one that saw the hardware change between
    /// recordings is replaced at the next.
    private var engineChanged = false
    private var unwatchEngine: (() -> Void)?
    /// Ends the watch for the device going away.
    private var unwatch: (() -> Void)?
    private let lock = NSLock()
    private var samples: [Float] = []
    private static let log = Logger(subsystem: "com.peerasak.wao.mac", category: "microphone")

    /// Called on the audio thread with a 0...1 loudness.
    var onLevel: (@Sendable (Float) -> Void)?
    /// Called on the main queue when the device stops delivering, such as when it is unplugged mid-recording.
    var onInterrupted: (@MainActor () -> Void)?

    static var permission: AVAuthorizationStatus {
        #if DEBUG
        if fakeMic != nil { return .authorized }
        #endif
        return AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Records from `device`, or from the system's default input when nil.
    func start(device: AudioDeviceID?) throws {
        lock.withLock { samples = [] }
        #if DEBUG
        if let url = Self.fakeMic { return try startFakeMic(url) }
        #endif
        let engine = try engine(for: device)
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            discardEngine()
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "ไม่พบไมโครโฟน"])
        }
        let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(AudioFile.sampleRate), channels: 1, interleaved: false)!
        let converter = AVAudioConverter(from: inputFormat, to: target)!
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.receive(buffer, converter: converter, target: target)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            discardEngine()
            throw error
        }
        unwatch = watch(engine, device: device)
        let inUse = (device == nil ? AudioDevices.defaultInput() : Self.currentDevice(of: input)).flatMap(AudioDevices.name)
        let chosen = device.flatMap(AudioDevices.name) ?? "system default"
        Self.log.notice("Recording from \(inUse ?? "unknown", privacy: .public) (chosen: \(chosen, privacy: .public), \(Int(inputFormat.sampleRate)) Hz, \(inputFormat.channelCount) ch)")
    }

    /// The engine kept from the last recording, or a new one opened on `device`.
    private func engine(for device: AudioDeviceID?) throws -> AVAudioEngine {
        if let engine, engineDevice == device, !engineChanged { return engine }
        discardEngine()
        let engine = AVAudioEngine()
        if var device, let unit = engine.inputNode.audioUnit {
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                              &device, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                              userInfo: [NSLocalizedDescriptionKey: "เปลี่ยนไมโครโฟนไม่ได้ (\(status))"])
            }
        }
        // A running engine posts a change once as it settles on the device; it keeps running through that one.
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            if !engine.isRunning { self?.engineChanged = true }
        }
        unwatchEngine = { NotificationCenter.default.removeObserver(observer) }
        self.engine = engine
        engineDevice = device
        engineChanged = false
        return engine
    }

    private func discardEngine() {
        unwatchEngine?()
        unwatchEngine = nil
        engine = nil
        engineDevice = nil
    }

    /// Calls `onInterrupted` when the device is unplugged or the engine stops by itself. An engine posts a
    /// configuration change while it settles on a device it was switched to; it keeps running through that one.
    private func watch(_ engine: AVAudioEngine, device: AudioDeviceID?) -> () -> Void {
        let interrupted = { [weak self] in
            Self.log.notice("The microphone went away mid-recording")
            MainActor.assumeIsolated { self?.onInterrupted?() }
        }
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { _ in
            if !engine.isRunning { interrupted() }
        }
        guard let device else { return { NotificationCenter.default.removeObserver(observer) } }
        var address = AudioDevices.address(kAudioDevicePropertyDeviceIsAlive)
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
            if !AudioDevices.isAlive(device) { interrupted() }
        }
        AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
        return {
            NotificationCenter.default.removeObserver(observer)
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, listener)
        }
    }

    private static func currentDevice(of input: AVAudioInputNode) -> AudioDeviceID? {
        guard let unit = input.audioUnit else { return nil }
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &size)
        return status == noErr ? device : nil
    }

    /// The last `seconds` heard so far, and whether anything before them was cut off.
    func recent(seconds: Double) -> (samples: [Float], clipped: Bool) {
        lock.withLock {
            let window = Int(seconds * Double(AudioFile.sampleRate))
            return (Array(samples.suffix(window)), samples.count > window)
        }
    }

    /// Closes the microphone and hands over what it heard.
    func stop() -> [Float] {
        #if DEBUG
        if let fake {
            fake.timer.cancel()
            self.fake = nil
            lock.withLock { samples = [] }
            return fake.audio
        }
        #endif
        unwatch?()
        unwatch = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        return lock.withLock {
            Self.log.notice("Recorded \(Double(self.samples.count) / Double(AudioFile.sampleRate), format: .fixed(precision: 2)) s")
            defer { samples = [] }
            return samples
        }
    }

    private func receive(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, target: AVAudioFormat) {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, out.frameLength > 0 else { return }
        let chunk = UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))
        report(chunk)
        lock.withLock { samples.append(contentsOf: chunk) }
    }

    private func report(_ chunk: UnsafeBufferPointer<Float>) {
        var sum: Float = 0
        for x in chunk { sum += x * x }
        let rms = (sum / Float(max(chunk.count, 1))).squareRoot()
        let decibels = 20 * log10(max(rms, 1e-6))
        onLevel?(min(max((decibels + 50) / 45, 0), 1))
    }

    #if DEBUG
    /// `WAO_FAKE_MIC=<16 kHz mono wav>` stands in for the microphone, so the pipeline can be checked without one:
    /// every recording is that file. Its loudness and its previews play out in real time for the overlay.
    private static var fakeMic: URL? {
        ProcessInfo.processInfo.environment["WAO_FAKE_MIC"].map { URL(fileURLWithPath: $0) }
    }

    private var fake: (audio: [Float], timer: DispatchSourceTimer)?

    private func startFakeMic(_ url: URL) throws {
        let audio = try AudioFile.load16kMono(url)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "com.peerasak.wao.mac.fake-mic"))
        let step = AudioFile.sampleRate / 10
        var played = 0
        timer.setEventHandler { [weak self] in
            let end = min(played + step, audio.count)
            guard let self, played < end else { return }
            audio[played..<end].withUnsafeBufferPointer { self.report($0) }
            lock.withLock { self.samples.append(contentsOf: audio[played..<end]) }
            played = end
        }
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.resume()
        fake = (audio, timer)
    }
    #endif
}
