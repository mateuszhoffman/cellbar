import Foundation

/// Invented data for looking at every state without waiting for it. Never touches real history or settings.
struct Demo {
    var power: PowerSnapshot
    var limit: ChargeLimit?
    var forecast: Forecast?
    var apps: [AppEnergy] = []
    var accessories: [Accessory] = []
    var levels: [LevelPoint] = []
    var days: [HealthDay] = []
    var lost: (points: Int, days: Int)?
    var needsService = false

    static let names = ["battery", "low", "charging", "holding", "topup", "calibrating", "weak", "worn", "service", "long", "first", "none"]

    /// --demo NAME [--open power|apps|health|limit] [--settings] [--light|--dark] [--cycles N], or --panel [SECONDS] to open the real one after a while.
    struct Options {
        var demo: Demo?
        var open: Topic?
        var settings = false
        var light: Bool?
        var cycles = 0
        var showsPanel = false
        var panelDelay = 1.0

        init(_ arguments: [String]) {
            func value(_ flag: String) -> String? {
                arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            }
            demo = value("--demo").map { Demo(named: $0) }
            open = value("--open").flatMap(Topic.init(rawValue:))
            settings = arguments.contains("--settings")
            light = arguments.contains("--light") ? true : arguments.contains("--dark") ? false : nil
            cycles = value("--cycles").flatMap(Int.init) ?? 0
            showsPanel = arguments.contains("--panel")
            panelDelay = value("--panel").flatMap(Double.init) ?? 1
        }
    }

    init(named name: String, now: Date = .now) {
        power = PowerSnapshot(date: now, percent: 64, systemMinutes: 455, macWatts: 8.9, batteryWatts: 9.2, chargeNow: 5500, chargeFull: 8600,
                              healthPercent: 97, cycles: 84, firstUse: now.addingTimeInterval(-210 * 86400), temperature: 30.5)
        limit = ChargeLimit(percent: 80, options: [80, 85, 90, 95, 100], on: true, paused: false)
        forecast = Forecast(minutes: 385, target: 0, source: .trend(minutes: 14))
        apps = [("Safari", "/System/Cryptexes/App/System/Applications/Safari.app", 2.4), ("Xcode", "/Applications/Xcode.app", 1.1), ("Music", "/System/Applications/Music.app", 0.42),
                ("Mail", "/System/Applications/Mail.app", 0.16), ("Notes", "/System/Applications/Notes.app", 0.03)]
            .map { AppEnergy(id: $0.0, name: $0.0, path: $0.1, watts: $0.2) }
        accessories = [
            Accessory(id: "a", name: "AirPods Pro", symbol: "airpodspro", parts: [.init(label: "L", percent: 80, charging: false, low: false), .init(label: "R", percent: 74, charging: false, low: false), .init(label: "Case", percent: 55, charging: false, low: false)]),
            Accessory(id: "k", name: "Magic Keyboard", symbol: "keyboard", parts: [.init(label: nil, percent: 18, charging: false, low: true)]),
        ]
        levels = Self.curve([(9, 71, true), (8, 80, true), (6.2, 80, true), (6.1, 80, false), (4, 77, false), (3.2, 74, false), (0, 64, false)], now: now, gap: 4.1...5.9)
        days = (0..<200).map { HealthDay(day: History.day(now.addingTimeInterval(Double($0 - 199) * 86400)), percent: 100 - $0 / 66, cycles: $0 / 2) }
        lost = (3, 199)

        func plug(_ percent: Int, charging: Bool) {
            power.percent = percent
            power.pluggedIn = true
            power.charging = charging
            power.batteryWatts = charging ? -51.4 : 0
            power.inputWatts = charging ? 63.1 : 11.8
            power.adapter = Adapter(watts: 96, volts: 20, amps: 4.7, port: "MagSafe")
            forecast = nil
        }
        switch name {
        case "low":
            (power.percent, power.batteryWatts, power.macWatts) = (9, 24.4, 23.8)
            forecast = Forecast(minutes: 27, target: 0, source: .trend(minutes: 15))
            levels = Self.curve([(9, 96, false), (6, 80, false), (3, 50, false), (0, 9, false)], now: now)
        case "charging":
            plug(52, charging: true)
            forecast = Forecast(minutes: 38, target: 80, source: .trend(minutes: 9))
            levels = Self.curve([(9, 88, false), (4, 60, false), (0.8, 21, false), (0.79, 21, true), (0, 52, true)], now: now)
        case "holding":
            plug(80, charging: false)
            levels = Self.curve([(9, 48, false), (6, 31, false), (5.9, 31, true), (4.6, 80, true), (0, 80, true)], now: now)
        case "topup":
            plug(86, charging: true)
            limit?.paused = true
            forecast = Forecast(minutes: 47, target: 100, source: .trend(minutes: 12))
            levels = Self.curve([(9, 80, true), (0.3, 80, true), (0, 86, true)], now: now)
        case "calibrating":
            plug(91, charging: true)
            limit?.calibrating = true
            forecast = Forecast(minutes: 24, target: 100, source: .trend(minutes: 12))
            levels = Self.curve([(9, 80, true), (7, 80, true), (6.9, 80, false), (1.6, 28, false), (1.5, 28, true), (0, 91, true)], now: now)
        case "weak":
            plug(43, charging: false)
            (power.batteryWatts, power.inputWatts, power.macWatts) = (12.3, 28.4, 40.2)
            power.adapter = Adapter(watts: 30, volts: 20, amps: 1.5, port: "USB-C")
        case "worn":
            (power.healthPercent, power.cycles, power.temperature) = (78, 1042, 41.2)
            days = (0..<700).map { HealthDay(day: History.day(now.addingTimeInterval(Double($0 - 699) * 86400)), percent: 96 - $0 / 39, cycles: 300 + $0) }
            lost = (17, 699)
            power.firstUse = now.addingTimeInterval(-1100 * 86400)
        case "service":
            (power.healthPercent, power.cycles) = (82, 690)
            days = (0..<700).map { HealthDay(day: History.day(now.addingTimeInterval(Double($0 - 699) * 86400)), percent: 96 - $0 / 50, cycles: 200 + $0 * 7 / 10) }
            lost = (14, 699)
            power.firstUse = now.addingTimeInterval(-900 * 86400)
            needsService = true
        case "long":
            apps[0].name = "Visual Studio Code — Insiders Edition With A Very Long Name"
            accessories = (0..<6).map { index in
                Accessory(id: "\(index)", name: "Alexandria’s Noise-Cancelling Headphones \(index)", symbol: "headphones",
                          parts: [.init(label: "L", percent: 100, charging: true, low: false), .init(label: "R", percent: 100, charging: true, low: false), .init(label: "Case", percent: 100, charging: false, low: false)])
            }
            forecast = Forecast(minutes: 1425, target: 0, source: .trend(minutes: 15))
        case "first":
            (levels, days, lost, apps, accessories, forecast, limit) = ([], [], nil, [], [], nil, nil)
            power.systemMinutes = nil
        case "none":
            (power.hasBattery, forecast, limit, accessories) = (false, nil, nil, [])
        default: break
        }
    }

    /// Fills in a point every few minutes between (hours ago, percent, plugged) marks.
    private static func curve(_ marks: [(Double, Double, Bool)], now: Date, gap: ClosedRange<Double>? = nil) -> [LevelPoint] {
        zip(marks, marks.dropFirst()).flatMap { a, b in
            stride(from: a.0, to: b.0, by: -0.1).compactMap { hours in
                if let gap, gap.contains(hours) { return nil }
                let share = (a.0 - hours) / (a.0 - b.0)
                return LevelPoint(time: now.addingTimeInterval(-hours * 3600), percent: Int((a.1 + share * (b.1 - a.1)).rounded()), plugged: a.2)
            }
        }
    }
}
