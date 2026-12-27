/// Current starts a few seconds after the plug goes in, and macOS doesn't always report that moment.
/// So after a plug-in, look again a few times until the battery is charging, then stop.
final class PlugInWatch {
    /// Pauses between looks: 2, 5, 10, 20 and 45 s after plugging in.
    static let pauses: [Duration] = [.seconds(2), .seconds(3), .seconds(5), .seconds(10), .seconds(25)]
    private(set) var task: Task<Void, Never>?
    private let wait: (Duration) async throws -> Void

    init(wait: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) { self.wait = wait }

    /// Call after every reading. `look` takes a new one and returns it.
    func saw(_ before: PowerSnapshot, _ now: PowerSnapshot, look: @escaping () -> PowerSnapshot?) {
        if !now.pluggedIn || now.charging { task?.cancel(); task = nil; return }
        guard !before.pluggedIn else { return }
        task?.cancel()
        task = Task { [wait] in
            for pause in Self.pauses {
                try? await wait(pause)
                guard !Task.isCancelled, let power = look(), power.pluggedIn, !power.charging else { return }
            }
        }
    }
}
