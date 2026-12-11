import AudioToolbox
import AVFoundation
import os
import WaoCore

/// The microphone, open only while recording, converted to the 16 kHz mono every recognizer takes.
///
/// It records through the HAL's input unit directly, not `AVAudioEngine`. Each new engine switches itself to a private
/// aggregate that follows the system default, on a thread of its own: when that raced the switch to the chosen
/// microphone, a recording failed and the next one hung the app, and an engine built after the default input changed
/// could spin the main thread for good. The unit here opens one real device, on the caller's thread, and nothing else.
final class Recorder: @unchecked Sendable {
    /// The input unit and the device it is open on, kept between recordings so the device is switched only when it
    /// changes.
    private var unit: AudioUnit?
    private var unitDevice: AudioDeviceID?
    /// Set when the device went away, changed rate or delivered nothing, so the next recording opens a new unit.
    private var unitSuspect = false
    /// What the unit's input callback renders into; kept until the unit is closed, so a callback never outlives it.
    private var capture: Capture?
    /// Hears the device of the current recording go away or change rate.
    private var watch: DeviceWatch?
    /// When the current recording started, and whether the device has delivered anything since.
    private var startedAt: ContinuousClock.Instant?
    private var delivered = false
    private let lock = NSLock()
    private var samples: [Float] = []
    private static let log = Logger(subsystem: "com.peerasak.wao.mac", category: "microphone")
    private static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(AudioFile.sampleRate),
                                              channels: 1, interleaved: false)!

    /// Called on the audio thread with a 0...1 loudness.
    var onLevel: (@Sendable (Float) -> Void)?
    /// Called on the main queue when the device stops delivering, such as when it is unplugged mid-recording.
    var onInterrupted: (@MainActor () -> Void)?

    deinit {
        watch?.stop()
        closeUnit()
    }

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
    func start(device chosen: AudioDeviceID?) throws {
        lock.withLock {
            samples = []
            delivered = false
        }
        #if DEBUG
        if let url = Self.fakeMic { return try startFakeMic(url) }
        #endif
        // The default is looked up at each recording, so a change of default reaches the next one.
        guard let device = chosen ?? AudioDevices.defaultInput() else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "ไม่พบไมโครโฟน"])
        }
        let unit = try unit(on: device)
        let format: AVAudioFormat
        do {
            format = try open(unit)
        } catch {
            closeUnit()
            throw error
        }
        startedAt = .now
        let watch = DeviceWatch(device: device) { [weak self] watch in self?.deviceChanged(watch) }
        watch.start()
        self.watch = watch
        let chosenName = chosen.flatMap(AudioDevices.name) ?? "system default"
        Self.log.notice("Recording from \(AudioDevices.name(device) ?? "unknown", privacy: .public) (chosen: \(chosenName, privacy: .public), \(Int(format.sampleRate)) Hz, \(format.channelCount) ch)")
    }

    /// The unit kept from the last recording while it is open on `device`, or a new one.
    private func unit(on device: AudioDeviceID) throws -> AudioUnit {
        if let unit, unitDevice == device, !unitSuspect { return unit }
        closeUnit()
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        var created: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &description),
              AudioComponentInstanceNew(component, &created) == noErr, let unit = created else {
            throw Self.failure("เปิดไมโครโฟนไม่ได้", status: kAudioUnitErr_FailedInitialization)
        }
        do {
            // Input on, output off, before the device: the unit then opens the device for input.
            var on: UInt32 = 1
            var off: UInt32 = 0
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                                                &on, UInt32(MemoryLayout<UInt32>.size)), "เปิดไมโครโฟนไม่ได้")
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                                                &off, UInt32(MemoryLayout<UInt32>.size)), "เปิดไมโครโฟนไม่ได้")
            var device = device
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                                &device, UInt32(MemoryLayout<AudioDeviceID>.size)), "เปลี่ยนไมโครโฟนไม่ได้")
        } catch {
            AudioComponentInstanceDispose(unit)
            throw error
        }
        self.unit = unit
        unitDevice = device
        unitSuspect = false
        return unit
    }

    /// Sets the unit up for the device's format as it is now, which can change between recordings, and starts it.
    private func open(_ unit: AudioUnit) throws -> AVAudioFormat {
        AudioUnitUninitialize(unit)
        var device = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try Self.check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &device, &size),
                       "อ่านรูปแบบเสียงของไมโครโฟนไม่ได้")
        // The unit converts samples and channels but not the rate: the converter below takes it to 16 kHz.
        guard device.mSampleRate > 0, device.mChannelsPerFrame > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: device.mSampleRate,
                                         channels: device.mChannelsPerFrame, interleaved: false),
              let converter = AVAudioConverter(from: format, to: Self.target) else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "ไม่พบไมโครโฟน"])
        }
        var client = format.streamDescription.pointee
        try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
                                            &client, size), "ตั้งรูปแบบเสียงของไมโครโฟนไม่ได้")
        var slice: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        AudioUnitGetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &slice, &size)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(slice, 4096)) else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "ไม่พบไมโครโฟน"])
        }
        let capture = Capture(unit: unit, buffer: buffer) { [weak self] buffer in
            self?.receive(buffer, converter: converter)
        }
        var callback = AURenderCallbackStruct(inputProc: Capture.inputProc,
                                              inputProcRefCon: Unmanaged.passUnretained(capture).toOpaque())
        try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                                            &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)),
                       "เปิดไมโครโฟนไม่ได้")
        // The unit is stopped and uninitialized: no callback runs that could still hold the capture it replaces.
        self.capture = capture
        try Self.check(AudioUnitInitialize(unit), "เปิดไมโครโฟนไม่ได้")
        try Self.check(AudioOutputUnitStart(unit), "เปิดไมโครโฟนไม่ได้")
        return format
    }

    private func closeUnit() {
        if let unit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        unit = nil
        unitDevice = nil
        capture = nil
    }

    /// The device went away or changed its rate mid-recording: what it heard is kept, and the next recording opens it
    /// anew.
    private func deviceChanged(_ watch: DeviceWatch) {
        guard watch === self.watch, startedAt != nil else { return }
        if AudioDevices.isAlive(watch.device) {
            Self.log.notice("The microphone changed its rate mid-recording")
        } else {
            Self.log.notice("The microphone went away mid-recording")
        }
        unitSuspect = true
        MainActor.assumeIsolated { onInterrupted?() }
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
        watch?.stop()
        if let unit {
            // Returns once the device has stopped calling back, and lets the device go: the microphone light goes out.
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
        }
        // Half a second without a sound may be a stuck device; it is opened anew next time.
        if let startedAt, ContinuousClock.now - startedAt > .milliseconds(500), !lock.withLock({ delivered }) {
            Self.log.notice("The microphone delivered nothing; the next recording opens it anew")
            unitSuspect = true
        }
        startedAt = nil
        return lock.withLock {
            Self.log.notice("Recorded \(Double(self.samples.count) / Double(AudioFile.sampleRate), format: .fixed(precision: 2)) s")
            defer { samples = [] }
            return samples
        }
    }

    private func receive(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter) {
        let target = Self.target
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
        lock.withLock {
            delivered = true
            samples.append(contentsOf: chunk)
        }
    }

    private func report(_ chunk: UnsafeBufferPointer<Float>) {
        var sum: Float = 0
        for x in chunk { sum += x * x }
        let rms = (sum / Float(max(chunk.count, 1))).squareRoot()
        let decibels = 20 * log10(max(rms, 1e-6))
        onLevel?(min(max((decibels + 50) / 45, 0), 1))
    }

    private static func check(_ status: OSStatus, _ reason: String) throws {
        guard status != noErr else { return }
        throw failure(reason, status: status)
    }

    private static func failure(_ reason: String, status: OSStatus) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "\(reason) (\(status))"])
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

/// What the input callback needs, on the audio thread: the unit to pull the samples from and a buffer to pull them
/// into, both made before the unit starts.
private final class Capture: @unchecked Sendable {
    let unit: AudioUnit
    let buffer: AVAudioPCMBuffer
    let deliver: (AVAudioPCMBuffer) -> Void

    init(unit: AudioUnit, buffer: AVAudioPCMBuffer, deliver: @escaping (AVAudioPCMBuffer) -> Void) {
        self.unit = unit
        self.buffer = buffer
        self.deliver = deliver
    }

    static let inputProc: AURenderCallback = { refCon, flags, timestamp, bus, frames, _ in
        Unmanaged<Capture>.fromOpaque(refCon).takeUnretainedValue().render(flags, timestamp, bus, frames)
    }

    private func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ timestamp: UnsafePointer<AudioTimeStamp>,
                        _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        guard frames <= buffer.frameCapacity else { return kAudioUnitErr_TooManyFramesToProcess }
        // The buffer list's byte sizes follow `frameLength`, so it is set first.
        buffer.frameLength = frames
        let status = AudioUnitRender(unit, flags, timestamp, bus, frames, buffer.mutableAudioBufferList)
        guard status == noErr else { return status }
        deliver(buffer)
        return noErr
    }
}

/// Listens to a device through CoreAudio's function-and-pointer listeners: a listener block added from Swift is not
/// the one a removal from Swift finds, so it would go on firing for good.
private final class DeviceWatch: @unchecked Sendable {
    let device: AudioDeviceID
    private let changed: @MainActor (DeviceWatch) -> Void
    private var addresses = [AudioDevices.address(kAudioDevicePropertyDeviceIsAlive),
                             AudioDevices.address(kAudioDevicePropertyNominalSampleRate)]
    private var listening = false

    init(device: AudioDeviceID, changed: @escaping @MainActor (DeviceWatch) -> Void) {
        self.device = device
        self.changed = changed
    }

    func start() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        for index in addresses.indices {
            AudioObjectAddPropertyListener(device, &addresses[index], Self.proc, me)
        }
        listening = true
    }

    /// The owner keeps the watch until the next recording replaces it, so a call already under way finds it alive.
    func stop() {
        guard listening else { return }
        listening = false
        let me = Unmanaged.passUnretained(self).toOpaque()
        for index in addresses.indices {
            AudioObjectRemovePropertyListener(device, &addresses[index], Self.proc, me)
        }
    }

    /// Called on a CoreAudio thread.
    private static let proc: AudioObjectPropertyListenerProc = { _, _, _, data in
        guard let data else { return noErr }
        let watch = Unmanaged<DeviceWatch>.fromOpaque(data).takeUnretainedValue()
        DispatchQueue.main.async { MainActor.assumeIsolated { watch.changed(watch) } }
        return noErr
    }
}
