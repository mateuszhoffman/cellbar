import Foundation

nonisolated struct Adapter: Equatable, Sendable {
    /// What the charger and the Mac agreed on, not what is flowing right now.
    var watts: Int?
    var volts: Double?
    var amps: Double?
    var port: String?
}

nonisolated struct PowerSnapshot: Equatable, Sendable {
    var date = Date()
    var hasBattery = true
    var percent = 0
    var pluggedIn = false
    var charging = false
    /// macOS's own estimate, to empty or to full.
    var systemMinutes: Int?
    /// Measured: everything the Mac is using.
    var macWatts: Double?
    /// Measured: arriving from the charger.
    var inputWatts: Double?
    /// Measured: positive leaves the battery, negative goes in.
    var batteryWatts: Double?
    var adapter: Adapter?
    var chargeNow: Double?
    var chargeFull: Double?
    var healthPercent: Int?
    var cycles: Int?
    /// The battery's own record of its first day in use, at midnight UTC.
    var firstUse: Date?
    var temperature: Double?
    var lowPowerMode = false

    /// Watts. With the battery resting on a charger, the current still wobbles around zero as the load jumps, up to 9 W either way.
    static let wobble = 10.0
}

nonisolated struct ChargeLimit: Equatable, Sendable {
    var percent: Int
    var options: [Int]
    /// False when macOS has the limit switched off.
    var on: Bool
    /// macOS is letting this charge run past the limit.
    var paused: Bool
    /// macOS is ignoring the limit to charge to 100% and measure the battery. It still reports the limit as on.
    var calibrating = false

    /// Where charging will stop.
    var target: Int { on && !paused && !calibrating ? percent : 100 }
}

nonisolated extension ChargeLimit {
    /// macOS's answers, as NativePower returns them. Nil when it has no limit or didn't answer.
    init?(percent: Int, state: Int, chargingState: Int, options: [Int]) {
        guard percent > 0, state >= 0, !options.isEmpty else { return nil }
        let on = state != 0 && percent < 100
        self.init(percent: percent, options: options, on: on, paused: state > 1, calibrating: on && chargingState == 18)
    }

    /// macOS can set the limit aside a minute after plugging in, so on a charger one answer doesn't last.
    static func isStale(_ before: PowerSnapshot, _ now: PowerSnapshot, read: Date) -> Bool {
        before.pluggedIn != now.pluggedIn || (now.pluggedIn && now.date.timeIntervalSince(read) >= 30)
    }
}

nonisolated enum PowerState: Equatable, Sendable {
    case battery, charging, calibrating, pastLimit(Int), holding(Int), full, waiting

    init(_ power: PowerSnapshot, limit: ChargeLimit?) {
        let target = limit?.target ?? 100
        // At the limit macOS tops the battery up in bursts for hours, 20 W or next to nothing. That is how it holds the level.
        let atLimit = target < 100 && (target..<target + 2).contains(power.percent)
        // Elsewhere above the target, macOS's charging flag can follow the wobble, so only a real flow counts.
        let settled = atLimit || power.percent >= target && power.batteryWatts.map { $0 > -PowerSnapshot.wobble } == true
        if !power.pluggedIn { self = .battery }
        else if power.charging, !settled {
            // The battery is the judge: well above the limit and still filling means the limit isn't being kept.
            self = limit?.calibrating == true ? .calibrating : power.percent >= target + 2 ? .pastLimit(target) : .charging
        }
        else if power.percent >= 100 { self = .full }
        else if target < 100, power.percent >= target - 5 { self = .holding(target) }
        else { self = .waiting }
    }
}

nonisolated struct Forecast: Equatable, Sendable {
    enum Source: Equatable, Sendable { case trend(minutes: Int), system }
    var minutes: Int
    /// 0 when draining, the charge limit or 100 when charging.
    var target: Int
    var source: Source
}

/// Counts the charge that really left or entered the battery over the last minutes. That is steadier than
/// dividing by the watts of one moment, which is why macOS's own number jumps around.
nonisolated struct ChargeTracker: Sendable {
    static let window: TimeInterval = 15 * 60
    static let minimum: TimeInterval = 4 * 60
    private struct Point { var date: Date; var charge: Double }
    private var points: [Point] = []
    private var direction = 0

    mutating func reset() { points = [] }

    mutating func add(_ power: PowerSnapshot) {
        let now = power.pluggedIn ? (power.charging ? 1 : 0) : -1
        if now != direction { points = []; direction = now }
        guard now != 0, let charge = power.chargeNow else { return }
        // The gauge updates about once a minute; repeats in between carry no news.
        if let last = points.last, last.charge == charge, power.date.timeIntervalSince(last.date) < 50 { return }
        points.append(Point(date: power.date, charge: charge))
        points.removeAll { power.date.timeIntervalSince($0.date) > Self.window }
    }

    /// Charge per minute (always positive) and how many minutes it was measured over.
    var rate: (perMinute: Double, minutes: Int)? {
        guard let first = points.first, let last = points.last else { return nil }
        let span = last.date.timeIntervalSince(first.date)
        let moved = (last.charge - first.charge) * Double(direction)
        guard span >= Self.minimum, moved >= 10 else { return nil }
        return (moved / (span / 60), Int((span / 60).rounded()))
    }

    func forecast(_ power: PowerSnapshot, target: Int) -> Forecast? {
        if power.pluggedIn {
            guard power.charging, power.percent < target else { return nil }
            if let rate, let full = power.chargeFull, let now = power.chargeNow {
                let goal = full * Double(target) / 100, knee = full * 0.8
                // Lithium cells take charge more slowly near full, so the part above 80% counts for more.
                let slow = max(0, goal - max(now, knee)), quick = max(0, min(goal, knee) - now)
                let effort = quick + slow * (now >= knee ? 1.3 : 2)
                return Forecast(minutes: max(1, Int((effort / rate.perMinute).rounded())), target: target, source: .trend(minutes: rate.minutes))
            }
            guard target == 100, let minutes = power.systemMinutes else { return nil }
            return Forecast(minutes: minutes, target: target, source: .system)
        }
        if let rate, let now = power.chargeNow {
            return Forecast(minutes: Int((now / rate.perMinute).rounded()), target: 0, source: .trend(minutes: rate.minutes))
        }
        return power.systemMinutes.map { Forecast(minutes: $0, target: 0, source: .system) }
    }
}

nonisolated struct Accessory: Identifiable, Equatable, Sendable {
    struct Part: Equatable, Sendable {
        var label: String?
        var percent: Int
        var charging: Bool
        var low: Bool

        /// `label` is what macOS calls the part; this is what people read.
        var shownLabel: String? {
            switch label {
            case "L": String(localized: "L", comment: "Left earbud")
            case "R": String(localized: "R", comment: "Right earbud")
            case "Case": String(localized: "Case", comment: "Earbud case")
            default: label
            }
        }
    }
    var id: String
    var name: String
    var symbol: String
    var parts: [Part]

    /// Both earbuds as one number, the lower one, because that is the one that runs out.
    var shortParts: [Part] {
        let buds = parts.filter { $0.label == "L" || $0.label == "R" }
        guard buds.count > 1, var lowest = buds.min(by: { $0.percent < $1.percent }) else { return parts }
        lowest.label = nil
        return [lowest] + parts.filter { $0.label != "L" && $0.label != "R" }
    }
}

nonisolated struct AppEnergy: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    /// The .app bundle, or nil for a plain command.
    var path: String?
    var watts: Double
}
