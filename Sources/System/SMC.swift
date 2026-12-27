import Foundation
import IOKit

/// Read-only access to the Mac's power sensors. There is deliberately no write path here.
final class SMC {
    static let shared = SMC()

    private typealias Bytes = (UInt64, UInt64, UInt64, UInt64)
    private struct Version { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
    private struct Limits { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, memory: UInt32 = 0 }
    private struct KeyInfo { var size: UInt32 = 0, type: UInt32 = 0; var attributes: UInt8 = 0 }
    /// 80 bytes, laid out as the AppleSMC driver expects. The value starts at byte 48.
    private struct Message {
        var key: UInt32 = 0
        var version = Version()
        var limits = Limits()
        var info = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0, status: UInt8 = 0, command: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes = (0, 0, 0, 0)
    }

    private var connection: io_connect_t = 0
    private var known: [String: KeyInfo] = [:]
    private static let float = code("flt "), signed = code("si16"), unsigned = code("ui16")

    private init() {
        guard MemoryLayout<Message>.stride == 80 else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
    }

    /// The value of a number sensor, or nil if this Mac doesn't have it.
    func value(_ key: String) -> Double? {
        guard connection != 0 else { return nil }
        var ask = Message()
        ask.key = Self.code(key)
        if known[key] == nil {
            ask.command = 9
            known[key] = call(ask)?.info ?? KeyInfo()
        }
        guard let info = known[key], [Self.float, Self.signed, Self.unsigned].contains(info.type) else { return nil }
        ask.info.size = info.size
        ask.command = 5
        guard let answer = call(ask) else { return nil }
        switch info.type {
        case Self.signed: return Double(Int16(truncatingIfNeeded: answer.bytes.0))
        case Self.unsigned: return Double(UInt16(truncatingIfNeeded: answer.bytes.0))
        default:
            let number = Double(Float(bitPattern: UInt32(truncatingIfNeeded: answer.bytes.0)))
            return number.isFinite ? number : nil
        }
    }

    private func call(_ message: Message) -> Message? {
        var input = message, output = Message()
        var size = MemoryLayout<Message>.stride
        let status = IOConnectCallStructMethod(connection, 2, &input, size, &output, &size)
        return status == kIOReturnSuccess && output.result == 0 ? output : nil
    }

    private static func code(_ text: String) -> UInt32 { text.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
}
