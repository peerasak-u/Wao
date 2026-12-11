import AudioToolbox
import AVFoundation
import os
import WaoCore

/// The microphone, running only while recording, converted to the 16 kHz mono every recognizer takes.
///
/// It records through the HAL's input unit directly, not `AVAudioEngine`. Each new engine switches itself to a private
/// aggregate that follows the system default, on a thread of its own: when that raced the switch to the chosen
/// microphone, a recording failed and the next one hung the app, and an engine built after the default input changed
/// could spin the main thread for good. The unit here opens one real device and nothing else.
///
/// The audio thread only copies what the device hands over, mixed to mono, into a ring; `queue` drains it every
/// `drainEvery`, converts it to 16 kHz and keeps it.
///
/// Every call into CoreAudio runs on `control`, and the caller waits for it only so long: a device plugged in at the
/// wrong moment can keep the audio daemon from answering for many seconds, and the app must not freeze with it. A
/// recorder that did not answer in time is set aside (`isWedged`): what it was doing is undone once CoreAudio answers,
/// and its owner makes a new one.
final class Recorder: @unchecked Sendable {
    /// The input unit and the device it is open on, kept between recordings so the device is switched only when it
    /// changes.
    private var unit: AudioUnit?
    private var unitDevice: AudioDeviceID?
    /// Set when the device went away, failed or delivered nothing, so the next recording opens a new unit.
    private var unitSuspect = false
    /// Hears the device of the current recording go away or change rate. Kept until the next recording replaces it,
    /// so a notification already under way finds it alive.
    private var watch: DeviceWatch?
    /// When the current recording started.
    private var startedAt: ContinuousClock.Instant?
    /// Reopenings of the unit in the current recording, for a device that changed rate while it recorded.
    private var reopened = 0

    /// Where everything above is touched.
    private let control = DispatchQueue(label: "com.peerasak.wao.mac.recorder.control", qos: .userInitiated)
    /// On the caller's thread: a call into CoreAudio did not come back in time, so this recorder takes no more.
    private(set) var isWedged = false
    /// Counts recordings started and stopped, so a notice from one that has ended reaches no one.
    private let generation = OSAllocatedUnfairLock(initialState: 0)

    private let queue = DispatchQueue(label: "com.peerasak.wao.mac.recorder", qos: .userInitiated)
    /// On `queue` only: what the unit's callback writes into, the converter for its rate, and the drain timer.
    private var capture: Capture?
    private var converter: AVAudioConverter?
    private var drainTimer: DispatchSourceTimer?

    private let lock = NSLock()
    private var samples: [Float] = []
    /// Whether the device has delivered anything since the recording started.
    private var delivered = false

    private static let drainEvery: DispatchTimeInterval = .milliseconds(40)
    /// Starting can take a while: an iPhone used as a microphone took almost 6 s the first time. Stopping is quick.
    private static let startTimeout: DispatchTimeInterval = .seconds(10)
    private static let stopTimeout: DispatchTimeInterval = .seconds(2)
    private static let log = Logger(subsystem: "com.peerasak.wao.mac", category: "microphone")
    private static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(AudioFile.sampleRate),
                                              channels: 1, interleaved: false)!

    /// Called off the main thread with a 0...1 loudness, about 25 times a second. It must not call `stop`, which waits for
    /// the thread it is called on.
    var onLevel: (@Sendable (Float) -> Void)?
    /// Called on the main queue when the device stops delivering, such as when it is unplugged mid-recording.
    var onInterrupted: (@MainActor () -> Void)?

    deinit {
        // Not through `queue`, where the last reference can go, in the timer; and not here, since CoreAudio can stall.
        drainTimer?.cancel()
        #if DEBUG
        fake?.timer.cancel()
        #endif
        let unit = unit
        let watch = watch
        let capture = capture
        DispatchQueue.global(qos: .utility).async {
            watch?.stop()
            if let unit {
                AudioOutputUnitStop(unit)
                AudioUnitUninitialize(unit)
                AudioComponentInstanceDispose(unit)
            }
            // The unit's callback used it until the unit stopped; a notification under way may still reach the watch.
            withExtendedLifetime(capture) {}
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { withExtendedLifetime(watch) {} }
        }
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
        guard !isWedged else { throw Self.failure(Self.notAnswering, status: nil) }
        try onControl(waiting: Self.startTimeout) { try self.startNow(device: chosen) }
    }

    /// Closes the microphone and hands over what it heard.
    func stop() -> [Float] {
        if !isWedged, let heard = try? onControl(waiting: Self.stopTimeout, { self.stopNow() }) {
            return heard
        }
        // What was heard before the device stopped answering.
        return lock.withLock {
            defer { samples = [] }
            return samples
        }
    }

    private static let notAnswering = "ไมโครโฟนไม่ตอบสนอง"

    /// Runs `work` on `control`, waiting at most `timeout` for it.
    private func onControl<T>(waiting timeout: DispatchTimeInterval, _ work: @escaping () throws -> T) throws -> T {
        let done = DispatchSemaphore(value: 0)
        let outcome = Outcome<T>()
        control.async {
            outcome.result = Result(catching: work)
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success, let result = outcome.result else {
            isWedged = true
            Self.log.error("CoreAudio did not answer in time; this recorder is set aside")
            // Runs once the stuck call comes back: a start that finished late would otherwise record with no one to
            // stop it.
            control.async { self.giveUp() }
            throw Self.failure(Self.notAnswering, status: nil)
        }
        return try result.get()
    }

    /// On `control`, after a call that did not come back in time: closes everything, for good.
    private func giveUp() {
        generation.withLock { $0 += 1 }
        #if DEBUG
        fake?.timer.cancel()
        fake = nil
        #endif
        retire(watch)
        watch = nil
        closeUnit()
        stopDraining()
        startedAt = nil
        Self.log.notice("The set-aside recorder has closed the microphone")
    }

    private func startNow(device chosen: AudioDeviceID?) throws {
        generation.withLock { $0 += 1 }
        lock.withLock {
            samples = []
            delivered = false
        }
        #if DEBUG
        if let url = Self.fakeMic { return try startFakeMic(url) }
        #endif
        retire(watch)
        watch = nil
        // The default is looked up at each recording, so a change of default reaches the next one.
        guard let device = chosen ?? AudioDevices.defaultInput() else {
            throw Self.failure("ไม่พบไมโครโฟน", status: nil)
        }
        // Listening before the format is read: a change while the unit starts is heard too.
        let watch = DeviceWatch(device: device) { [weak self] watch in
            self?.control.async { self?.deviceChanged(watch) }
        }
        watch.start()
        self.watch = watch
        let format: (rate: Double, channels: Int)
        do {
            format = try begin(on: device)
        } catch {
            watch.stop()
            stopDraining()
            throw error
        }
        startedAt = .now
        reopened = 0
        let chosenName = chosen.flatMap(AudioDevices.name) ?? "system default"
        Self.log.notice("Recording from \(AudioDevices.name(device) ?? "unknown", privacy: .public) (chosen: \(chosenName, privacy: .public), \(Int(format.rate)) Hz, \(format.channels) ch)")
    }

    /// Opens and starts a unit on `device`. A kept unit that fails is replaced by a new one once.
    private func begin(on device: AudioDeviceID) throws -> (rate: Double, channels: Int) {
        let kept = unit != nil && unitDevice == device && !unitSuspect
        do {
            return try open(unit(on: device), device: device)
        } catch where kept {
            Self.log.notice("The kept microphone unit failed to start (\(error.localizedDescription, privacy: .public)); opening a new one")
            closeUnit()
        } catch {
            closeUnit()
            throw error
        }
        do {
            return try open(unit(on: device), device: device)
        } catch {
            closeUnit()
            throw error
        }
    }

    /// The unit kept from the last recording while it is open on `device`, or a new one.
    private func unit(on device: AudioDeviceID) throws -> AudioUnit {
        if let unit, unitDevice == device, !unitSuspect { return unit }
        closeUnit()
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else {
            throw Self.failure("ไม่พบตัวรับเสียงของระบบ", status: nil)
        }
        var created: AudioUnit?
        let status = AudioComponentInstanceNew(component, &created)
        guard status == noErr, let unit = created else { throw Self.failure("สร้างตัวรับเสียงไม่ได้", status: status) }
        do {
            // Input on, output off, before the device: the unit then opens the device for input.
            var on: UInt32 = 1
            var off: UInt32 = 0
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                                                &on, UInt32(MemoryLayout<UInt32>.size)), "เปิดรับเสียงไม่ได้")
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                                                &off, UInt32(MemoryLayout<UInt32>.size)), "เปิดรับเสียงไม่ได้")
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
    private func open(_ unit: AudioUnit, device: AudioDeviceID) throws -> (rate: Double, channels: Int) {
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        var hardware = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try Self.check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hardware, &size),
                       "อ่านรูปแบบเสียงของไมโครโฟนไม่ได้")
        // The device's own rate: the unit converts samples and channels but not the rate.
        let rate = Self.nominalRate(of: device) ?? hardware.mSampleRate
        let channels = Int(hardware.mChannelsPerFrame)
        guard rate > 0, channels > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: mono, to: Self.target) else {
            throw Self.failure("อ่านรูปแบบเสียงของไมโครโฟนไม่ได้", status: nil)
        }
        // Built by hand: AVAudioFormat has none for more than two channels without a layout.
        var client = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32, mReserved: 0)
        try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &client, size),
                       "ตั้งรูปแบบเสียงของไมโครโฟนไม่ได้")
        // As many frames as the device may hand over at once, set before the unit sizes itself at initialization.
        var slice = UInt32(max(4096, Self.largestBuffer(of: device)))
        try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
                                            &slice, UInt32(MemoryLayout<UInt32>.size)), "เปิดรับเสียงไม่ได้")
        let capture = Capture(unit: unit, channels: channels, slice: Int(slice), ring: Int(rate) * 2)
        var callback = AURenderCallbackStruct(inputProc: Capture.inputProc,
                                              inputProcRefCon: Unmanaged.passUnretained(capture).toOpaque())
        try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                                            &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)),
                       "เปิดรับเสียงไม่ได้")
        // The unit is stopped: no callback runs that could still use the capture it replaces. What that one still
        // holds is kept first.
        queue.sync {
            drain()
            self.capture = capture
            self.converter = converter
            if drainTimer == nil {
                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now() + Self.drainEvery, repeating: Self.drainEvery)
                timer.setEventHandler { [weak self] in self?.drain() }
                timer.resume()
                drainTimer = timer
            }
        }
        try Self.check(AudioUnitInitialize(unit), "เริ่มไมโครโฟนไม่ได้")
        try Self.check(AudioOutputUnitStart(unit), "เริ่มไมโครโฟนไม่ได้")
        return (rate, channels)
    }

    private func closeUnit() {
        if let unit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        unit = nil
        unitDevice = nil
    }

    /// On `control`. A device that went away ends the recording, keeping what it heard; one that changed its rate, as a
    /// Bluetooth headset does when its microphone opens, is reopened at the new rate and goes on.
    private func deviceChanged(_ watch: DeviceWatch) {
        guard watch === self.watch, startedAt != nil else { return }
        if AudioDevices.isAlive(watch.device), let unit, reopened < 3 {
            reopened += 1
            Self.log.notice("The microphone changed its rate mid-recording; reopening it")
            do {
                _ = try open(unit, device: watch.device)
                return
            } catch {
                Self.log.notice("Reopening the microphone failed: \(error.localizedDescription, privacy: .public)")
            }
        } else {
            Self.log.notice("The microphone went away mid-recording")
        }
        unitSuspect = true
        let recording = generation.withLock { $0 }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                // Not if that recording has stopped meanwhile, and another may have started.
                guard let self, self.generation.withLock({ $0 }) == recording else { return }
                self.onInterrupted?()
            }
        }
    }

    /// The last `seconds` heard so far, and whether anything before them was cut off.
    func recent(seconds: Double) -> (samples: [Float], clipped: Bool) {
        lock.withLock {
            let window = Int(seconds * Double(AudioFile.sampleRate))
            return (Array(samples.suffix(window)), samples.count > window)
        }
    }

    private func stopNow() -> [Float] {
        generation.withLock { $0 += 1 }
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
        let (failures, dropped) = queue.sync {
            drain()
            return capture?.takeTrouble() ?? (0, 0)
        }
        stopDraining()
        if dropped > 0 {
            Self.log.error("Lost \(dropped) frames the recorder did not drain in time")
        }
        if failures > 0 {
            Self.log.notice("The microphone failed \(failures) times while recording; the next recording opens it anew")
            unitSuspect = true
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

    private func stopDraining() {
        queue.sync {
            drainTimer?.cancel()
            drainTimer = nil
        }
    }

    /// Keeps a stopped watch a moment longer: CoreAudio holds it unretained, and a notification can still be on its way.
    private func retire(_ watch: DeviceWatch?) {
        guard let watch else { return }
        watch.stop()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { withExtendedLifetime(watch) {} }
    }

    /// On `queue`: takes what the audio thread has written since the last drain, at 16 kHz.
    private func drain() {
        guard let capture, let converter, let input = capture.take(as: converter.inputFormat) else { return }
        let target = Self.target
        let capacity = AVAudioFrameCount(Double(input.frameLength) * target.sampleRate / input.format.sampleRate) + 16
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
            return input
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

    private static func nominalRate(of device: AudioDeviceID) -> Double? {
        var address = AudioDevices.address(kAudioDevicePropertyNominalSampleRate)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
        return status == noErr && rate > 0 ? rate : nil
    }

    private static func largestBuffer(of device: AudioDeviceID) -> Int {
        var address = AudioDevices.address(kAudioDevicePropertyBufferFrameSizeRange)
        var range = AudioValueRange()
        var size = UInt32(MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &range) == noErr else { return 0 }
        return Int(range.mMaximum)
    }

    private static func check(_ status: OSStatus, _ reason: String) throws {
        guard status != noErr else { return }
        throw failure(reason, status: status)
    }

    private static func failure(_ reason: String, status: OSStatus?) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status ?? 0),
                userInfo: [NSLocalizedDescriptionKey: status.map { "\(reason) (\($0))" } ?? reason])
    }

    #if DEBUG
    /// `WAO_FAKE_MIC=<16 kHz mono wav>` stands in for the microphone, so the pipeline can be checked without one:
    /// every recording is that file. Its loudness and its previews play out in real time for the overlay.
    private static var fakeMic: URL? {
        ProcessInfo.processInfo.environment["WAO_FAKE_MIC"].map { URL(fileURLWithPath: $0) }
    }

    private var fake: (audio: [Float], timer: DispatchSourceTimer)?

    private func startFakeMic(_ url: URL) throws {
        fake?.timer.cancel()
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

private final class Outcome<T>: @unchecked Sendable {
    var result: Result<T, Error>?
}

/// Between the audio thread and the recorder's queue. On the audio thread it renders the device's channels into
/// buffers made beforehand, mixes them to mono and copies that into a ring, under a lock held only for the copy; it
/// allocates nothing.
private final class Capture: @unchecked Sendable {
    private struct Ring {
        var written = 0
        var read = 0
        var failures = 0
        /// Frames written over before they were drained.
        var dropped = 0
    }

    private let unit: AudioUnit
    private let channels: Int
    private let slice: Int
    private let buffers: UnsafeMutableAudioBufferListPointer
    private let mono: UnsafeMutablePointer<Float>
    private let ring: UnsafeMutablePointer<Float>
    private let ringSize: Int
    private let state = OSAllocatedUnfairLock(initialState: Ring())

    init(unit: AudioUnit, channels: Int, slice: Int, ring ringSize: Int) {
        self.unit = unit
        self.channels = channels
        self.slice = slice
        self.ringSize = ringSize
        buffers = AudioBufferList.allocate(maximumBuffers: channels)
        for index in 0..<channels {
            buffers[index] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(slice * 4),
                                         mData: UnsafeMutableRawPointer(UnsafeMutablePointer<Float>.allocate(capacity: slice)))
        }
        mono = .allocate(capacity: slice)
        ring = .allocate(capacity: ringSize)
    }

    deinit {
        for buffer in buffers { buffer.mData?.deallocate() }
        free(buffers.unsafeMutablePointer)
        mono.deallocate()
        ring.deallocate()
    }

    static let inputProc: AURenderCallback = { refCon, flags, timestamp, bus, frames, _ in
        Unmanaged<Capture>.fromOpaque(refCon).takeUnretainedValue().render(flags, timestamp, bus, frames)
    }

    /// On the audio thread.
    private func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ timestamp: UnsafePointer<AudioTimeStamp>,
                        _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        let count = Int(frames)
        guard count <= slice else {
            state.withLockUnchecked { $0.failures += 1 }
            return noErr
        }
        for index in 0..<channels {
            buffers[index].mDataByteSize = frames * 4
        }
        guard AudioUnitRender(unit, flags, timestamp, bus, frames, buffers.unsafeMutablePointer) == noErr else {
            state.withLockUnchecked { $0.failures += 1 }
            return noErr
        }
        // Every channel counts the same, so a microphone on any input is heard.
        let first = buffers[0].mData!.assumingMemoryBound(to: Float.self)
        mono.update(from: first, count: count)
        if channels > 1 {
            for channel in 1..<channels {
                let samples = buffers[channel].mData!.assumingMemoryBound(to: Float.self)
                for frame in 0..<count { mono[frame] += samples[frame] }
            }
            let scale = 1 / Float(channels)
            for frame in 0..<count { mono[frame] *= scale }
        }
        state.withLockUnchecked { ring in
            var from = 0
            while from < count {
                let at = (ring.written + from) % ringSize
                let length = min(count - from, ringSize - at)
                (self.ring + at).update(from: mono + from, count: length)
                from += length
            }
            ring.written += count
            // A drain that fell more than the ring behind loses the oldest.
            let lost = ring.written - ringSize - ring.read
            if lost > 0 {
                ring.dropped += lost
                ring.read += lost
            }
        }
        return noErr
    }

    /// On the recorder's queue: what was written since the last call, as one buffer in `format`.
    func take(as format: AVAudioFormat) -> AVAudioPCMBuffer? {
        // Sized first, outside the lock; more can arrive meanwhile and waits for the next call.
        let available = state.withLockUnchecked { $0.written - $0.read }
        guard available > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(available)) else { return nil }
        let out = buffer.floatChannelData![0]
        let count = state.withLockUnchecked { ring -> Int in
            let count = min(ring.written - ring.read, available)
            var from = 0
            while from < count {
                let at = (ring.read + from) % ringSize
                let length = min(count - from, ringSize - at)
                (out + from).update(from: self.ring + at, count: length)
                from += length
            }
            ring.read += count
            return count
        }
        guard count > 0 else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    /// Render failures and frames lost since the last call.
    func takeTrouble() -> (failures: Int, dropped: Int) {
        state.withLockUnchecked { ring in
            defer {
                ring.failures = 0
                ring.dropped = 0
            }
            return (ring.failures, ring.dropped)
        }
    }
}

/// Listens to a device through CoreAudio's function-and-pointer listeners: a listener block added from Swift is not
/// the one a removal from Swift finds, so it would go on firing for good.
private final class DeviceWatch: @unchecked Sendable {
    let device: AudioDeviceID
    /// Called on a CoreAudio thread.
    private let changed: @Sendable (DeviceWatch) -> Void
    private var addresses = [AudioDevices.address(kAudioDevicePropertyDeviceIsAlive),
                             AudioDevices.address(kAudioDevicePropertyNominalSampleRate)]
    private var listening = false

    init(device: AudioDeviceID, changed: @escaping @Sendable (DeviceWatch) -> Void) {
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
        watch.changed(watch)
        return noErr
    }
}
