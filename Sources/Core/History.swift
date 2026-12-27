import Foundation

nonisolated struct LevelPoint: Codable, Equatable, Sendable {
    var time: Date
    var percent: Int
    var plugged: Bool
}

nonisolated struct HealthDay: Codable, Equatable, Sendable {
    var day: String
    var percent: Int
    var cycles: Int?
}

/// Battery level over the last week and one health reading a day. Plain files, on this Mac only.
final class History {
    private(set) var levels: [LevelPoint] = []
    private(set) var days: [HealthDay] = []
    private let folder: URL?
    private var levelsFile: URL? { folder?.appending(path: "levels.jsonl") }
    private var daysFile: URL? { folder?.appending(path: "health.json") }

    static var standardFolder: URL { URL.applicationSupportDirectory.appending(path: "Cellbar") }

    /// No folder keeps everything in memory, for demos and tests.
    init(folder: URL?, now: Date = .now) {
        self.folder = folder
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let decoder = JSONDecoder()
        if let levelsFile, let data = try? Data(contentsOf: levelsFile) {
            let all = data.split(separator: 10).compactMap { try? decoder.decode(LevelPoint.self, from: Data($0)) }
            levels = all.filter { now.timeIntervalSince($0.time) < 7 * 86400 }
            if levels.count != all.count { rewrite() }
        }
        if let daysFile, let data = try? Data(contentsOf: daysFile) { days = (try? decoder.decode([HealthDay].self, from: data)) ?? [] }
    }

    /// Writes only when the level or the charger changed, or every 10 minutes.
    func record(_ power: PowerSnapshot) {
        guard power.hasBattery else { return }
        if let last = levels.last, last.percent == power.percent, last.plugged == power.pluggedIn, power.date.timeIntervalSince(last.time) < 600 { return }
        let point = LevelPoint(time: power.date, percent: power.percent, plugged: power.pluggedIn)
        levels.append(point)
        append(point)
        if let health = power.healthPercent { record(HealthDay(day: Self.day(power.date), percent: health, cycles: power.cycles)) }
    }

    func record(_ day: HealthDay) {
        guard days.last?.day != day.day else { return }
        days.append(day)
        if let daysFile, let data = try? JSONEncoder().encode(days) { try? data.write(to: daysFile, options: .atomic) }
    }

    func add(older points: [LevelPoint]) {
        guard !points.isEmpty else { return }
        let known = Set(levels.map { Int($0.time.timeIntervalSince1970 / 60) })
        levels = (levels + points.filter { !known.contains(Int($0.time.timeIntervalSince1970 / 60)) }).sorted { $0.time < $1.time }
        rewrite()
    }

    /// Points of health lost since the first reading, once there are at least two weeks to compare.
    var lost: (points: Int, days: Int)? {
        guard let first = days.first, let last = days.last, let start = Self.date(first.day), let end = Self.date(last.day) else { return nil }
        let span = Int((end.timeIntervalSince(start) / 86400).rounded())
        return span >= 14 ? (first.percent - last.percent, span) : nil
    }

    private func append(_ point: LevelPoint) {
        guard let levelsFile, let line = try? JSONEncoder().encode(point) + [10] else { return }
        if let handle = try? FileHandle(forWritingTo: levelsFile) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else { try? line.write(to: levelsFile) }
    }

    private func rewrite() {
        guard let levelsFile else { return }
        let encoder = JSONEncoder()
        let data = levels.reduce(into: Data()) { all, point in if let line = try? encoder.encode(point) { all += line + [10] } }
        try? data.write(to: levelsFile, options: .atomic)
    }

    nonisolated private static let dayStyle = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
    nonisolated static func day(_ date: Date) -> String { date.formatted(dayStyle) }
    nonisolated static func date(_ day: String) -> Date? { try? Date(day, strategy: dayStyle) }
}

/// macOS keeps its own log of sleep, wake and charger events with the battery level in each. Reading it fills
/// the curve for hours when this app wasn't running, so the first launch isn't an empty chart.
nonisolated enum SystemLog {
    static func recent() async -> [LevelPoint] {
        await Task.detached(priority: .background) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", "/usr/bin/pmset -g log | /usr/bin/grep 'Charge:' | /usr/bin/tail -n 1500"]
            process.standardOutput = pipe
            process.qualityOfService = .background
            guard (try? process.run()) != nil else { return [] }
            let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
            process.waitUntilExit()
            return parse(String(decoding: data, as: UTF8.self), since: .now.addingTimeInterval(-2 * 86400))
        }.value
    }

    static func parse(_ text: String, since: Date) -> [LevelPoint] {
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        var points: [LevelPoint] = []
        for line in text.split(separator: "\n") {
            guard let match = line.firstMatch(of: /(?i)using (AC|BATT) ?\(Charge: ?(\d+)%?\)/),
                  let percent = Int(match.2), (0...100).contains(percent),
                  let time = dates.date(from: String(line.prefix(25))), time > since else { continue }
            let point = LevelPoint(time: time, percent: percent, plugged: match.1.uppercased() == "AC")
            if let last = points.last, last.percent == point.percent, last.plugged == point.plugged, time.timeIntervalSince(last.time) < 600 { continue }
            points.append(point)
        }
        return points
    }
}
