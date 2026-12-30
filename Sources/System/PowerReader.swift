import Foundation
import IOKit
import IOKit.ps

enum PowerReader {
    private static let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))

    static func read() -> PowerSnapshot {
        var power = PowerSnapshot()
        power.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let source = internalBattery() else {
            power.hasBattery = false
            return power
        }
        power.percent = source[kIOPSCurrentCapacityKey] as? Int ?? 0
        power.pluggedIn = source[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        power.charging = source[kIOPSIsChargingKey] as? Bool ?? false
        let minutes = source[power.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? 0
        power.systemMinutes = minutes > 0 ? minutes : nil

        // macOS 27 moved the gauge readings into BatteryData; 26 has them one level up.
        let data = property("BatteryData") as? [String: Any] ?? [:]
        func gauge(_ key: String) -> Double? { ((data[key] ?? property(key)) as? NSNumber)?.doubleValue }
        power.chargeNow = gauge("AppleRawCurrentCapacity")
        power.chargeFull = gauge("AppleRawMaxCapacity")
        power.cycles = (property("CycleCount") as? NSNumber)?.intValue
        if let design = gauge("DesignCapacity"), design > 0, let holds = gauge("NominalChargeCapacity") ?? power.chargeFull {
            power.healthPercent = min(100, Int((holds / design * 100).rounded()))
        }

        power.firstUse = firstUse

        let smc = SMC.shared
        power.macWatts = smc.value("PSTR").flatMap { $0 > 0 ? $0 : nil }
        let cells = ["TB0T", "TB1T", "TB2T"].compactMap(smc.value).filter { $0 > 1 && $0 < 90 }
        power.temperature = cells.max() ?? gauge("Temperature").map { $0 / 100 }
        power.batteryWatts = batteryWatts(smc: smc)
        power.charging = isCharging(flag: power.charging, pluggedIn: power.pluggedIn, batteryWatts: power.batteryWatts)
        if power.pluggedIn {
            power.inputWatts = smc.value("PDTR").flatMap { $0 > 0.1 ? $0 : nil }
            power.adapter = adapter()
        }
        return power
    }

    /// Never changes, so it is read once. Missing or zero on some Macs.
    private static let firstUse: Date? = {
        let pack = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBatteryPack"))
        guard pack != 0 else { return nil }
        defer { IOObjectRelease(pack) }
        let data = IORegistryEntryCreateCFProperty(pack, "BatteryData" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
        return firstUse(seconds: (data?["DateOfFirstUse"] as? NSNumber)?.doubleValue, now: .now)
    }()

    /// Seconds since 2001. A date from before Apple silicon or from the future is a gauge that doesn't know.
    nonisolated static func firstUse(seconds: Double?, now: Date) -> Date? {
        guard let seconds, seconds > 599_616_000 else { return nil }
        let date = Date(timeIntervalSinceReferenceDate: seconds)
        return date <= now ? date : nil
    }

    /// Live current and voltage from the battery gauge, in both directions. The SMC's own "battery power" sensor
    /// (PPBR) only sees draining, and the registry copy of these values can be a minute old.
    private static func batteryWatts(smc: SMC) -> Double? {
        if let milliamps = smc.value("B0AC"), let millivolts = smc.value("B0AV"), millivolts > 0 { return -milliamps * millivolts / 1e6 }
        guard let amps = property("Amperage") as? NSNumber, let volts = property("Voltage") as? NSNumber else { return nil }
        return -Double(amps.int64Value) * volts.doubleValue / 1e6
    }

    /// macOS's charging flag can trail the real current by most of a minute after plugging in.
    nonisolated static func isCharging(flag: Bool, pluggedIn: Bool, batteryWatts: Double?) -> Bool {
        pluggedIn && (flag || (batteryWatts ?? 0) < -PowerSnapshot.wobble)
    }

    private static func internalBattery() -> [String: Any]? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return list.lazy
            .compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && $0[kIOPSIsPresentKey] as? Bool != false }
    }

    private static func property(_ key: String) -> Any? {
        guard battery != 0 else { return nil }
        return IORegistryEntryCreateCFProperty(battery, key as CFString, nil, 0)?.takeRetainedValue()
    }

    private static func adapter() -> Adapter? {
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] else { return nil }
        func number(_ key: String) -> Double? { (details[key] as? NSNumber)?.doubleValue }
        return Adapter(watts: number(kIOPSPowerAdapterWattsKey).map { Int($0) },
                       volts: number("AdapterVoltage").map { $0 / 1000 },
                       amps: number(kIOPSPowerAdapterCurrentKey).map { $0 / 1000 },
                       port: activePort())
    }

    /// The port that won: each connected port lists its offers, and only the one in use has a winning option.
    private static func activePort() -> String? {
        var sources: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortFeaturePowerSource"), &sources) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(sources) }
        var best: (power: Int, name: String)?
        while case let source = IOIteratorNext(sources), source != 0 {
            defer { IOObjectRelease(source) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(source, key as CFString, nil, 0)?.takeRetainedValue() }
            guard let option = value("WinningPowerSourceOption") as? [String: Any], let name = value("ParentPortTypeDescription") as? String else { continue }
            let power = (option["Max Power (mW)"] as? NSNumber)?.intValue ?? 0
            if power > best?.power ?? -1 { best = (power, name.hasPrefix("MagSafe") ? "MagSafe" : name) }
        }
        return best?.name
    }
}

/// Calls back when macOS reports a change in power: about once a minute on battery, and at once on plug or unplug.
final class PowerEvents {
    private var source: CFRunLoopSource?
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let address = UInt(bitPattern: context)
            MainActor.assumeIsolated {
                Unmanaged<PowerEvents>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue().handler()
            }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }
}
