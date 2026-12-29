import AppKit

/// The right-click menu: everything about the app itself, where people look for it.
final class AppMenu: NSObject {
    private let store: Store
    private let onSettings: () -> Void

    init(store: Store, onSettings: @escaping () -> Void) {
        self.store = store
        self.onSettings = onSettings
    }

    func make() -> NSMenu {
        let menu = NSMenu(), styles = NSMenu()
        for style in IconStyle.allCases {
            let item = add(style.label, #selector(pickStyle), to: styles)
            item.representedObject = style.rawValue
            item.state = store.iconStyle == style ? .on : .off
            item.image = BatteryIcon.preview(style, store: store).image()
        }
        let parent = NSMenuItem(title: String(localized: "Icon Style"), action: nil, keyEquivalent: "")
        parent.submenu = styles
        menu.addItem(parent)
        add(String(localized: "Settings…"), #selector(settings), key: ",", to: menu)
        add(String(localized: "Open at Login"), #selector(login), to: menu).state = store.opensAtLogin ? .on : .off
        menu.addItem(.separator())
        add(String(localized: "Battery Settings…"), #selector(battery), to: menu)
        add(String(localized: "Hide Apple's Battery Icon…"), #selector(menuBar), to: menu)
        menu.addItem(.separator())
        add(String(localized: "Check for Updates…"), #selector(update), to: menu)
        add(String(localized: "Quit Cellbar"), #selector(quit), key: "q", to: menu)
        return menu
    }

    @discardableResult private func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func pickStyle(_ item: NSMenuItem) {
        if let style = (item.representedObject as? String).flatMap(IconStyle.init(rawValue:)) { store.iconStyle = style }
    }
    @objc private func settings() { DispatchQueue.main.async { [onSettings] in onSettings() } }
    @objc private func login() { store.setOpensAtLogin(!store.opensAtLogin) }
    @objc private func battery() { store.openBatterySettings() }
    @objc private func menuBar() { store.openMenuBarSettings() }
    @objc private func update() { store.updater.check() }
    @objc private func quit() { NSApp.terminate(nil) }
}
