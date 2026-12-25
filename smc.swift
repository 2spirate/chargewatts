import IOKit

/// Lecture seule des capteurs de la puce SMC, mis à jour en continu
/// (le registre AppleSmartBattery n'est rafraîchi qu'environ une fois par minute).
final class SMC {
    static let shared = SMC()
    private var conn: io_connect_t = 0

    private init() {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard s != 0 else { return }
        IOServiceOpen(s, mach_task_self_, 0, &conn)
        IOObjectRelease(s)
    }

    // Structure de 80 octets : clé@0, taille@28, type@32, résultat@40, commande@42, données@48.
    private func call(_ input: [UInt8]) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: 80), size = 80
        guard conn != 0, IOConnectCallStructMethod(conn, 2, input, 80, &out, &size) == KERN_SUCCESS,
              out[40] == 0 else { return nil }
        return out
    }

    func value(_ key: String) -> Double? {
        var q = [UInt8](repeating: 0, count: 80)
        for (i, c) in key.utf8.reversed().enumerated() { q[i] = c }
        q[42] = 9 // infos de la clé
        guard let meta = call(q) else { return nil }
        q[28] = meta[28]
        q[42] = 5 // lecture
        guard let d = call(q)?[48..<52] else { return nil }
        let v: Double
        switch String(decoding: meta[32..<36].reversed(), as: UTF8.self) {
        case "flt ": v = Double(d.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        case "si16": v = Double(d.withUnsafeBytes { $0.loadUnaligned(as: Int16.self) })
        case "ui16": v = Double(d.withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) })
        default: return nil
        }
        return v.isFinite ? v : nil
    }
}
