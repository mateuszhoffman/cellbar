import Foundation

/// Whether macOS recommends service for the battery: the "Condition" in System Information.
/// Asked through Apple's own tool, because the power source list doesn't carry it on macOS 27.
nonisolated enum ServiceAdvice {
    @concurrent static func read() async -> Bool? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/sbin/system_profiler")
        process.arguments = ["-json", "SPPowerDataType"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .background
        guard (try? process.run()) != nil else { return nil }
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return parse(data)
    }

    /// The JSON has the same words in every language. Nil when macOS gives no verdict or one we don't know.
    static func parse(_ data: Data) -> Bool? {
        guard let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = report["SPPowerDataType"] as? [[String: Any]],
              let health = sections.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first else { return nil }
        switch health["sppower_battery_health"] as? String {
        case "Good": return false
        case "Fair", "Poor", "Check Battery": return true
        default: return nil
        }
    }
}
