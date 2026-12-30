import Foundation

/// Every sentence and number the app shows, in one place so it can be tested.
nonisolated enum Wording {
    /// Numbers follow the language of the words around them, so an English panel never says "8,9 W".
    static let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    static var notAvailable: String { String(localized: "Not available") }

    /// "80%", or "80 %" where the language wants a space.
    static func percent(_ value: Int) -> String { value.formatted(.percent.locale(locale)) }

    static func watts(_ value: Double?) -> String {
        guard let value else { return notAvailable }
        let size = abs(value)
        return size < 9.95 ? String(format: "%.1f W", locale: locale, size) : "\(Int(size.rounded())) W"
    }

    /// Estimates are rounded: "1 hr 5 min" is honest, "1:04" pretends to know the minute.
    static func rounded(_ minutes: Int) -> Int {
        let step = minutes < 15 ? 1 : minutes < 180 ? 5 : 15
        return max(1, Int((Double(minutes) / Double(step)).rounded()) * step)
    }

    static func duration(_ minutes: Int) -> String {
        let minutes = rounded(minutes), hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return String(localized: "\(rest) min") }
        return rest == 0 ? String(localized: "\(hours) hr") : String(localized: "\(hours) hr \(rest) min")
    }

    /// For the menu bar, where space is tight.
    static func clock(_ minutes: Int) -> String {
        let minutes = rounded(minutes)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func headline(_ state: PowerState, lowPower: Bool) -> String {
        switch state {
        case .battery: lowPower ? String(localized: "On battery, Low Power Mode") : String(localized: "On battery")
        case .charging: String(localized: "Charging")
        case .calibrating: String(localized: "Charging to calibrate")
        case .pastLimit(let limit): String(localized: "Charging past your \(percent(limit)) limit")
        case .holding(let limit): String(localized: "Holding at your \(percent(limit)) limit")
        case .full: String(localized: "Fully charged")
        case .waiting: String(localized: "Plugged in, not charging")
        }
    }

    static func limit(_ limit: ChargeLimit) -> String {
        if limit.calibrating { return String(localized: "Paused to calibrate") }
        if limit.paused { return String(localized: "Paused for a top-up") }
        return limit.on ? percent(limit.percent) : String(localized: "Off")
    }

    static func limitNote(_ limit: ChargeLimit) -> String {
        limit.calibrating
            ? String(localized: "Now and then macOS ignores the limit and charges to \(percent(100)) to measure the battery. Your limit is still set to \(percent(limit.percent)).")
            : String(localized: "Stopping early slows aging. This is macOS's own limit, so it holds even when Cellbar isn't running.")
    }

    static func forecastCaption(_ forecast: Forecast) -> String {
        forecast.target == 0 ? String(localized: "left at this pace") : String(localized: "until \(percent(forecast.target))")
    }

    static func forecastSource(_ forecast: Forecast) -> String {
        // Whole sentences, never pieces: other languages order them differently.
        switch (forecast.source, forecast.target == 0) {
        case (.trend(let minutes), true): String(localized: "Time left is an estimate from the last \(minutes) min of use.")
        case (.trend(let minutes), false): String(localized: "Charging time is an estimate from the last \(minutes) min of charging.")
        case (.system, true): String(localized: "Time left is macOS's estimate. Ours starts after a few minutes.")
        case (.system, false): String(localized: "Charging time is macOS's estimate. Ours starts after a few minutes.")
        }
    }

    static func adapter(_ adapter: Adapter) -> String {
        let watts = adapter.watts.map { "\($0) W" }
        return [watts, adapter.port].compactMap(\.self).joined(separator: " ")
    }

    static func negotiated(_ adapter: Adapter) -> String? {
        guard let volts = adapter.volts, let amps = adapter.amps, volts > 0, amps > 0 else { return nil }
        let volt = String(format: "%.0f", locale: locale, volts), ampere = String(format: "%.1f", locale: locale, amps)
        return String(localized: "\(volt) V at \(ampere) A")
    }

    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static let hot = 40.0

    /// "December 2026". The battery stores a day in UTC, so the month is read there too.
    static func month(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).month(.wide).year())
    }

    static func health(percent: Int?, cycles: Int?, temperature: Double?, lost: (points: Int, days: Int)?, needsService: Bool = false) -> String {
        if needsService { return String(localized: "macOS recommends having this battery serviced. Apple can test it and replace it if needed.") }
        if let temperature, temperature >= hot { return String(localized: "The battery is warm. Heat ages it faster, so give the Mac some air.") }
        guard let percent else { return String(localized: "macOS isn't reporting this battery's capacity.") }
        if percent < 80 { return String(localized: "It holds noticeably less than when new. A replacement would bring back full days.") }
        if let lost, lost.points > 0 { return String(localized: "Down \(Self.percent(lost.points)) in \(lost.days) days. Some loss over the years is normal.") }
        if percent >= 95, let cycles, cycles < 50 { return String(localized: "As good as new. Nothing to do.") }
        if percent >= 90 { return String(localized: "In good shape. Nothing to do.") }
        return String(localized: "Normal wear. It still holds \(Self.percent(percent)) of its original charge.")
    }

    static func appsNote(apps: Double, mac: Double?) -> String {
        guard let mac, mac > apps else { return String(localized: "Processor energy only. Screen, graphics and macOS itself aren't listed.") }
        return String(localized: "Processor energy only. The Mac is using \(watts(mac)) in all, including the screen, graphics and macOS.")
    }
}
