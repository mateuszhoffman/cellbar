import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: Store?
    private var panel: PanelController?
    private var menuBar: MenuBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The unit tests run inside the app and must not touch real history.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        if let flag = CommandLine.arguments.firstIndex(of: "--icons"), CommandLine.arguments.indices.contains(flag + 1) {
            BatteryIcon.writeSheet(to: CommandLine.arguments[flag + 1])
            exit(0)
        }
        let options = Demo.Options(CommandLine.arguments)
        let store = Store(demo: options.demo)
        let panel = PanelController(store: store)
        self.store = store
        self.panel = panel
        if options.demo != nil {
            panel.present(options)
        } else {
            menuBar = MenuBarItem(store: store, panel: panel)
            store.start()
            store.updater.onCheck = { panel.close() }
            store.updater.start(installingNow: CommandLine.arguments.contains("--update"))
            if CommandLine.arguments.contains("--menu") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in menuBar?.showMenu() } }
            // The icon has no place in the menu bar until a moment after launch.
            if options.showsPanel { DispatchQueue.main.asyncAfter(deadline: .now() + options.panelDelay) { [self] in
                menuBar?.toggle()
                store.open = options.open
            } }
        }
    }
}
