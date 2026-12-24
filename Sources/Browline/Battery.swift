import Foundation
import IOKit.ps

@MainActor
final class Battery: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var charging = false

    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            percent = now * 100 / max
            charging = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
    }
}
