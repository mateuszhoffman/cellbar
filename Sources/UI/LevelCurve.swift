import SwiftUI

/// The last hours as a solid line, the next ones as a dashed estimate.
struct LevelCurve: View {
    let store: Store
    @State private var pointer: CGFloat?

    private static let past: TimeInterval = 8 * 3600
    private static let height: CGFloat = 64

    var body: some View {
        let scale = CurveScale(now: store.power.date, past: Self.past, forecast: store.forecast)
        let line = CurveLine(levels: store.levels, power: store.power, scale: scale, forecast: store.forecast)
        VStack(spacing: 4) {
            Canvas { context, size in draw(line, scale: scale, context: context, size: size) }
                .frame(height: Self.height)
                .overlay { hover }
            caption(line, scale: scale)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(height: 14)
        }
        .accessibilityElement()
        .accessibilityLabel("Battery level over the last 8 hours")
        .accessibilityValue(ending(scale) ?? String(localized: "\(Wording.percent(store.power.percent)) now"))
    }

    private var hover: some View {
        GeometryReader { area in
            Color.clear.contentShape(.rect)
                .onContinuousHover { phase in
                    if case .active(let point) = phase { pointer = min(max(point.x / area.size.width, 0), 1) } else { pointer = nil }
                }
        }
    }

    @ViewBuilder private func caption(_ line: CurveLine, scale: CurveScale) -> some View {
        if let pointer {
            let time = scale.date(at: pointer)
            HStack(spacing: 4) {
                Text(time, format: .dateTime.hour().minute())
                if let level = line.level(at: time) {
                    Text(Wording.percent(Int(level.rounded()))).foregroundStyle(.primary)
                    if time > scale.now { Text("estimated") } else if line.isGap(at: time) { Text("not recorded, in between") }
                } else { Text("not recorded") }
                Spacer()
            }
        } else {
            HStack {
                Text(scale.start, format: .dateTime.hour().minute())
                Spacer()
                Text(ending(scale) ?? String(localized: "Now"))
            }
        }
    }

    private func ending(_ scale: CurveScale) -> String? {
        guard let forecast = store.forecast else { return nil }
        let time = scale.now.addingTimeInterval(Double(Wording.rounded(forecast.minutes)) * 60).formatted(date: .omitted, time: .shortened)
        return forecast.target == 0 ? String(localized: "Empty around \(time)") : String(localized: "\(Wording.percent(forecast.target)) around \(time)")
    }

    private func draw(_ line: CurveLine, scale: CurveScale, context: GraphicsContext, size: CGSize) {
        let inset: CGFloat = 4
        func place(_ point: CurveLine.Point) -> CGPoint {
            CGPoint(x: scale.position(of: point.time) * size.width, y: inset + (1 - point.percent / 100) * (size.height - inset))
        }
        func level(_ percent: Double, _ opacity: Double) {
            let y = place(.init(time: scale.now, percent: percent)).y
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                           with: .color(.primary.opacity(opacity)), lineWidth: 1)
        }
        level(0, 0.12)
        if store.power.pluggedIn, let limit = store.limit, limit.target < 100 { level(Double(limit.target), 0.18) }

        // One quiet fill under everything; the line alone says charging, draining or not recorded.
        let all = line.runs.flatMap(\.points)
        if let first = all.first, let last = all.last {
            var area = Path()
            area.addLines(all.map(place))
            area.addLine(to: CGPoint(x: place(last).x, y: size.height))
            area.addLine(to: CGPoint(x: place(first).x, y: size.height))
            context.fill(area, with: .color(.primary.opacity(0.06)))
        }
        for run in line.runs {
            let color: Color = run.kind == .charging ? .green : .primary
            var path = Path()
            path.addLines(run.points.map(place))
            context.stroke(path, with: .color(color.opacity(run.kind == .gap ? 0.25 : 0.85)),
                           style: StrokeStyle(lineWidth: run.kind == .gap ? 1 : 1.75, lineCap: .round, lineJoin: .round))
        }

        let now = place(line.now), tint = store.power.pluggedIn ? Color.green : store.levelColor ?? .primary
        if let end = line.end {
            context.stroke(Path { $0.move(to: now); $0.addLine(to: place(end)) }, with: .color(tint.opacity(0.7)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 4]))
        }
        if let pointer {
            let x = pointer * size.width
            context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                           with: .color(.primary.opacity(0.35)), lineWidth: 1)
        }
        context.fill(Path(ellipseIn: CGRect(x: now.x - 3.5, y: now.y - 3.5, width: 7, height: 7)), with: .color(tint))
    }
}

nonisolated struct CurveScale: Equatable {
    var now: Date
    var start: Date
    var end: Date

    /// The future takes 1 to 4 hours of the width, enough to see where the line lands.
    init(now: Date, past: TimeInterval, forecast: Forecast?) {
        self.now = now
        start = now.addingTimeInterval(-past)
        end = now.addingTimeInterval(forecast.map { min(max(Double($0.minutes) * 60 * 1.1, 3600), 4 * 3600) } ?? 600)
    }

    func position(of date: Date) -> Double { date.timeIntervalSince(start) / end.timeIntervalSince(start) }
    func date(at position: Double) -> Date { start.addingTimeInterval(position * end.timeIntervalSince(start)) }
}

nonisolated struct CurveLine: Equatable {
    struct Point: Equatable { var time: Date; var percent: Double }
    enum Kind { case draining, charging, gap }
    struct Run: Equatable { var kind: Kind; var points: [Point] }

    private(set) var runs: [Run] = []
    let now: Point
    /// Where the estimate lands, or where it leaves the chart.
    let end: Point?

    init(levels: [LevelPoint], power: PowerSnapshot, scale: CurveScale, forecast: Forecast?) {
        now = Point(time: scale.now, percent: Double(power.percent))
        if let forecast {
            let landing = scale.now.addingTimeInterval(Double(forecast.minutes) * 60)
            let share = min(1, scale.end.timeIntervalSince(scale.now) / max(1, landing.timeIntervalSince(scale.now)))
            end = Point(time: min(landing, scale.end), percent: now.percent + share * (Double(forecast.target) - now.percent))
        } else { end = nil }

        var points = levels.filter { $0.time < scale.now }
        points.append(LevelPoint(time: scale.now, percent: power.percent, plugged: power.pluggedIn))
        for (a, b) in zip(points, points.dropFirst()) where b.time > scale.start {
            let to = Point(time: b.time, percent: Double(b.percent))
            // The app records at least every 10 minutes while the level moves, so a longer silence
            // means asleep or not running. A level that simply held still on the charger is not a gap.
            let still = a.plugged && a.percent == b.percent
            let kind: Kind = b.time.timeIntervalSince(a.time) > 1500 && !still ? .gap
                : a.plugged && b.percent >= a.percent ? .charging : .draining
            if runs.last?.kind == kind { runs[runs.count - 1].points.append(to) }
            else { runs.append(Run(kind: kind, points: [Self.clip(a, b, to: scale.start), to])) }
        }
    }

    private static func clip(_ a: LevelPoint, _ b: LevelPoint, to start: Date) -> Point {
        guard a.time < start else { return Point(time: a.time, percent: Double(a.percent)) }
        return Point(time: start, percent: between(Point(time: a.time, percent: Double(a.percent)), Point(time: b.time, percent: Double(b.percent)), at: start))
    }

    private static func between(_ a: Point, _ b: Point, at time: Date) -> Double {
        let span = b.time.timeIntervalSince(a.time)
        return span > 0 ? a.percent + time.timeIntervalSince(a.time) / span * (b.percent - a.percent) : b.percent
    }

    /// The recorded level at a time in the past, the estimated one in the future, nil where nothing is known.
    func level(at time: Date) -> Double? {
        if time >= now.time {
            guard let end, time <= end.time else { return time.timeIntervalSince(now.time) < 1 ? now.percent : nil }
            return Self.between(now, end, at: time)
        }
        for run in runs {
            for (a, b) in zip(run.points, run.points.dropFirst()) where a.time <= time && time <= b.time { return Self.between(a, b, at: time) }
        }
        return nil
    }

    func isGap(at time: Date) -> Bool {
        runs.contains { $0.kind == .gap && $0.points[0].time <= time && time <= $0.points[$0.points.count - 1].time }
    }
}
