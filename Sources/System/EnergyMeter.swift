import AppKit
import Darwin

/// Reads the kernel's energy counter for each of the user's processes and adds them up per app.
/// Processes owned by the system can't be read without admin rights, and the screen and GPU aren't counted.
actor EnergyMeter {
    private struct Key: Hashable { var pid: pid_t; var started: UInt64 }
    private struct Scan { var date: Date; var energy: [Key: UInt64] }
    private struct Owner { var id: String; var name: String; var path: String? }
    private typealias Responsible = @convention(c) (pid_t) -> pid_t

    private var scans: [Scan] = []
    private var owners: [Key: Owner] = [:]
    private var pids = [pid_t](repeating: 0, count: 4096)
    private let responsible: Responsible? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Responsible.self) }

    func scan(at date: Date = .now) {
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return }
        if count > pids.count - 64 { pids = Array(repeating: 0, count: pids.count * 2) }
        var energy: [Key: UInt64] = [:]
        energy.reserveCapacity(1024)
        for pid in pids.prefix(Int(count)) where pid > 0 {
            var usage = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            if status == 0 { energy[Key(pid: pid, started: usage.ri_proc_start_abstime)] = usage.ri_energy_nj }
        }
        scans.append(Scan(date: date, energy: energy))
        // Keep about a minute and a half, plus one older scan to compare with.
        while scans.count > 2, date.timeIntervalSince(scans[1].date) > 90 { scans.removeFirst() }
        owners = owners.filter { energy[$0.key] != nil }
    }

    func reset() { scans = [] }

    /// Average watts per app over roughly the last minute.
    func usage() -> [AppEnergy] {
        guard let latest = scans.last, let base = scans.last(where: { latest.date.timeIntervalSince($0.date) >= 20 }) ?? scans.first else { return [] }
        let seconds = latest.date.timeIntervalSince(base.date)
        guard seconds >= 1.5 else { return [] }
        var totals: [String: (owner: Owner, energy: UInt64)] = [:]
        for (key, now) in latest.energy {
            guard let before = base.energy[key], now > before else { continue }
            let owner = owner(of: key)
            totals[owner.id, default: (owner, 0)].energy += now - before
        }
        return totals.values
            .map { AppEnergy(id: $0.owner.id, name: $0.owner.name, path: $0.owner.path, watts: Double($0.energy) / 1e9 / seconds) }
            .sorted { $0.watts > $1.watts }
    }

    /// Helpers count towards the app that started them, so Chrome is one line and not thirty.
    private func owner(of key: Key) -> Owner {
        if let known = owners[key] { return known }
        let parent = responsible?(key.pid) ?? key.pid
        let path = Self.path(parent > 0 ? parent : key.pid) ?? Self.path(key.pid) ?? ""
        let owner: Owner
        if let bundle = Self.bundle(in: path) {
            var name = FileManager.default.displayName(atPath: bundle)
            if name.hasSuffix(".app") { name.removeLast(4) }
            owner = Owner(id: bundle, name: name, path: bundle)
        } else {
            let name = path.isEmpty ? String(localized: "Process \(String(key.pid))") : (path as NSString).lastPathComponent
            owner = Owner(id: path.isEmpty ? name : path, name: name, path: nil)
        }
        owners[key] = owner
        return owner
    }

    private static func path(_ pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    /// "/Applications/Chrome.app/…/Helper.app/…" belongs to Chrome.app.
    static func bundle(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }
}
