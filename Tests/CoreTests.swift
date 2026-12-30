import AppKit
import SwiftUI
import Testing
import Sparkle
@testable import Cellbar

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

struct ForecastTests {
    /// Replays the real pace: macOS updates the gauge once a minute.
    private func drain(perMinute: Double, minutes: Int, from charge: Double = 4000) -> (ChargeTracker, PowerSnapshot) {
        var tracker = ChargeTracker(), power = PowerSnapshot()
        for minute in 0...minutes {
            power = PowerSnapshot(date: at(Double(minute)), percent: 50, systemMinutes: 99, chargeNow: charge - Double(minute) * perMinute, chargeFull: 8000)
            tracker.add(power)
        }
        return (tracker, power)
    }

    @Test func usesTheTrendOnceThereIsOne() {
        let (tracker, power) = drain(perMinute: 20, minutes: 10)
        #expect(tracker.forecast(power, target: 80) == Forecast(minutes: 190, target: 0, source: .trend(minutes: 10)))
    }

    @Test func usesMacOSUntilThen() {
        let (tracker, power) = drain(perMinute: 20, minutes: 3)
        #expect(tracker.forecast(power, target: 80) == Forecast(minutes: 99, target: 0, source: .system))
    }

    @Test func forgetsOldUse() {
        var (tracker, power) = drain(perMinute: 60, minutes: 15)
        for minute in 16...31 {
            power.date = at(Double(minute)); power.chargeNow! -= 10
            tracker.add(power)
        }
        #expect(tracker.rate?.perMinute == 10)
    }

    @Test func startsOverWhenPluggedIn() {
        var (tracker, power) = drain(perMinute: 20, minutes: 10)
        power.pluggedIn = true; power.charging = true
        tracker.add(power)
        #expect(tracker.rate == nil)
        #expect(tracker.forecast(power, target: 80) == nil, "macOS's time is to 100%, so it must not be shown for an 80% limit")
        #expect(tracker.forecast(power, target: 100)?.source == .system)
    }

    @Test func chargesTowardsTheLimit() {
        var tracker = ChargeTracker(), power = PowerSnapshot()
        for minute in 0...5 {
            power = PowerSnapshot(date: at(Double(minute)), percent: 50, pluggedIn: true, charging: true, chargeNow: 4000 + Double(minute) * 80, chargeFull: 8000)
            tracker.add(power)
        }
        #expect(tracker.forecast(power, target: 80)?.minutes == 25)
        #expect(tracker.forecast(power, target: 100)!.minutes > 45, "the last part is slower")
    }
}

struct StateTests {
    private let limit = ChargeLimit(percent: 80, options: [80, 100], on: true, paused: false)

    @Test func knowsHoldingFromStuck() {
        #expect(PowerState(PowerSnapshot(percent: 80, pluggedIn: true), limit: limit) == .holding(80))
        #expect(PowerState(PowerSnapshot(percent: 40, pluggedIn: true), limit: limit) == .waiting)
        #expect(PowerState(PowerSnapshot(percent: 80, pluggedIn: true), limit: nil) == .waiting)
        #expect(PowerState(PowerSnapshot(percent: 100, pluggedIn: true), limit: nil) == .full)
        #expect(PowerState(PowerSnapshot(percent: 80), limit: limit) == .battery)
    }

    /// Reported: hours on the charger at the 80% limit and still "Charging". macOS kept topping the battery up: minutes at
    /// 19 W, then a current that wobbled around zero, with its flag switching on and off. These are readings from that Mac.
    @Test func restingAtTheLimitIsHolding() {
        for watts in [-7.4, -4.8, -2.4, -0.2, 0.5, 3.6, 5.6, 8.7] {
            for flag in [true, false] {
                let charging = PowerReader.isCharging(flag: flag, pluggedIn: true, batteryWatts: watts)
                func state(_ percent: Int, _ limit: ChargeLimit?) -> PowerState {
                    PowerState(PowerSnapshot(percent: percent, pluggedIn: true, charging: charging, batteryWatts: watts), limit: limit)
                }
                #expect(state(80, limit) == .holding(80))
                #expect(state(81, limit) == .holding(80))
                #expect(state(100, nil) == .full)
            }
        }
        for watts in [-27.8, -19.1, -13.2] {
            let topping = PowerSnapshot(percent: 80, pluggedIn: true, charging: true, batteryWatts: watts)
            #expect(PowerState(topping, limit: limit) == .holding(80))
            #expect(PowerState(topping, limit: nil) == .charging)
        }
        // Real charging still shows: well past the limit, up to 100%, and with a weak charger below the limit.
        #expect(PowerState(PowerSnapshot(percent: 85, pluggedIn: true, charging: true, batteryWatts: -40), limit: limit) == .pastLimit(80))
        #expect(PowerState(PowerSnapshot(percent: 100, pluggedIn: true, charging: true, batteryWatts: -40), limit: nil) == .charging)
        #expect(PowerState(PowerSnapshot(percent: 60, pluggedIn: true, charging: true, batteryWatts: -4), limit: limit) == .charging)
    }

    /// Seen on a real charger: 71 W going in while macOS still said "not charging".
    @Test func trustsTheCurrentBeforeTheFlag() {
        #expect(PowerReader.isCharging(flag: false, pluggedIn: true, batteryWatts: -71))
        #expect(!PowerReader.isCharging(flag: false, pluggedIn: true, batteryWatts: 0.1))
        #expect(!PowerReader.isCharging(flag: false, pluggedIn: true, batteryWatts: 12))
        #expect(!PowerReader.isCharging(flag: true, pluggedIn: false, batteryWatts: 12))
    }

    /// Seen on a real Mac: 100% and 38 W going in, while macOS still answered "limit 80%, on". Its other answer, 18, had the reason.
    @Test func saysWhenMacOSIgnoresTheLimit() throws {
        let limit = try #require(ChargeLimit(percent: 80, state: 1, chargingState: 18, options: [80, 100]))
        #expect(limit.target == 100)
        #expect(Wording.limit(limit) == "Paused to calibrate")
        for percent in [40, 80, 100] {
            #expect(PowerState(PowerSnapshot(percent: percent, pluggedIn: true, charging: true), limit: limit) == .calibrating)
        }
        #expect(PowerState(PowerSnapshot(percent: 100, pluggedIn: true), limit: limit) == .full)
        #expect(PowerState(PowerSnapshot(percent: 90), limit: limit) == .battery)
    }

    @Test func anUnknownChargingStateKeepsTheLimit() {
        for state in [-1, 0, 1] { #expect(ChargeLimit(percent: 80, state: 1, chargingState: state, options: [80, 100]) == limit) }
        #expect(ChargeLimit(percent: 80, state: 0, chargingState: 18, options: [80, 100])?.calibrating == false)
        #expect(ChargeLimit(percent: -1, state: 1, chargingState: 18, options: [80, 100]) == nil)
    }

    @Test func neverCallsItPlainChargingAboveTheLimit() {
        func state(_ percent: Int) -> PowerState { PowerState(PowerSnapshot(percent: percent, pluggedIn: true, charging: true), limit: limit) }
        #expect(state(79) == .charging)
        #expect(state(81) == .holding(80), "one percent over is normal")
        #expect(state(100) == .pastLimit(80))
    }

    /// macOS set the limit aside a minute after the plug went in; one reading at that moment missed it.
    @Test func asksAgainAboutTheLimitOnACharger() {
        let start = Date(timeIntervalSince1970: 0)
        func at(_ seconds: Double, _ plugged: Bool) -> PowerSnapshot { PowerSnapshot(date: start + seconds, percent: 50, pluggedIn: plugged) }
        #expect(ChargeLimit.isStale(at(0, false), at(1, true), read: start))
        #expect(!ChargeLimit.isStale(at(1, true), at(3, true), read: start))
        #expect(ChargeLimit.isStale(at(1, true), at(60, true), read: start))
        #expect(!ChargeLimit.isStale(at(1, false), at(600, false), read: start), "nothing to ask on battery")
    }

    @Test func aPausedLimitChargesToFull() {
        var paused = limit
        paused.paused = true
        #expect(paused.target == 100)
    }
}

/// Plugging in used to leave the icon white until the next percent, because the only reading came before the current.
@MainActor struct PlugInTests {
    private let unplugged = PowerSnapshot(percent: 77)
    private let waiting = PowerSnapshot(percent: 77, pluggedIn: true)
    private let charging = PowerSnapshot(percent: 77, pluggedIn: true, charging: true)

    /// Feeds readings the way Store does and returns how many extra looks were taken.
    private func looks(from before: PowerSnapshot, to first: PowerSnapshot, then later: [PowerSnapshot]) async -> (count: Int, last: PowerSnapshot) {
        let watch = PlugInWatch(wait: { _ in })
        var power = before, count = 0
        func read(_ next: PowerSnapshot) {
            let old = power
            power = next
            watch.saw(old, next) {
                read(later[min(count, later.count - 1)])
                count += 1
                return power
            }
        }
        read(first)
        await watch.task?.value
        return (count, power)
    }

    @Test func noticesChargingThatStartsLate() async {
        let result = await looks(from: unplugged, to: waiting, then: [waiting, waiting, charging])
        #expect(result.count == 3)
        #expect(result.last.charging)
        #expect(BatteryIcon(power: result.last, state: PowerState(result.last, limit: nil), showsNumber: true).plug == .charging)
    }

    @Test func givesUpWhenHolding() async {
        #expect(await looks(from: unplugged, to: waiting, then: [waiting]).count == PlugInWatch.pauses.count)
    }

    @Test func stopsWhenUnplugged() async {
        #expect(await looks(from: unplugged, to: waiting, then: [unplugged]).count == 1)
    }

    @Test func onlyLooksAfterPluggingIn() async {
        #expect(await looks(from: unplugged, to: charging, then: [charging]).count == 0)
        #expect(await looks(from: waiting, to: waiting, then: [charging]).count == 0)
    }
}

struct WordingTests {
    @Test func numbers() {
        #expect(Wording.watts(-9.24) == "9.2 W")
        #expect(Wording.watts(24.4) == "24 W")
        #expect(Wording.watts(nil) == "Not available")
        #expect(Wording.duration(64) == "1 hr 5 min")
        #expect(Wording.duration(59) == "1 hr")
        #expect(Wording.duration(8) == "8 min")
        #expect(Wording.clock(64) == "1:05")
    }

    @Test func healthAdvice() {
        #expect(Wording.health(percent: 100, cycles: 6, temperature: 26, lost: nil).contains("As good as new"))
        #expect(Wording.health(percent: 78, cycles: 900, temperature: 26, lost: (3, 300)).contains("replacement"))
        #expect(Wording.health(percent: 100, cycles: 6, temperature: 43, lost: nil).contains("warm"))
        #expect(Wording.health(percent: nil, cycles: nil, temperature: nil, lost: nil).contains("isn't reporting"))
        #expect(Wording.health(percent: 97, cycles: 6, temperature: 26, lost: nil, needsService: true).contains("serviced"))
    }

    @Test(arguments: [("Good", false), ("Fair", true), ("Poor", true), ("Check Battery", true), ("Something new", nil)] as [(String, Bool?)])
    func readsTheServiceVerdict(word: String, expected: Bool?) {
        let report = #"{"SPPowerDataType":[{"_name":"spbattery_information","sppower_battery_health_info":{"sppower_battery_health":"\#(word)"}},{"_name":"sppower_information"}]}"#
        #expect(ServiceAdvice.parse(Data(report.utf8)) == expected)
        #expect(ServiceAdvice.parse(Data()) == nil)
    }

    @Test func firstUseIsADateOrNothing() throws {
        let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let date = try #require(PowerReader.firstUse(seconds: 819_590_400, now: now))
        #expect(Wording.month(date) == "December 2026")
        // Midnight UTC on the 1st is still the month before in America.
        #expect(Wording.month(Date(timeIntervalSinceReferenceDate: 820_454_400)) == "January 2027")
        for seconds in [nil, 0, 900_000_000] as [Double?] { #expect(PowerReader.firstUse(seconds: seconds, now: now) == nil) }
    }
}

/// Asked for by a user with a Polish Mac.
struct LanguageTests {
    nonisolated private static let languages = ["en", "pl", "de", "es"]
    private func bundle(_ language: String) throws -> Bundle {
        try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
    }

    @Test(arguments: [("pl", "Ładowanie"), ("de", "Wird geladen"), ("es", "Cargando")]) func isInTheApp(language: String, charging: String) throws {
        #expect(try bundle(language).localizedString(forKey: "Charging", value: nil, table: nil) == charging)
    }

    @Test(arguments: [("en", 1, "1 day."), ("en", 2, "2 days."), ("pl", 1, "1 dnia."), ("pl", 3, "3 dni."), ("de", 1, "1 Tag."), ("de", 9, "9 Tagen."), ("es", 1, "1 día."), ("es", 9, "9 días.")])
    func countsDays(language: String, days: Int, expected: String) throws {
        let format = try bundle(language).localizedString(forKey: "Down %@ in %lld days. Some loss over the years is normal.", value: nil, table: nil)
        let text = String(format: format, locale: Locale(identifier: language), "3%", days)
        #expect(text.contains(expected) && text.contains("3%"))
    }

    /// These share one line with something else and are cut off when too long.
    @Test(arguments: languages) func fitsThePanel(language: String) throws {
        let bundle = try bundle(language)
        func width(_ key: String) -> CGFloat {
            let text = bundle.localizedString(forKey: key, value: nil, table: nil).replacingOccurrences(of: "%@", with: "100 %")
            return (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width
        }
        for state in ["On battery, Low Power Mode", "On battery"] { #expect(width(state) + width("left at this pace") < 280, "\(state)") }
        for state in ["Charging", "Charging to calibrate", "Charging past your %@ limit"] { #expect(width(state) + width("until %@") < 280, "\(state)") }
        for label in ["From the charger", "The Mac is using", "Going into the battery", "Coming from the battery", "Charger mode", "Leaving the battery",
                      "Time left, says macOS", "Holds, compared with new", "Charge cycles", "First use"] { #expect(width(label) < 175, "\(label)") }
        for value in ["Paused to calibrate", "Paused for a top-up"] { #expect(width("Charge limit") + width(value) < 225, "\(value)") }
        #expect(width("Battery health") + width("Needs service") < 212)
        for choice in ["Icon only", "Percent", "Time left", "Watts"] { #expect(width(choice) < 66, "\(choice)") }
        for setting in ["Green while charging", "Warn me when low or hot", "Open at login", "Check for updates daily"] { #expect(width(setting) < 235, "\(setting)") }
        #expect(width("Quit Cellbar") + width("Check for Updates") < 235)
        for button in ["Turn Off Low Power Mode", "Low Power Mode", "Stop at %@ Again", "Top Up to %@"] { #expect(width(button) < 185, "\(button)") }
    }
}

/// Always at 2x, so the result doesn't depend on the screen the tests run on.
private func raster(_ image: NSImage) throws -> NSBitmapImageRep {
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * 2, pixelsHigh: Int(image.size.height) * 2, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = image.size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    return rep
}

struct IconTests {
    private func icon(_ percent: Int, plugged: Bool = false) -> BatteryIcon {
        let power = PowerSnapshot(percent: percent, pluggedIn: plugged, charging: plugged)
        return BatteryIcon(power: power, state: PowerState(power, limit: nil), showsNumber: true)
    }

    /// Reads the drawn cells back: the lit share, compared with a full icon, is the level, whatever the shape.
    @Test(arguments: IconStyle.allCases, [80, 60, 40, 20]) func litCellsMatchTheLevel(style: IconStyle, percent: Int) throws {
        func lit(_ percent: Int) throws -> Double {
            var icon = icon(percent)
            icon.style = style
            icon.showsNumber = false
            let rep = try raster(icon.image())
            // The tip of Pack is not a cell.
            let pixels = (0..<(style == .pack ? 53 : rep.pixelsWide)).flatMap { x in (0..<rep.pixelsHigh).map { rep.colorAt(x: x, y: $0)?.alphaComponent ?? 0 } }
            return Double(pixels.count { $0 > 0.65 })
        }
        #expect(try abs(lit(percent) / lit(100) - Double(percent) / 100) < 0.05)
    }

    /// Whatever the style, a different level or plug state must look different, and nothing may be blank.
    @Test(arguments: IconStyle.allCases) func everyStyleTellsStatesApart(style: IconStyle) throws {
        func pixels(_ percent: Int, plugged: Bool = false, held: Bool = false, number: Bool) throws -> Data {
            var icon = icon(percent, plugged: plugged)
            if held { icon = BatteryIcon(power: PowerSnapshot(percent: percent, pluggedIn: true), state: .holding(80), showsNumber: true) }
            icon.style = style
            icon.showsNumber = number
            let image = icon.image()
            #expect(image.size.width <= 75 && image.size.height == 16)
            return try #require(raster(image).tiffRepresentation)
        }
        for number in [true, false] {
            let looks = try [pixels(100, number: number), pixels(80, number: number), pixels(40, number: number), pixels(10, number: number),
                             pixels(80, plugged: true, number: number), pixels(80, held: true, number: number)]
            #expect(Set(looks).count == looks.count)
        }
    }

    @Test func theMenuHasWhatPeopleLookFor() {
        let owner = AppMenu(store: Store(demo: Demo(named: "battery")), onSettings: {}), menu = owner.make()
        let titles = menu.items.map(\.title)
        #expect(["Icon Style", "Settings…", "Open at Login", "Check for Updates…", "Quit Cellbar"].allSatisfy(titles.contains))
        #expect(menu.items.first?.submenu?.items.count == IconStyle.allCases.count)
        #expect(menu.items.filter { !$0.isSeparatorItem && $0.submenu == nil }.allSatisfy { $0.target === owner && $0.action != nil })
    }

    @Test func colourOnlyMeansLowOrCharging() {
        #expect(icon(50).image().isTemplate)
        #expect(!icon(12).image().isTemplate)
        #expect(!icon(50, plugged: true).image().isTemplate)
        let held = PowerSnapshot(percent: 80, pluggedIn: true)
        #expect(BatteryIcon(power: held, state: .holding(80), showsNumber: true).image().isTemplate)
    }
}

/// Without these the app can never update itself again, and nobody would notice until the next release.
struct UpdateTests {
    @Test func theAppKnowsWhereUpdatesComeFrom() throws {
        let info = try #require(Bundle.main.infoDictionary)
        #expect(info["SUFeedURL"] as? String == "https://github.com/mateuszhoffman/cellbar/releases/latest/download/appcast.xml")
        #expect((info["SUPublicEDKey"] as? String).flatMap { Data(base64Encoded: $0) }?.count == 32)
        #expect(info["CFBundleVersion"] as? String == info["CFBundleShortVersionString"] as? String)
    }

    /// Reported: "Install Update" was clicked and nothing happened, because a second question waited behind other windows.
    @Test func oneClickInstalls() {
        var answer: SPUUserUpdateChoice?
        OneClickDriver(hostBundle: .main, delegate: nil).showReady { answer = $0 }
        #expect(answer == .install)
    }
}

/// Reported: the gear opened a small misaligned menu. One click has to land on the Settings page.
struct PanelTests {
    @Test func theGearOpensSettings() async throws {
        let store = Store(demo: Demo(named: "battery"))
        let host = NSHostingView(rootView: PanelView(store: store) { _ in })
        host.frame = NSRect(x: 0, y: 0, width: PanelController.width, height: host.fittingSize.height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: PanelController.width - 38, y: 28), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.showsSettings)
    }
}

struct AccessoryTests {
    private func pod(_ side: String, _ percent: Int) -> [String: Any] { ["Part Identifier": side, "Current Capacity": percent, "Max Capacity": 100, "Is Charging": false] }
    private func airpods(_ left: Int, _ right: Int) -> [[String: Any]] {
        [["Type": "Accessory Source", "Group Identifier": "g", "Part Identifier": "Case", "Name": "My AirPods Pro 3 Case", "Current Capacity": 100, "Max Capacity": 100, "Is Charging": true],
         ["Type": "Accessory Source", "Group Identifier": "g", "Part Identifier": "Combined", "Name": "My AirPods Pro 3", "Accessory Category": "Headset", "Current Capacity": left, "Max Capacity": 100, "Combined Parts": [pod("Left", left), pod("Right", right)]]]
    }

    @Test func budsAndCaseAreOneLine() {
        let found = Accessories.group(airpods(80, 70))
        #expect(found.count == 1)
        #expect(found[0].name == "My AirPods Pro 3")
        #expect(found[0].symbol == "airpodspro")
        #expect(found[0].parts.map(\.label) == ["L", "R", "Case"])
        #expect(found[0].parts.map(\.percent) == [80, 70, 100])
    }

    @Test func equalBudsShowOnce() { #expect(Accessories.group(airpods(80, 80))[0].parts.map(\.label) == [nil, "Case"]) }
}

struct HistoryTests {
    @Test func readsTheSystemLog() {
        let log = """
        2026-12-27 13:15:19 +0100 Wake                	Wake from Deep Idle [CDNVA] : due to pwrbtn Using BATT (Charge:12%)
        2026-12-27 13:15:20 +0100 Assertions          	Summary- [System: PrevIdle] Using Batt(Charge: 12)
        2026-12-27 13:37:56 +0100 Assertions          	Summary- [System: PrevIdle] Using AC(Charge: 9)
        nonsense
        """
        let points = SystemLog.parse(log, since: .distantPast)
        #expect(points.map(\.percent) == [12, 9])
        #expect(points.map(\.plugged) == [false, true])
    }

    @Test func survivesARestart() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = History(folder: folder, now: start)
        for minute in 0..<5 { first.record(PowerSnapshot(date: at(Double(minute)), percent: 50 - minute, healthPercent: 99, cycles: 6)) }
        first.record(PowerSnapshot(date: at(5), percent: 46))
        let second = History(folder: folder, now: at(10))
        #expect(second.levels.map(\.percent) == [50, 49, 48, 47, 46])
        #expect(second.days.count == 1)
        #expect(History(folder: folder, now: at(8 * 24 * 60)).levels.isEmpty)
    }

    @Test func curveMarksSilenceAsAGap() {
        let levels = [LevelPoint(time: at(-120), percent: 60, plugged: false), LevelPoint(time: at(-110), percent: 58, plugged: false), LevelPoint(time: at(-10), percent: 52, plugged: false)]
        let forecast = Forecast(minutes: 100, target: 0, source: .system)
        let line = CurveLine(levels: levels, power: PowerSnapshot(date: start, percent: 50), scale: CurveScale(now: start, past: 8 * 3600, forecast: forecast), forecast: forecast)
        #expect(line.runs.map(\.kind) == [.draining, .gap, .draining])
        #expect(line.isGap(at: at(-60)))
        #expect(line.level(at: at(-60)) == 55)
        #expect(line.level(at: at(50)) == 25)
        #expect(line.level(at: at(-300)) == nil)
    }
}

struct AlarmTests {
    @Test func warnsOncePerDischarge() {
        let alarm = Alarm()
        var power = PowerSnapshot(percent: 21, temperature: 30)
        #expect(alarm.warnings(power, forecast: nil).isEmpty)
        power.percent = 20
        #expect(alarm.warnings(power, forecast: nil) == [.low])
        power.percent = 19
        #expect(alarm.warnings(power, forecast: nil).isEmpty)
    }

    @Test func heatHasToLast() {
        let alarm = Alarm()
        let power = PowerSnapshot(percent: 60, temperature: 41)
        #expect((0..<4).map { _ in alarm.warnings(power, forecast: nil) } == [[], [], [.hot], []])
    }
}

/// These read this Mac's real hardware, because fields have moved between macOS versions before.
struct HardwareTests {
    @Test func readsThisMac() {
        let power = PowerReader.read()
        guard power.hasBattery else { return }
        #expect((0...100).contains(power.percent))
        #expect(power.batteryWatts != nil)
        #expect(power.macWatts != nil)
        #expect(power.healthPercent != nil)
        #expect(power.chargeNow != nil)
        #expect(power.temperature.map { $0 > 5 && $0 < 60 } == true)
    }

    @Test func macOSGivesAVerdict() async {
        guard PowerReader.read().hasBattery else { return }
        #expect(await ServiceAdvice.read() != nil)
    }

    @Test func helpersBelongToTheirApp() {
        #expect(EnergyMeter.bundle(in: "/Applications/Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper") == "/Applications/Chrome.app")
        #expect(EnergyMeter.bundle(in: "/usr/bin/python3") == nil)
    }
}
