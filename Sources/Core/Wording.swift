import Foundation

/// Every sentence and number the app shows, in one place so it can be tested.
nonisolated enum Wording {
    static func watts(_ value: Double?) -> String {
        guard let value else { return "Not available" }
        let size = abs(value)
        return size < 9.95 ? String(format: "%.1f W", size) : "\(Int(size.rounded())) W"
    }

    /// Estimates are rounded: "1 hr 5 min" is honest, "1:04" pretends to know the minute.
    static func rounded(_ minutes: Int) -> Int {
        let step = minutes < 15 ? 1 : minutes < 180 ? 5 : 15
        return max(1, Int((Double(minutes) / Double(step)).rounded()) * step)
    }

    static func duration(_ minutes: Int) -> String {
        let minutes = rounded(minutes), hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    /// For the menu bar, where space is tight.
    static func clock(_ minutes: Int) -> String {
        let minutes = rounded(minutes)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func headline(_ state: PowerState, lowPower: Bool) -> String {
        switch state {
        case .battery: lowPower ? "On battery, Low Power Mode" : "On battery"
        case .charging: "Charging"
        case .calibrating: "Charging to calibrate"
        case .pastLimit(let limit): "Charging past your \(limit)% limit"
        case .holding(let limit): "Holding at your \(limit)% limit"
        case .full: "Fully charged"
        case .waiting: "Plugged in, not charging"
        }
    }

    static func limit(_ limit: ChargeLimit) -> String {
        limit.calibrating ? "Paused to calibrate" : limit.paused ? "Paused for a top-up" : limit.on ? "\(limit.percent)%" : "Off"
    }

    static func limitNote(_ limit: ChargeLimit) -> String {
        limit.calibrating
            ? "Now and then macOS ignores the limit and charges to 100% to measure the battery. Your limit is still set to \(limit.percent)%."
            : "Stopping early slows aging. This is macOS's own limit, so it holds even when Cellbar isn't running."
    }

    static func forecastCaption(_ forecast: Forecast) -> String {
        forecast.target == 0 ? "left at this pace" : "until \(forecast.target)%"
    }

    static func forecastSource(_ forecast: Forecast) -> String {
        let what = forecast.target == 0 ? "Time left" : "Charging time"
        return switch forecast.source {
        case .trend(let minutes): "\(what) is an estimate from the last \(minutes) min of \(forecast.target == 0 ? "use" : "charging")."
        case .system: "\(what) is macOS's estimate. Ours starts after a few minutes."
        }
    }

    static func adapter(_ adapter: Adapter) -> String {
        let watts = adapter.watts.map { "\($0) W" }
        return [watts, adapter.port].compactMap(\.self).joined(separator: " ")
    }

    static func negotiated(_ adapter: Adapter) -> String? {
        guard let volts = adapter.volts, let amps = adapter.amps, volts > 0, amps > 0 else { return nil }
        return String(format: "%.0f V at %.1f A", volts, amps)
    }

    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static let hot = 40.0

    static func health(percent: Int?, cycles: Int?, temperature: Double?, lost: (points: Int, days: Int)?) -> String {
        if let temperature, temperature >= hot { return "The battery is warm. Heat ages it faster, so give the Mac some air." }
        guard let percent else { return "macOS isn't reporting this battery's capacity." }
        if percent < 80 { return "It holds noticeably less than when new. A replacement would bring back full days." }
        if let lost, lost.points > 0 { return "Down \(lost.points)% in \(lost.days) days. Some loss over the years is normal." }
        if percent >= 95, let cycles, cycles < 50 { return "As good as new. Nothing to do." }
        if percent >= 90 { return "In good shape. Nothing to do." }
        return "Normal wear. It still holds \(percent)% of its original charge."
    }

    static func appsNote(apps: Double, mac: Double?) -> String {
        guard let mac, mac > apps else { return "Processor energy only. Screen, graphics and macOS itself aren't listed." }
        return "Processor energy only. The Mac is using \(watts(mac)) in all, including the screen, graphics and macOS."
    }
}
