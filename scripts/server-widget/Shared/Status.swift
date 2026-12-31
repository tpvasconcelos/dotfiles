import Foundation
import IOKit
import IOKit.ps

/// What this Mac is doing now, read straight from macOS. Works inside the widget's sandbox.
struct Status {
    enum Mode: String {
        case server, travel
        var other: Mode { self == .server ? .travel : .server }
        /// Opening this address makes the app switch to the mode.
        var url: URL { URL(string: "servermode://\(rawValue)")! }
    }

    var mode: Mode
    var pluggedIn: Bool
    var battery: Int?

    static func current() -> Status {
        // The setting behind `pmset disablesleep`: true means awake with the lid closed.
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)
        let awake = value?.takeRetainedValue() as? Bool ?? false

        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let source = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
        let batteries = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let first = batteries.first.flatMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        return Status(mode: awake ? .server : .travel,
                      pluggedIn: source == kIOPMACPowerKey,
                      battery: first?[kIOPSCurrentCapacityKey] as? Int)
    }

    var title: String { mode == .server ? "Server Mode" : "Travel Mode" }
    var detail: String { mode == .server ? "Awake, even with the lid closed" : "Sleeps when the lid closes" }
    var symbol: String { mode == .server ? "house.fill" : "suitcase.fill" }
    var switchLabel: String { mode == .server ? "Travel" : "Back to Server" }
    var power: String {
        let charge = battery.map { "\($0)%" } ?? ""
        return pluggedIn ? "Plugged in \(charge)" : "On battery \(charge)"
    }
    /// Awake on battery drains it, so the widget points it out.
    var needsAttention: Bool { mode == .server && !pluggedIn }
}
