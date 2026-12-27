import AppKit
import SwiftUI

/// The panel under the menu bar icon. SwiftUI animates its own layout and reports the height of every frame;
/// the window follows it, so content and window always move as one and a new click can interrupt at any point.
final class PanelController {
    static let width: CGFloat = 320
    private static let radius: CGFloat = 16

    private final class Panel: NSPanel {
        var onCancel: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onCancel() }
    }

    private let store: Store
    private let panel: Panel
    private var monitor: Any?
    private weak var anchor: NSStatusBarButton?
    private var closing = false
    private(set) var frames = 0
    var onClose: () -> Void = {}
    var isOpen: Bool { panel.isVisible && !closing }

    init(store: Store) {
        self.store = store
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.title = "Cellbar"

        // Text sits on a system material, not on glass: glass is kept for the buttons.
        let material = NSVisualEffectView()
        material.material = .menu
        material.blendingMode = .behindWindow
        material.state = .active
        material.maskImage = Self.mask
        let host = NSHostingView(rootView: PanelView(store: store) { [weak self] in self?.follow(height: $0) })
        host.sizingOptions = []
        host.frame = material.bounds
        host.autoresizingMask = [.width, .height]
        material.addSubview(host)
        panel.contentView = material
        panel.onCancel = { [weak self] in self?.close() }
    }

    func open(below button: NSStatusBarButton) {
        anchor = button
        closing = false
        store.panelWillOpen()
        panel.contentView?.layoutSubtreeIfNeeded()
        place()
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedOutside() }
        }
    }

    func close() {
        guard isOpen else { return }
        closing = true
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onClose()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
            panel.animator().alphaValue = 0
        } completionHandler: { [self] in
            MainActor.assumeIsolated {
                guard closing else { return }
                closing = false
                panel.orderOut(nil)
                store.panelDidClose()
            }
        }
    }

    /// A click on our own icon is handled by the icon itself, which closes the panel.
    private func clickedOutside() {
        if let window = anchor?.window, window.frame.contains(NSEvent.mouseLocation) { return }
        close()
    }

    private func place() {
        guard let anchor, let window = anchor.window else { return }
        let button = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(button.midX - Self.width / 2, screen.minX + 8), screen.maxX - Self.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x.rounded(), y: button.minY - 5))
    }

    private func follow(height: CGFloat) {
        let scale = panel.backingScaleFactor
        let height = (height * scale).rounded() / scale
        guard height > 1, abs(panel.frame.height - height) >= 0.5 else { return }
        frames += 1
        let top = panel.frame.maxY
        panel.setFrame(NSRect(x: panel.frame.minX, y: top - height, width: Self.width, height: height), display: false)
    }

    private static var mask: NSImage {
        let size = radius * 2 + 1
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    // MARK: Demo

    /// Shows invented data in a floating panel for screenshots and motion checks.
    func present(_ options: Demo.Options) {
        if let light = options.light { panel.appearance = NSAppearance(named: light ? .aqua : .darkAqua) }
        store.open = options.open
        store.showsSettings = options.settings
        panel.contentView?.layoutSubtreeIfNeeded()
        let screen = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameTopLeftPoint(NSPoint(x: screen.midX - Self.width / 2, y: screen.maxY - 40))
        panel.orderFrontRegardless()
        print("window \(panel.windowNumber)")
        fflush(stdout)
        guard options.cycles > 0 else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            for step in 0..<options.cycles {
                frames = 0
                let link = FrameClock(view: panel.contentView!)
                store.toggle(Topic.allCases[step % Topic.allCases.count])
                try? await Task.sleep(for: .milliseconds(700))
                print("open \(Topic.allCases[step % 4]): \(frames) heights, \(link.stop())")
                fflush(stdout)
            }
            exit(0)
        }
    }
}

/// Counts late frames while a demo animates.
private final class FrameClock: NSObject {
    private var link: CADisplayLink?
    private var times: [CFTimeInterval] = []
    init(view: NSView) {
        super.init()
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ link: CADisplayLink) { times.append(CACurrentMediaTime()) }
    func stop() -> String {
        link?.invalidate()
        let gaps = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }.sorted()
        guard !gaps.isEmpty else { return "no frames" }
        return String(format: "%d ticks, median %.1f ms, p95 %.1f ms, worst %.1f ms", times.count, gaps[gaps.count / 2], gaps[gaps.count * 95 / 100], gaps.last!)
    }
}
