import SwiftUI

struct SettingsPage: View {
    @Bindable var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { store.showSettings(false) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                    Text("Settings").font(.system(size: 15, weight: .semibold))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            VStack(alignment: .leading, spacing: 6) {
                Text("Icon style")
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                    ForEach(IconStyle.allCases) { StyleTile(style: $0, store: store) }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Menu bar shows")
                Picker("Menu bar shows", selection: $store.readout) {
                    ForEach(Readout.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            setting("Green while charging", $store.usesColour)
            setting("Warn me when low or hot", Binding(get: { store.alerts }, set: store.setAlerts))
            setting("Open at login", Binding(get: { store.opensAtLogin }, set: store.setOpensAtLogin))
            setting("Check for updates daily", Binding(get: { store.updater.isAutomatic }, set: store.updater.setAutomatic))
            if let problem = store.problem { Text(problem).font(.system(size: 12)).foregroundStyle(.secondary) }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Button("Hide Apple's Battery Icon…", action: store.openMenuBarSettings)
                Button("Battery Settings…", action: store.openBatterySettings)
                Text("Both open System Settings.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .buttonStyle(.link)
            GlassEffectContainer {
                HStack {
                    Button("Quit Cellbar") { NSApp.terminate(nil) }.keyboardShortcut("q")
                    Spacer()
                    Button("Check for Updates", action: store.updater.check).help("This is version \(Self.version)")
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
        }
        .padding(16)
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private func setting(_ title: LocalizedStringResource, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(isOn: value) { Text(title) }.toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}

/// A style as it would look right now, so choosing never needs a look up at the menu bar.
private struct StyleTile: View {
    let style: IconStyle
    let store: Store
    @State private var hovering = false

    var body: some View {
        let chosen = store.iconStyle == style
        Button { store.iconStyle = style } label: {
            VStack(spacing: 5) {
                Image(nsImage: BatteryIcon.preview(style, store: store).image()).frame(height: 20)
                Text(style.label).font(.system(size: 11)).foregroundStyle(chosen ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(.primary.opacity(chosen ? 0.12 : hovering ? 0.08 : 0.04), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: chosen ? 1.5 : 0) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(style.label) icon")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
