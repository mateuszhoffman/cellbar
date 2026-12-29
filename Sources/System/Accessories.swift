import Foundation
import IOKit.ps

/// Bluetooth accessories, as macOS itself tracks them. No Bluetooth permission and no scanning.
enum Accessories {
    private typealias ByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    /// Not in the public header, so it is looked up at run time. 4 is macOS's number for accessories.
    private static let byType: ByType? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOPSCopyPowerSourcesByType")
        .map { unsafeBitCast($0, to: ByType.self) }

    static func read() -> [Accessory] {
        guard let blob = byType?(4)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return group(list.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] })
    }

    /// Earbuds and their case arrive as separate sources that share a group.
    nonisolated static func group(_ sources: [[String: Any]]) -> [Accessory] {
        var order: [String] = [], groups: [String: [[String: Any]]] = [:]
        for source in sources where source["Type"] as? String == "Accessory Source" && source["Is Present"] as? Bool != false {
            let id = source["Group Identifier"] as? String ?? source["Accessory Identifier"] as? String ?? source["Name"] as? String ?? "?"
            if groups[id] == nil { order.append(id) }
            groups[id, default: []].append(source)
        }
        return order.compactMap { id in
            let members = groups[id] ?? []
            let main = members.first { $0["Part Identifier"] as? String != "Case" } ?? members[0]
            var name = main["Name"] as? String ?? String(localized: "Accessory")
            if main["Part Identifier"] as? String == "Case", name.hasSuffix(" Case") { name.removeLast(5) }
            var parts: [Accessory.Part] = []
            for member in members.sorted(by: { a, _ in a["Part Identifier"] as? String != "Case" }) {
                if member["Part Identifier"] as? String == "Case" {
                    part(member, "Case").map { parts.append($0) }
                } else if let pieces = member["Combined Parts"] as? [[String: Any]], pieces.count > 1 {
                    let both = pieces.compactMap { part($0, ($0["Part Identifier"] as? String).map { String($0.prefix(1)) }) }
                    if Set(both.map(\.percent)).count == 1, Set(both.map(\.charging)).count == 1, var same = both.first {
                        same.label = nil
                        parts.append(same)
                    } else { parts += both }
                } else {
                    part(member, nil).map { parts.append($0) }
                }
            }
            guard !parts.isEmpty else { return nil }
            return Accessory(id: id, name: name, symbol: symbol(name: name, category: main["Accessory Category"] as? String ?? ""), parts: parts)
        }
    }

    private nonisolated static func part(_ source: [String: Any], _ label: String?) -> Accessory.Part? {
        guard let level = source["Current Capacity"] as? Int else { return nil }
        let most = source["Max Capacity"] as? Int ?? 100
        let percent = most > 0 ? level * 100 / most : level
        let charging = source["Is Charging"] as? Bool ?? false
        return .init(label: label, percent: percent, charging: charging, low: !charging && percent <= (source["Low Warn Level"] as? Int ?? 20))
    }

    nonisolated static func symbol(name: String, category: String) -> String {
        let text = (name + " " + category).lowercased()
        let table = [("airpods max", "airpods.max"), ("airpods pro", "airpodspro"), ("airpods", "airpods"), ("beats", "beats.headphones"),
                     ("trackpad", "rectangle.and.hand.point.up.left"), ("mouse", "magicmouse"), ("keyboard", "keyboard"), ("watch", "applewatch"),
                     ("iphone", "iphone"), ("ipad", "ipad"), ("pencil", "applepencil"), ("game", "gamecontroller"), ("speaker", "hifispeaker"),
                     ("head", "headphones"), ("audio", "headphones")]
        return table.first { text.contains($0.0) }?.1 ?? "dot.radiowaves.left.and.right"
    }
}
