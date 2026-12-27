import AVFoundation
import CoreAudio
import IOKit

/// A microphone, straight from the system. It runs from creation until `stop`.
final class MicrophoneInput: @unchecked Sendable {
    private let device: AudioObjectID
    private let onSound: (AVAudioPCMBuffer) -> Void
    private let sound = DispatchQueue(label: "microphone", qos: .userInteractive), changes = DispatchQueue(label: "microphone changes")
    private var proc: AudioDeviceIOProcID?
    private var rate: Double  // only touched on `sound`
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    /// `onSound` gets a copy it may keep. `onChange` says that macOS uses another microphone now or that this one stopped.
    init(_ device: AudioObjectID? = MicrophoneInput.chosen, onSound: @escaping (AVAudioPCMBuffer) -> Void, onChange: @escaping () -> Void) throws {
        guard let device, let rate = Self.rate(of: device), Self.hasInput(device) else { throw RecorderError.noMicrophone }
        self.device = device; self.rate = rate; self.onSound = onSound
        // The system waits for this block, so it only copies.
        try Self.check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, sound) { [weak self] _, input, _, _, _ in
            guard let self, let copy = Self.copy(input, rate: self.rate) else { return }
            self.onSound(copy)
        })
        listen(to: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, onChange)
        listen(to: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, onChange)  // the chosen one may come back
        listen(to: device, kAudioDevicePropertyDeviceIsAlive, onChange)
        listen(to: device, kAudioDevicePropertyNominalSampleRate) { [weak self] in  // Bluetooth can change it once a call begins
            self?.sound.async { if let self, let new = Self.rate(of: device) { self.rate = new } }
        }
        do { try Self.check(AudioDeviceStart(device, proc)) } catch { stop(); throw error }
    }

    /// Still the microphone to use.
    var isCurrent: Bool { proc != nil && Self.chosen == device && Self.get(device, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) == 1 }

    func stop() {
        for (object, address, block) in listeners { var address = address; AudioObjectRemovePropertyListenerBlock(object, &address, changes, block) }
        listeners = []
        guard let proc else { return }
        self.proc = nil
        AudioDeviceStop(device, proc)
        AudioDeviceDestroyIOProcID(device, proc)
    }
    deinit { stop() }

    private func listen(to object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ action: @escaping () -> Void) {
        var address = Self.address(selector)
        let block: AudioObjectPropertyListenerBlock = { _, _ in action() }
        if AudioObjectAddPropertyListenerBlock(object, &address, changes, block) == noErr { listeners.append((object, address, block)) }
    }

    // MARK: Asking the system

    /// Bluetooth headphones send silence for up to two seconds while they switch from listening to talking.
    static func isSlow(_ device: AudioObjectID) -> Bool { [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport(of: device)) }
    /// Opening the microphone of Bluetooth headphones stops what they play for a second, and closing it does so again. True if somebody would hear that:
    /// something plays on the same headphones, and no call or other app uses their microphone already.
    static func wouldInterrupt(_ device: AudioObjectID) -> Bool {
        guard isSlow(device), !isRunning(device), let name = uid(device).map(headset) else { return false }
        let output = get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown)) ?? 0
        return output != kAudioObjectUnknown && isRunning(output) && uid(output).map(headset) == name
    }
    private static func isRunning(_ device: AudioObjectID) -> Bool { get(device, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) == 1 }
    /// Headphones are two devices, "address:input" and "address:output".
    private static func uid(_ device: AudioObjectID) -> String? { text(device, kAudioDevicePropertyDeviceUID) }
    private static func text(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector), text: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &text) == noErr else { return nil }
        return text?.takeRetainedValue() as String?
    }
    static func headset(_ name: String) -> String { name.replacingOccurrences(of: ":(input|output)$", with: "", options: .regularExpression) }
    /// A closed MacBook cuts off its own microphone.
    static var isLidClosed: Bool {
        let root = IORegistryEntryFromPath(kIOMainPortDefault, "IOPower:/IOPowerConnection/IOPMrootDomain"); defer { if root != 0 { IOObjectRelease(root) } }
        return root != 0 && IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool == true
    }
    private static func transport(of device: AudioObjectID) -> UInt32? { get(device, kAudioDevicePropertyTransportType, UInt32(0)) }
    /// The Mac's own microphone.
    static var builtIn: AudioObjectID? { devices.first { transport(of: $0) == kAudioDeviceTransportTypeBuiltIn && hasInput($0) } }
    /// Every microphone that somebody can choose. Apps and macOS make hidden ones for themselves.
    static var all: [MicrophoneChoice] {
        devices.filter { hasInput($0) && get($0, kAudioDevicePropertyIsHidden, UInt32(0)) != 1 }.compactMap { device in
            guard let id = uid(device), !id.hasPrefix("CADefaultDeviceAggregate"), let name = text(device, kAudioObjectPropertyName) else { return nil }
            return MicrophoneChoice(id: id, name: name)
        }
    }
    static var currentName: String? { current.flatMap { text($0, kAudioObjectPropertyName) } }
    /// The one the person chose in SayPill if it's connected, otherwise the one macOS uses.
    static var chosen: AudioObjectID? {
        if let mine = MicrophoneChoice.saved()?.id, let device = devices.first(where: { uid($0) == mine }), hasInput(device), get(device, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) == 1 { return device }
        return current
    }
    private static var devices: [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return [] }
        return all
    }
    static var current: AudioObjectID? {
        let id = get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(kAudioObjectUnknown))
        return id == kAudioObjectUnknown ? nil : id
    }
    private static func rate(of device: AudioObjectID) -> Double? { get(device, kAudioDevicePropertyNominalSampleRate, 0.0).flatMap { $0 > 0 ? $0 : nil } }
    private static func hasInput(_ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func get<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ empty: T) -> T? {
        var address = address(selector), value = empty, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
    private static func check(_ status: OSStatus) throws { if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) } }

    /// The system hands over 32-bit floats, in one or more buffers with one or more channels each. The copy has every channel on its own.
    static func copy(_ list: UnsafePointer<AudioBufferList>, rate: Double) -> AVAudioPCMBuffer? {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list)).filter { $0.mData != nil && $0.mNumberChannels > 0 }
        let channels = buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
        let frames = buffers.map { Int($0.mDataByteSize) / MemoryLayout<Float>.size / Int($0.mNumberChannels) }.min() ?? 0
        guard frames > 0, let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels)) else { return nil }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)), let target = out.floatChannelData else { return nil }
        out.frameLength = AVAudioFrameCount(frames)
        var channel = 0
        for buffer in buffers {
            let data = buffer.mData!.assumingMemoryBound(to: Float.self), count = Int(buffer.mNumberChannels)
            for c in 0..<count { for i in 0..<frames { target[channel + c][i] = data[i * count + c] } }
            channel += count
        }
        return out
    }
}

/// A microphone the person can choose. The name is for the time when it isn't connected.
struct MicrophoneChoice: Hashable, Identifiable, Sendable {
    let id: String, name: String
    static let key = "microphone"
    static func saved(in store: UserDefaults = .standard) -> MicrophoneChoice? {
        guard let saved = store.stringArray(forKey: key), saved.count == 2 else { return nil }
        return MicrophoneChoice(id: saved[0], name: saved[1])
    }
    static func automatic(_ current: String?) -> String { current.map { String(localized: "Automatic (\($0))") } ?? String(localized: "Automatic") }
    /// The connected ones, and the chosen one even if it's away.
    static func list(_ connected: [MicrophoneChoice], chosen: MicrophoneChoice?) -> [(choice: MicrophoneChoice, title: String)] {
        var list = connected.map { (choice: $0, title: $0.name) }
        if let chosen, !connected.contains(where: { $0.id == chosen.id }) { list.append((chosen, String(localized: "\(chosen.name) (not connected)"))) }
        return list
    }
}

/// Knows for the settings what is connected.
@MainActor final class MicrophoneList: ObservableObject {
    @Published private(set) var all: [MicrophoneChoice] = []
    @Published private(set) var current: String?
    private let selectors = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice]
    private var block: AudioObjectPropertyListenerBlock?
    init() {
        refresh()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } }
        self.block = block
        for selector in selectors { var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) }
    }
    private func refresh() { all = MicrophoneInput.all; current = MicrophoneInput.currentName }
    deinit { if let block { for selector in selectors { var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) } } }
}
