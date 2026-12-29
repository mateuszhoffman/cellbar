import Foundation
import UserNotifications

/// Two quiet warnings, each at most once per discharge or warm spell.
final class Alarm {
    private var saidLow = false
    private var saidHot = false
    private var hotReadings = 0

    enum Warning: Equatable { case low, hot }

    func allowed() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func check(_ power: PowerSnapshot, forecast: Forecast?) {
        for warning in warnings(power, forecast: forecast) {
            let content = UNMutableNotificationContent()
            switch warning {
            case .low:
                content.title = String(localized: "\(Wording.percent(power.percent)) battery left")
                content.body = forecast.map { String(localized: "About \(Wording.duration($0.minutes)) at this pace.") } ?? String(localized: "Time to find a charger.")
            case .hot:
                content.title = String(localized: "The battery is hot")
                content.body = String(localized: "It's at \(Wording.temperature(power.temperature ?? 0)). Some air, or a break from charging, will help it last.")
            }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(warning)", content: content, trigger: nil))
        }
    }

    func warnings(_ power: PowerSnapshot, forecast: Forecast?) -> [Warning] {
        var out: [Warning] = []
        let soon = forecast.map { $0.target == 0 && $0.minutes <= 30 } ?? false
        if power.pluggedIn { saidLow = false }
        else if !saidLow, power.percent <= 20 || soon { saidLow = true; out.append(.low) }

        if let temperature = power.temperature {
            hotReadings = temperature >= Wording.hot ? hotReadings + 1 : 0
            if temperature < Wording.hot - 4 { saidHot = false }
            if !saidHot, hotReadings >= 3 { saidHot = true; out.append(.hot) }
        }
        return out
    }
}
