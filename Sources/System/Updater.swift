import Observation
import Sparkle

/// Sparkle asks twice: "Install Update", then "Install and Relaunch" in a second window once the download is done.
/// An app without a Dock icon can't call attention to that window, so it got lost behind others and the update never
/// finished. The first click is the answer to both.
final class OneClickDriver: SPUStandardUserDriver {
    /// Set by --update: takes the update without any click, to test a release from start to finish.
    var needsNoClick = false

    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if needsNoClick { reply(.install) } else { super.showUpdateFound(with: item, state: state, reply: reply) }
    }

    override func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { reply(.install) }
}

/// Updates from GitHub releases, through Sparkle. It asks before the first automatic check, and a found update
/// waits quietly in the panel: no window comes up by itself while you work.
@Observable final class Updater: NSObject, SPUStandardUserDriverDelegate {
    /// The version waiting to be installed.
    private(set) var available: String?
    private(set) var isAutomatic = false
    @ObservationIgnored var onCheck: () -> Void = {}
    @ObservationIgnored private var updater: SPUUpdater?

    func start(installingNow: Bool = false) {
        let driver = OneClickDriver(hostBundle: .main, delegate: self)
        driver.needsNoClick = installingNow
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
        do { try updater.start() } catch { NSLog("The updater didn't start: \(error)") }
        self.updater = updater
        if installingNow { updater.checkForUpdatesInBackground() }
        refresh()
    }

    /// Sparkle's own first question can change this too.
    func refresh() { isAutomatic = updater?.automaticallyChecksForUpdates ?? false }

    func setAutomatic(_ on: Bool) {
        updater?.automaticallyChecksForUpdates = on
        refresh()
    }

    /// Also brings an update that is already waiting to the front.
    func check() {
        onCheck()
        updater?.checkForUpdates()
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { available = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() { available = nil }
}
