import SwiftUI

extension Animation {
    /// Critically damped: quick, no bounce, and it can be interrupted.
    static let panel = Animation.spring(duration: 0.3, bounce: 0)
}

extension Store {
    private var motion: Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .panel }
    func toggle(_ topic: Topic) { withAnimation(motion) { open = open == topic ? nil : topic } }
    func showSettings(_ on: Bool) { withAnimation(motion) { showsSettings = on } }
}

struct PanelView: View {
    let store: Store
    let onHeight: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Reveal(shown: !store.showsSettings) { MainPage(store: store) }
            Reveal(shown: store.showsSettings) { SettingsPage(store: store) }
        }
        .frame(width: PanelController.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .font(.system(size: 13))
    }
}

/// Opens and closes by its real height, laid out again on every frame, so everything below moves with it.
struct Reveal<Content: View>: View {
    var shown: Bool
    @ViewBuilder var content: Content

    var body: some View {
        RevealLayout(progress: shown ? 1 : 0) { content }
            .clipped()
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .disabled(!shown)
            .accessibilityHidden(!shown)
    }
}

private struct RevealLayout: Layout {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.init(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? size.width, height: size.height * max(0, progress))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: bounds.width, height: nil))
    }
}

struct MainPage: View {
    let store: Store

    var body: some View {
        VStack(spacing: 0) {
            if store.power.hasBattery {
                Header(store: store)
                LevelCurve(store: store)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                Divider().padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
                VStack(spacing: 0) {
                    PowerRow(store: store)
                    AppsRow(store: store)
                    HealthRow(store: store)
                    if store.limit != nil { LimitRow(store: store) }
                }
                .padding(.horizontal, 8)
            } else {
                Text("This Mac has no battery.")
                    .foregroundStyle(.secondary)
                    .padding(16)
            }
            if !store.accessories.isEmpty {
                Divider().padding(.horizontal, 16).padding(.vertical, 6)
                AccessoryList(accessories: store.accessories)
            }
            Footer(store: store)
        }
    }
}

private struct Header: View {
    let store: Store

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(store.power.percent)%")
                    .font(.system(size: 36, weight: .semibold).monospacedDigit())
                    .foregroundStyle(store.levelColor ?? .primary)
                Text(Wording.headline(store.state, lowPower: store.power.lowPowerMode))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let forecast = store.forecast {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Wording.duration(forecast.minutes))
                        .font(.system(size: 20, weight: .medium).monospacedDigit())
                        .frame(height: 43, alignment: .bottom)
                    Text(Wording.forecastCaption(forecast)).foregroundStyle(.secondary)
                }
                .help(Wording.forecastSource(forecast))
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }
}

extension Store {
    /// Colour only when it means something: low, or very low, and not already on a charger.
    var levelColor: Color? {
        guard !power.pluggedIn else { return nil }
        return power.percent <= 10 ? .red : power.percent <= 20 ? .orange : nil
    }
}

private struct Footer: View {
    let store: Store

    var body: some View {
        VStack(spacing: 8) {
            if let problem = store.problem {
                HStack(alignment: .firstTextBaseline) {
                    Text(problem).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Open Settings", action: store.openBatterySettings).buttonStyle(.link)
                }
                .font(.system(size: 12))
            }
            GlassEffectContainer {
                HStack {
                    mainButton.disabled(store.busy)
                    Spacer()
                    Menu {
                        Button("Settings…") { store.showSettings(true) }.keyboardShortcut(",")
                        Toggle("Open at Login", isOn: Binding(get: { store.opensAtLogin }, set: store.setOpensAtLogin))
                        Button("Battery Settings…", action: store.openBatterySettings)
                        Divider()
                        Button("Quit Cellbar") { NSApp.terminate(nil) }.keyboardShortcut("q")
                    } label: { Image(systemName: "gearshape").frame(height: 16) }
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Settings, open at login, quit")
                        .accessibilityLabel("Settings and quit")
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    /// One button, for the thing most worth doing now.
    @ViewBuilder private var mainButton: some View {
        if store.power.pluggedIn, let limit = store.limit, limit.paused {
            Button("Stop at \(limit.percent)% Again", systemImage: "arrow.uturn.backward", action: store.endTopUp)
                .help("Bring back the charge limit now")
        } else if store.power.pluggedIn, let limit = store.limit, limit.on {
            Button("Top Up to 100%", systemImage: "arrow.up.to.line", action: store.topUp)
                .help("Charge past the \(limit.percent)% limit this once")
        } else if store.power.hasBattery {
            let on = store.power.lowPowerMode
            Button(on ? "Turn Off Low Power Mode" : "Low Power Mode", systemImage: "leaf", action: store.toggleLowPower)
                .help(on ? "Back to full speed" : "Slow the Mac slightly to make the battery last")
        }
    }
}
