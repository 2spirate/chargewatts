import Foundation

/// Puissance moyenne du processeur par application, sur les dix dernières secondes environ.
/// macOS ne donne accès qu'aux processus de l'utilisateur, et hors écran et puce graphique.
final class AppEnergy {
    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    /// Rattache un processus auxiliaire à son app (fonction système non documentée, facultative).
    private let responsible = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Responsible.self) }
    private var history: [(time: TimeInterval, energy: [pid_t: UInt64])] = []

    func reset() { history = [] }

    /// Relève les compteurs ; renvoie nil tant qu'il n'y a pas deux relevés à comparer.
    func sample() -> [(name: String, watts: Double)]? {
        history.append((ProcessInfo.processInfo.systemUptime, counters()))
        if history.count > 6 { history.removeFirst() }
        guard history.count > 1, let first = history.first, let last = history.last else { return nil }
        let seconds = last.time - first.time
        guard seconds > 0.2 else { return nil }

        var totals: [String: Double] = [:]
        for (pid, energy) in last.energy {
            // Un processus apparu entre-temps est compté à partir de son premier relevé.
            guard let start = history.lazy.compactMap({ $0.energy[pid] }).first, energy > start else { continue }
            totals[name(of: pid), default: 0] += Double(energy - start) / 1e9 / seconds
        }
        return totals.map { (name: $0.key, watts: $0.value) }.sorted { $0.watts > $1.watts }
    }

    private func counters() -> [pid_t: UInt64] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var result: [pid_t: UInt64] = [:]
        for pid in pids.prefix(max(n, 0)) {
            var info = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            if status == 0 { result[pid] = info.ri_energy_nj }
        }
        return result
    }

    /// Nom de l'app la plus englobante, sinon celui de l'exécutable.
    private func name(of pid: pid_t) -> String {
        for p in [responsible?(pid) ?? pid, pid] where p > 0 {
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(p, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let parts = String(cString: buffer).split(separator: "/")
            let part = parts.first { $0.hasSuffix(".app") } ?? parts.last ?? "?"
            return part.hasSuffix(".app") ? String(part.dropLast(4)) : String(part)
        }
        return "Autre"
    }
}
