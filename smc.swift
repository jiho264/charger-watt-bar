import Foundation
import IOKit

/// Read-only access to the SMC power sensors, which refresh about every second.
final class SMC {
    private var conn: io_connect_t = 0

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return nil }
    }
    deinit { IOServiceClose(conn) }

    /// Value of a 4-character float ("flt ") key, or nil if it cannot be read.
    func float(_ name: String) -> Double? {
        read(name, type: "flt ").map { Double($0.withUnsafeBytes { $0.loadUnaligned(as: Float32.self) }) }
    }

    /// Value of a signed 32-bit ("si32") key, or nil if it cannot be read.
    func int32(_ name: String) -> Int32? {
        read(name, type: "si32").map { $0.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) } }
    }

    /// The four data bytes of a key of the given type.
    private func read(_ name: String, type: String) -> [UInt8]? {
        // 80-byte SMCParamStruct: key @0, dataSize @28, dataType @32, result @40, command @42, bytes @48.
        var input = [UInt8](repeating: 0, count: 80)
        let key = name.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        withUnsafeBytes(of: key) { input.replaceSubrange(0..<4, with: $0) }

        func call(_ command: UInt8) -> [UInt8]? {
            input[42] = command
            var output = [UInt8](repeating: 0, count: 80)
            var size = output.count
            let status = IOConnectCallStructMethod(conn, 2, input, input.count, &output, &size)
            return status == KERN_SUCCESS && output[40] == 0 ? output : nil
        }

        guard let info = call(9), info[28] == 4, Array(info[32..<36]) == Array(type.utf8.reversed()) else { return nil }
        input.replaceSubrange(28..<32, with: info[28..<32])
        guard let out = call(5) else { return nil }
        return Array(out[48..<52])
    }
}
