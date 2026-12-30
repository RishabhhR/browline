import AppKit
import CoreAudio
import IOKit.ps
import NotchCore
import Vision

/// Something the closed notch drops down to say for a few seconds.
struct NotchAlert: Equatable {
    enum Icon: Equatable { case symbol(String, NSColor), app(String) }
    var icon: Icon, title: String, detail: String
    var seconds = 4.5
    /// Bundle identifier to bring forward on click. Without one, a click opens `tab`.
    var app: String?
    var tab: NotchModel.Tab = .updates
}

@MainActor
final class FocusTimer: ObservableObject {
    @Published private(set) var clock = FocusClock() { didSet { schedule() } }
    var onEnd: (Int) -> Void = { _ in }
    private var end: Timer?

    func start(_ minutes: Int) { clock.start(minutes: minutes) }
    func toggle() { clock.toggle() }
    func add(_ minutes: Int) { clock.add(minutes: minutes) }
    func stop() { clock.stop() }

    private func schedule() {
        end?.invalidate()
        guard case .running(let ends) = clock.phase else { return }
        let t = Timer(fire: ends, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finish() } }
        RunLoop.main.add(t, forMode: .common)
        end = t
    }

    private func finish() {
        let minutes = Int(clock.length / 60)
        clock.stop()
        onEnd(minutes)
    }
}

@MainActor
final class Battery: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var charging = false
    var onAlert: (PowerAlert) -> Void = { _ in }

    func start() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ me in
            guard let me else { return }
            let battery = Unmanaged<Battery>.fromOpaque(me).takeUnretainedValue()
            MainActor.assumeIsolated { battery.refresh() }
        }, me)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        refresh()
    }

    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let new = (percent: now * 100 / max, plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
            if let percent, let alert = PowerAlert.between((percent, charging), new) { onAlert(alert) }
            if percent != new.percent { percent = new.percent }
            if charging != new.plugged { charging = new.plugged }
        }
    }
}

/// Notices Bluetooth headphones and speakers. The sound system lists them without a Bluetooth permission.
@MainActor
final class AudioDevices {
    var onConnect: (_ name: String, _ battery: Int?) -> Void = { _, _ in }
    private var known: Set<String> = []

    func start() {
        known = Self.bluetoothNames()
        var address = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func check() {
        let now = Self.bluetoothNames()
        let new = now.subtracting(known)
        known = now
        for name in new {
            Task { onConnect(name, await Self.battery(of: name)) }
        }
    }

    private nonisolated static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func bluetoothNames() -> Set<String> {
        var list = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return Set(ids.compactMap { id in
            var kind = address(kAudioDevicePropertyTransportType), transport: UInt32 = 0, n = UInt32(4)
            guard AudioObjectGetPropertyData(id, &kind, 0, nil, &n, &transport) == noErr,
                  transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { return nil }
            var label = address(kAudioObjectPropertyName), name: Unmanaged<CFString>?
            n = UInt32(MemoryLayout<CFString?>.size)
            guard AudioObjectGetPropertyData(id, &label, 0, nil, &n, &name) == noErr else { return nil }
            return name?.takeRetainedValue() as String?
        })
    }

    /// The lower of the two earbuds, or the device's own level. Nil when it doesn't report one.
    nonisolated static func battery(of name: String) async -> Int? {
        await Task.detached {
            try? await Task.sleep(for: .seconds(1)) // levels arrive just after the device does
            let p = Process(), out = Pipe()
            p.executableURL = URL(filePath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json"]
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]] else { return nil }
            for controller in root["SPBluetoothDataType"] ?? [] {
                for device in controller["device_connected"] as? [[String: [String: Any]]] ?? [] {
                    guard let d = device[name] else { continue }
                    let levels = ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelMain"].compactMap { key in
                        (d[key] as? String).flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }
                    }
                    // AirPods can be listed twice, once with only the case.
                    if let lowest = levels.min() { return lowest }
                }
            }
            return nil
        }.value
    }
}

/// Reads the words in an image, on this Mac.
enum TextReader {
    static func read(_ url: URL) async -> String {
        await Task.detached(priority: .utility) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(url: url).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}
