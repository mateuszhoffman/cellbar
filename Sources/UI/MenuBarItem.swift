import AppKit

/// The menu bar icon and its optional readout. It redraws only when what it shows has changed.
final class MenuBarItem {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: Store
    private let panel: PanelController
    private var shown: (icon: BatteryIcon, text: String)?
    private lazy var menu = AppMenu(store: store) { [weak self] in self?.showSettings() }

    init(store: Store, panel: PanelController) {
        self.store = store
        self.panel = panel
        item.autosaveName = "Cellbar"
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.imagePosition = .imageLeading
        }
        panel.onClose = { [weak self] in self?.item.button?.highlight(false) }
        store.onChange = { [weak self] in self?.update() }
        update()
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true { showMenu() } else { toggle() }
    }

    func showMenu() {
        panel.close()
        // A menu set on the item opens below it like any other menu bar menu. Taken off again so a normal click opens the panel.
        item.menu = menu.make()
        item.button?.performClick(nil)
        item.menu = nil
    }

    private func showSettings() {
        if !panel.isOpen { toggle() }
        store.showSettings(true)
    }

    func toggle() {
        guard let button = item.button else { return }
        if panel.isOpen { panel.close(); return }
        panel.open(below: button)
        // The button drops its highlight on mouse up, so set it again after that.
        DispatchQueue.main.async { [self] in button.highlight(panel.isOpen) }
    }

    private func update() {
        let words = Self.text(store.readout, power: store.power, forecast: store.forecast)
        var icon = BatteryIcon(power: store.power, state: store.state, showsNumber: store.readout == .percent)
        icon.style = store.iconStyle
        icon.usesColour = store.usesColour
        // Line writes any readout above its bar; the other styles have it beside them.
        if icon.style == .line { icon.label = words.isEmpty ? nil : words }
        let text = icon.label == nil && store.readout != .percent ? words : ""
        guard let button = item.button, shown == nil || shown! != (icon, text) else { return }
        if shown?.icon != icon { button.image = icon.image() }
        if shown?.text != text {
            button.attributedTitle = NSAttributedString(string: text.isEmpty ? "" : " " + text, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            ])
        }
        shown = (icon, text)
        let spoken = "Battery \(store.power.percent)%, \(Wording.headline(store.state, lowPower: store.power.lowPowerMode))"
        button.setAccessibilityLabel(spoken)
        button.toolTip = spoken
    }

    static func text(_ readout: Readout, power: PowerSnapshot, forecast: Forecast?) -> String {
        guard power.hasBattery else { return "" }
        switch readout {
        case .icon: return ""
        case .percent: return "\(power.percent)%"
        case .time: return forecast.map { Wording.clock($0.minutes) } ?? "\(power.percent)%"
        case .watts:
            guard let watts = power.pluggedIn ? power.inputWatts ?? power.macWatts : power.batteryWatts else { return "– W" }
            return "\(Int(abs(watts).rounded())) W"
        }
    }
}

