import CoreAudio
import Foundation
import Observation
import WaoCore

/// The user's microphone order and the input devices connected right now, kept live from CoreAudio.
@MainActor @Observable
final class Microphones {
    private(set) var order: MicrophoneOrder {
        didSet {
            guard order != oldValue, let data = try? JSONEncoder().encode(order) else { return }
            UserDefaults.standard.set(data, forKey: Self.orderKey)
        }
    }

    /// Connected input devices, by UID.
    private(set) var connected: [String: AudioDeviceID] = [:]
    /// The system's default input, for the ค่าเริ่มต้นของระบบ row.
    private(set) var systemDefaultName: String?

    private static let orderKey = "microphoneOrder"
    /// Where the device list is read after a change. A device being plugged in can keep CoreAudio from answering for
    /// seconds, and the app must not freeze with it.
    private static let reader = DispatchQueue(label: "com.peerasak.wao.mac.microphones", qos: .userInitiated)

    init() {
        order = UserDefaults.standard.data(forKey: Self.orderKey)
            .flatMap { try? JSONDecoder().decode(MicrophoneOrder.self, from: $0) } ?? MicrophoneOrder()
        apply(Self.read())
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var address = AudioDevices.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, Self.reader) { [weak self] _, _ in
                let found = Self.read()
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(found) } }
            }
        }
    }

    var choice: MicrophoneOrder.Entry { order.choice(connected: Set(connected.keys)) }

    /// The device to record from, or nil for the system default.
    var deviceToRecord: AudioDeviceID? { choice.microphone.flatMap { connected[$0.id] } }

    func move(fromOffsets source: IndexSet, toOffset offset: Int) { order.move(fromOffsets: source, toOffset: offset) }
    func moveUp(at index: Int) { order.moveUp(at: index) }
    func moveDown(at index: Int) { order.moveDown(at: index) }

    /// A connected device cannot leave the list; forgetting one sends it to the end.
    func forget(id: String) {
        order.forget(id: id)
        Self.reader.async { [weak self] in
            let found = Self.read()
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(found) } }
        }
    }

    private struct Found: Sendable {
        let inputs: [(id: AudioDeviceID, microphone: Microphone)]
        let systemDefaultName: String?
    }

    private nonisolated static func read() -> Found {
        Found(inputs: AudioDevices.inputs(), systemDefaultName: AudioDevices.defaultInput().flatMap(AudioDevices.name))
    }

    private func apply(_ found: Found) {
        connected = Dictionary(found.inputs.map { ($0.microphone.id, $0.id) }, uniquingKeysWith: { first, _ in first })
        order.remember(found.inputs.map(\.microphone))
        systemDefaultName = found.systemDefaultName
    }
}

/// CoreAudio's device list, read through `AudioObjectGetPropertyData`.
enum AudioDevices {
    static func inputs() -> [(id: AudioDeviceID, microphone: Microphone)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard hasInput(id), !isPrivate(id), let uid = string(kAudioDevicePropertyDeviceUID, of: id), let name = name(id) else { return nil }
            return (id, Microphone(id: uid, name: name))
        }
    }

    static func defaultInput() -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    static func name(_ id: AudioDeviceID) -> String? { string(kAudioObjectPropertyName, of: id) }

    static func isAlive(_ id: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyDeviceIsAlive)
        var alive: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &alive) == noErr && alive != 0
    }

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    /// AVAudioEngine opens the default input through a private aggregate device of its own while it runs.
    private static func isPrivate(_ id: AudioDeviceID) -> Bool {
        var address = address(kAudioAggregateDevicePropertyComposition)
        var value: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr,
              let composition = value?.takeRetainedValue() as? [String: Any] else { return false }
        return (composition[kAudioAggregateDeviceIsPrivateKey] as? Int) == 1
    }

    private static func string(_ selector: AudioObjectPropertySelector, of id: AudioDeviceID) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
