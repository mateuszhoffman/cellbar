import SwiftUI

/// One line with an answer. Clicking it opens the reasons.
struct TopicRow<Detail: View>: View {
    let store: Store
    let topic: Topic
    let symbol: String
    let title: LocalizedStringResource
    let value: String
    var tint: Color?
    @ViewBuilder var detail: Detail
    @State private var hovering = false

    private var isOpen: Bool { store.open == topic }

    var body: some View {
        VStack(spacing: 0) {
            Button { store.toggle(topic) } label: {
                HStack(spacing: 8) {
                    Image(systemName: symbol).imageScale(symbol.hasPrefix("battery") ? .small : .medium).foregroundStyle(tint ?? .secondary).frame(width: 18)
                    Text(title)
                    Spacer(minLength: 12)
                    Text(value).monospacedDigit().foregroundStyle(tint ?? .secondary).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(.primary.opacity(hovering ? 0.07 : 0), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityValue(value)
            .accessibilityHint(isOpen ? "Hides details" : "Shows details")

            Reveal(shown: isOpen) {
                VStack(alignment: .leading, spacing: 6) { detail }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 4, leading: 34, bottom: 12, trailing: 8))
            }
        }
    }
}

private struct Line: View {
    let label: LocalizedStringResource
    let value: String
    var body: some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct Note: View {
    let text: Text
    init(_ text: LocalizedStringResource) { self.text = Text(text) }
    init(ready text: String) { self.text = Text(text) }
    var body: some View {
        text.font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct PowerRow: View {
    let store: Store

    var body: some View {
        let power = store.power
        TopicRow(store: store, topic: .power, symbol: power.pluggedIn ? "powerplug" : "bolt", title: "Power", value: summary) {
            if power.pluggedIn {
                let battery = power.batteryWatts ?? 0
                if let mac = power.macWatts, battery < -0.5 { SplitBar(mac: mac, battery: -battery) }
                Line(label: "From the charger", value: Wording.watts(power.inputWatts))
                Line(label: "The Mac is using", value: Wording.watts(power.macWatts))
                if battery < -0.5 { Line(label: "Going into the battery", value: Wording.watts(battery)) }
                if battery > 0.5 { Line(label: "Coming from the battery", value: Wording.watts(battery)) }
                if let adapter = power.adapter {
                    Line(label: "Charger", value: Wording.adapter(adapter).isEmpty ? String(localized: "Connected") : Wording.adapter(adapter))
                    if let agreed = Wording.negotiated(adapter) { Line(label: "Charger mode", value: agreed) }
                }
                if battery > PowerSnapshot.wobble || (battery > 0.5 && store.state == .waiting) { Note("The charger can't keep up, so the battery is helping.") }
            } else {
                Line(label: "Leaving the battery", value: Wording.watts(power.batteryWatts))
                Line(label: "The Mac is using", value: Wording.watts(power.macWatts))
                if let forecast = store.forecast, forecast.source != .system, let minutes = power.systemMinutes {
                    Line(label: "Time left, says macOS", value: Wording.duration(minutes))
                }
            }
            Note(ready: [String(localized: "Watts are measured."), store.forecast.map(Wording.forecastSource)].compactMap(\.self).joined(separator: " "))
        }
    }

    private var summary: String {
        let power = store.power
        if power.pluggedIn { return power.inputWatts.map { String(localized: "\(Wording.watts($0)) in") } ?? Wording.watts(power.macWatts) }
        return power.batteryWatts.map { String(localized: "\(Wording.watts($0)) out") } ?? Wording.notAvailable
    }
}

/// How the charger's power is shared.
private struct SplitBar: View {
    let mac: Double
    let battery: Double
    var body: some View {
        GeometryReader { area in
            HStack(spacing: 2) {
                UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3).fill(.primary.opacity(0.35))
                    .frame(width: max(3, (area.size.width - 2) * mac / (mac + battery)))
                UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(.green)
            }
        }
        .frame(height: 6)
        .padding(.bottom, 2)
        .accessibilityLabel("\(Wording.percent(Int((mac / (mac + battery) * 100).rounded()))) to the Mac, the rest into the battery")
    }
}

struct AppsRow: View {
    let store: Store

    var body: some View {
        let top = store.apps.first
        TopicRow(store: store, topic: .apps, symbol: "cpu", title: "Using most",
                 value: top.map { $0.watts < 0.1 ? String(localized: "Nothing much") : $0.name } ?? String(localized: "Measuring…")) {
            let shown = store.apps.prefix(5)
            ForEach(shown) { app in AppLine(app: app, share: app.watts / max(shown.first?.watts ?? 1, 0.01), store: store) }
            Note(ready: Wording.appsNote(apps: store.apps.reduce(0) { $0 + $1.watts }, mac: store.power.macWatts))
        }
    }
}

private struct AppLine: View {
    let app: AppEnergy
    let share: Double
    let store: Store
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: AppIcons.icon(app.path)).resizable().frame(width: 16, height: 16)
            Text(app.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if hovering, let running = AppIcons.running(app.path), !store.isDemo {
                Button("Quit") { running.terminate() }
                    .buttonStyle(.link)
                    .help("Ask \(app.name) to quit. It can still offer to save.")
            } else {
                Capsule().fill(.primary.opacity(0.3)).frame(width: max(2, 44 * share), height: 4).accessibilityHidden(true)
            }
            Text(app.watts < 0.05 ? "< \(Wording.watts(0.1))" : Wording.watts(app.watts))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
        .frame(height: 20)
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }
}

enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(_ path: String?) -> NSImage {
        let key = path ?? "/System/Applications/Utilities/Terminal.app"
        if let known = cache[key] { return known }
        let icon = NSWorkspace.shared.icon(forFile: key)
        icon.size = NSSize(width: 32, height: 32)
        cache[key] = icon
        return icon
    }

    /// Only real apps can be asked to quit; Finder and background helpers are left alone.
    static func running(_ path: String?) -> NSRunningApplication? {
        guard let path else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.path == path && $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder"
        }
    }
}

struct HealthRow: View {
    let store: Store

    var body: some View {
        let power = store.power, hot = (power.temperature ?? 0) >= Wording.hot, service = store.needsService
        TopicRow(store: store, topic: .health, symbol: service ? "exclamationmark.triangle" : hot ? "thermometer.high" : "heart", title: "Battery health",
                 value: service ? String(localized: "Needs service") : hot ? String(localized: "Warm, \(Wording.temperature(power.temperature ?? 0))") : power.healthPercent.map(Wording.percent) ?? Wording.notAvailable,
                 tint: service || hot ? .orange : nil) {
            Text(Wording.health(percent: power.healthPercent, cycles: power.cycles, temperature: power.temperature, lost: store.lost, needsService: service))
                .fixedSize(horizontal: false, vertical: true)
            if store.days.count >= 7 { HealthTrend(days: store.days) }
            Line(label: "Holds, compared with new", value: power.healthPercent.map(Wording.percent) ?? Wording.notAvailable)
            if let cycles = power.cycles { Line(label: "Charge cycles", value: cycles.formatted()) }
            if let firstUse = power.firstUse { Line(label: "First use", value: Wording.month(firstUse)) }
            if let temperature = power.temperature { Line(label: "Temperature", value: Wording.temperature(temperature)) }
            if store.days.count < 7 { Note("One reading a day is saved from now on. The trend line appears after a week.") }
        }
    }
}

private struct HealthTrend: View {
    let days: [HealthDay]

    var body: some View {
        // A fixed 70 to 100% scale, so one lost point never looks like a cliff.
        VStack(spacing: 3) {
            Canvas { context, size in
                let points = days.suffix(730).enumerated().map { index, day in
                    CGPoint(x: size.width * CGFloat(index) / CGFloat(max(1, min(days.count, 730) - 1)),
                            y: 3 + (size.height - 6) * (1 - (CGFloat(max(day.percent, 70)) - 70) / 30))
                }
                let replace = 3 + (size.height - 6) * (1 - 10.0 / 30)
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: replace)); $0.addLine(to: CGPoint(x: size.width, y: replace)) },
                               with: .color(.primary.opacity(0.2)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                context.stroke(Path { $0.addLines(points) }, with: .color(.primary.opacity(0.85)), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                if let last = points.last { context.fill(Path(ellipseIn: CGRect(x: last.x - 5, y: last.y - 2.5, width: 5, height: 5)), with: .color(.primary)) }
            }
            .frame(height: 40)
            HStack {
                Text(days.first.flatMap { History.date($0.day) } ?? .now, format: .dateTime.month().day().year())
                Spacer()
                Text("Dashed line: \(Wording.percent(80)), worn")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel("Health went from \(Wording.percent(days.first?.percent ?? 0)) to \(Wording.percent(days.last?.percent ?? 0))")
    }
}

struct LimitRow: View {
    let store: Store

    var body: some View {
        if let limit = store.limit {
            TopicRow(store: store, topic: .limit, symbol: "battery.75percent", title: "Charge limit",
                     value: Wording.limit(limit)) {
                Picker("Charge limit", selection: Binding(get: { limit.on ? limit.percent : 100 }, set: { store.setLimit($0) })) {
                    // Without the space some languages put before %, or five choices don't fit.
                    ForEach(limit.options, id: \.self) { Text($0 == 100 ? String(localized: "Off") : "\($0)%").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(store.busy)
                Note(ready: Wording.limitNote(limit))
            }
        }
    }
}

struct AccessoryList: View {
    let accessories: [Accessory]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(accessories.prefix(4)) { item in
                // Give way in steps: every part, then the emptier earbud and the case, then a shortened name.
                ViewThatFits(in: .horizontal) {
                    line(item, item.parts, fixed: true)
                    line(item, item.shortParts, fixed: true)
                    line(item, item.shortParts, fixed: false)
                }
                .help(item.parts.map { [$0.shownLabel, Wording.percent($0.percent), $0.charging ? String(localized: "charging") : nil].compactMap(\.self).joined(separator: " ") }.joined(separator: ", "))
                .frame(height: 26)
                .accessibilityElement(children: .combine)
            }
            if accessories.count > 4 {
                Text("and \(accessories.count - 4) more").font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 26).padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 16)
    }

    private func line(_ item: Accessory, _ parts: [Accessory.Part], fixed: Bool) -> some View {
        HStack(spacing: 0) {
            Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 18).padding(.trailing, 8)
            Text(item.name).lineLimit(1).truncationMode(.middle).fixedSize(horizontal: fixed, vertical: false)
            Spacer(minLength: 8)
            HStack(spacing: 7) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    HStack(spacing: 3) {
                        if let label = part.shownLabel { Text(label).foregroundStyle(.tertiary) }
                        if part.charging { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green).accessibilityLabel("charging") }
                        Text(Wording.percent(part.percent)).monospacedDigit().foregroundStyle(part.low ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    }
                }
            }
            .fixedSize()
        }
    }
}
