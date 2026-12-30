import AppKit
import Observation
import ServiceManagement

enum Readout: String, CaseIterable, Identifiable {
    case icon, percent, time, watts
    var id: Self { self }
    var label: String {
        switch self {
        case .icon: String(localized: "Icon only")
        case .percent: String(localized: "Percent")
        case .time: String(localized: "Time left")
        case .watts: String(localized: "Watts")
        }
    }
}

enum Topic: String, CaseIterable { case power, apps, health, limit }

@Observable
final class Store {
    private(set) var power = PowerSnapshot()
    private(set) var limit: ChargeLimit?
    private(set) var forecast: Forecast?
    private(set) var apps: [AppEnergy] = []
    private(set) var accessories: [Accessory] = []
    private(set) var levels: [LevelPoint] = []
    private(set) var days: [HealthDay] = []
    private(set) var lost: (points: Int, days: Int)?
    /// macOS's own verdict on the battery.
    private(set) var needsService = false
    /// Set when macOS refused something, with a way out.
    private(set) var problem: String?
    private(set) var busy = false

    var open: Topic?
    var showsSettings = false
    var readout: Readout { didSet { defaults.set(readout.rawValue, forKey: "readout"); retime(); onChange() } }
    var iconStyle: IconStyle { didSet { defaults.set(iconStyle.rawValue, forKey: "iconStyle"); onChange() } }
    var usesColour: Bool { didSet { defaults.set(usesColour, forKey: "usesColour"); onChange() } }
    private(set) var alerts: Bool
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    let updater = Updater()
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored let isDemo: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let history: History
    @ObservationIgnored private let meter = EnergyMeter()
    @ObservationIgnored private var tracker = ChargeTracker()
    @ObservationIgnored private var events: PowerEvents?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let plugIn = PlugInWatch()
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var lastScan = Date.distantPast
    @ObservationIgnored private var limitRead = Date.distantPast
    @ObservationIgnored private var serviceRead = Date.distantPast
    @ObservationIgnored private var panelOpen = false
    @ObservationIgnored private var screenOn = true
    @ObservationIgnored private let alarm = Alarm()

    var state: PowerState { PowerState(power, limit: limit) }

    init(demo: Demo? = nil) {
        isDemo = demo != nil
        defaults = demo == nil ? .standard : UserDefaults(suiteName: "io.github.mateuszhoffman.cellbar.demo")!
        history = History(folder: demo == nil ? History.standardFolder : nil)
        readout = Readout(rawValue: defaults.string(forKey: "readout") ?? "") ?? .percent
        iconStyle = IconStyle(rawValue: defaults.string(forKey: "iconStyle") ?? "") ?? .bars
        usesColour = defaults.object(forKey: "usesColour") as? Bool ?? true
        alerts = defaults.bool(forKey: "alerts")
        if let demo {
            (power, limit, forecast, apps, accessories, levels, days, lost, needsService) =
                (demo.power, demo.limit, demo.forecast, demo.apps, demo.accessories, demo.levels, demo.days, demo.lost, demo.needsService)
        }
    }

    // MARK: Live data

    func start() {
        guard !isDemo else { return }
        refresh()
        loadService()
        events = PowerEvents { [weak self] in self?.refresh() }
        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Time asleep says nothing about the pace now.
                self.tracker.reset()
                Task { await self.meter.reset() }
                self.refresh()
            }
        }
        for (name, on) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.screensDidWakeNotification, true)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenOn = on; self?.retime() }
            }
        }
        retime()
        loadLimit()
        let newest = history.levels.dropLast().last?.time ?? .distantPast
        if Date.now.timeIntervalSince(newest) > 1800 {
            Task {
                history.add(older: await SystemLog.recent())
                levels = history.levels
            }
        }
    }

    private func refresh() {
        let before = power
        let now = PowerReader.read()
        power = now
        tracker.add(now)
        history.record(now)
        if levels.count != history.levels.count { levels = history.levels }
        if days.count != history.days.count { days = history.days; lost = history.lost }
        forecast = tracker.forecast(now, target: limit?.target ?? 100)
        if ChargeLimit.isStale(before, now, read: limitRead) { loadLimit() }
        plugIn.saw(before, now) { [weak self] in self?.refresh(); return self?.power }
        if now.date.timeIntervalSince(lastScan) >= 55 { scan() }
        if alerts { alarm.check(now, forecast: forecast) }
        onChange()
    }

    private func scan() {
        lastScan = .now
        Task {
            await meter.scan()
            if panelOpen { apps = await meter.usage().filter { $0.watts >= 0.01 } }
        }
    }

    /// The only repeating timer (PlugInWatch looks a few times, then stops). It runs while the panel is open, or slowly when the menu bar shows live watts.
    private func retime() {
        guard !isDemo else { return }
        timer?.invalidate()
        timer = nil
        guard screenOn, panelOpen || readout == .watts else { return }
        let every: TimeInterval = panelOpen ? 2 : 5
        let next = Timer(timeInterval: every, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        next.tolerance = every / 5
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func tick() {
        ticks += 1
        refresh()
        guard panelOpen, ticks % 2 == 0 else { return }
        scan()
        accessories = Accessories.read()
    }

    func panelWillOpen() {
        guard !isDemo else { return }
        panelOpen = true
        problem = nil
        opensAtLogin = SMAppService.mainApp.status == .enabled
        updater.refresh()
        accessories = Accessories.read()
        refresh()
        scan()
        loadLimit()
        loadService()
        retime()
    }

    func panelDidClose() {
        panelOpen = false
        open = nil
        showsSettings = false
        retime()
    }

    /// Changes once in a battery's life, so once a day is plenty.
    private func loadService() {
        guard power.hasBattery, Date.now.timeIntervalSince(serviceRead) >= 86400 else { return }
        serviceRead = .now
        Task { if let answer = await ServiceAdvice.read() { needsService = answer } }
    }

    // MARK: Controls

    private func loadLimit() {
        guard !isDemo, !busy else { return }
        limitRead = .now
        Task {
            let now = await Self.readLimit()
            // A change that started meanwhile reads the limit itself.
            guard !busy, now != limit else { return }
            limit = now
            forecast = tracker.forecast(power, target: limit?.target ?? 100)
            onChange()
        }
    }

    @concurrent private static func readLimit() async -> ChargeLimit? {
        ChargeLimit(percent: NativePower.chargeLimit(), state: NativePower.chargeLimitState(),
                    chargingState: NativePower.chargingState(), options: NativePower.availableLimits().map(\.intValue))
    }

    /// Runs a change, then asks macOS what is true now instead of assuming it worked.
    private func change(_ failure: String, _ action: @escaping @concurrent @Sendable () async -> Bool, worked: @escaping (Store) -> Bool = { _ in true }) {
        guard !isDemo, !busy else { return }
        busy = true
        problem = nil
        Task {
            let accepted = await action()
            try? await Task.sleep(for: .milliseconds(400))
            limit = await Self.readLimit()
            busy = false
            refresh()
            if !accepted || !worked(self) { problem = failure }
        }
    }

    func setLimit(_ percent: Int) {
        change(String(localized: "macOS didn't accept that limit."), { NativePower.setChargeLimit(percent) },
               worked: { $0.limit?.percent == percent })
    }

    func topUp() { change(String(localized: "macOS didn't start the top-up."), { NativePower.pauseChargeLimit() }, worked: { $0.limit?.target == 100 }) }
    func endTopUp() { change(String(localized: "macOS didn't restore the limit."), { NativePower.resumeChargeLimit() }, worked: { $0.limit?.paused == false }) }

    func toggleLowPower() {
        let on = !power.lowPowerMode
        change(String(localized: "macOS didn't switch Low Power Mode."), { NativePower.setLowPowerMode(on) }, worked: { $0.power.lowPowerMode == on })
    }

    func openBatterySettings() { openSettings("com.apple.Battery-Settings.extension") }
    func openMenuBarSettings() { openSettings("com.apple.ControlCenter-Settings.extension") }
    private func openSettings(_ pane: String) {
        if !isDemo, let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }

    func setAlerts(_ on: Bool) {
        guard !isDemo else { return }
        Task {
            alerts = on ? await alarm.allowed() : false
            defaults.set(alerts, forKey: "alerts")
            problem = on && !alerts ? String(localized: "Notifications are off for Cellbar in System Settings.") : nil
        }
    }

    func setOpensAtLogin(_ on: Bool) {
        guard !isDemo else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { problem = String(localized: "macOS didn't change the login setting.") }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
