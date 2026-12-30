import Foundation

/// Called on a background queue from the menu extra only.
struct LocalSnapshots {
    static let threshold: Int64 = 100_000_000_000
    let defaults: UserDefaults
    let measure: () -> Int64?
    let run: ([String]) throws -> String
    let lock: URL

    var enabled: Bool {
        get { defaults.bool(forKey: "autoRemoveLocalSnapshots") }
        nonmutating set { defaults.set(newValue, forKey: "autoRemoveLocalSnapshots") }
    }

    var lastResult: String? { defaults.string(forKey: "lastSnapshotRemoval") }

    static func freeBytes() -> Int64? {
        var info = statfs()
        guard statfs("/", &info) == 0, info.f_bsize > 0,
              let blocks = Int64(exactly: info.f_bavail), blocks >= 0 else { return nil }
        let (bytes, overflow) = blocks.multipliedReportingOverflow(by: Int64(info.f_bsize))
        return overflow ? nil : bytes
    }

    static func tmutil(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw NSError(domain: "tmutil", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "tmutil (\(process.terminationStatus)) \(output.prefix(240))"])
        }
        return output
    }

    private func idle() throws -> Bool? {
        let status = try run(["status"])
        guard status.hasPrefix("Backup session status:"),
              let start = status.firstIndex(of: "{"),
              let values = try? PropertyListSerialization.propertyList(
                from: Data(status[start...].utf8), format: nil) as? [String: Any],
              let running = values["Running"] as? String else { return nil }
        switch running {
        case "0": return true
        case "1": return false
        default: return nil
        }
    }

    private func hasSnapshots() throws -> Bool? {
        let lines = try run(["listlocalsnapshots", "/"]).split(whereSeparator: \.isNewline)
        guard lines.first == "Snapshots for disk /:" || lines.first == "Snapshots for volume group containing disk /:" else { return nil }
        var found = false
        for line in lines.dropFirst() {
            if line.hasPrefix("com.apple.os.update-") { continue }
            guard line.wholeMatch(of: #/com\.apple\.TimeMachine\.[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}(\.local)?/#) != nil else { return nil }
            found = true
        }
        return found
    }

    func check() -> String {
        let off = tr("Off", "Désactivé")
        guard enabled else { return off }
        let fd = open(lock.path, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return tr("Check busy or lock unavailable", "Contrôle en cours ou verrou indisponible") }
        defer { close(fd) }
        let unknown = tr("Unknown state, skipped", "État inconnu, nettoyage ignoré")
        let ready = tr("At least 100 GB free", "Au moins 100 Go libres")
        let latch = "snapshotRemovalAttempted"
        guard defaults.synchronize(), let free = measure(), free >= 0 else { return unknown }
        if free >= Self.threshold {
            defaults.removeObject(forKey: latch)
            NSLog("mm: local snapshot cleanup skipped, %lld bytes available on / (threshold %lld)", free, Self.threshold)
            return ready
        }
        guard !defaults.bool(forKey: latch) else {
            return tr("Already attempted, waiting for 100 GB free", "Déjà tenté, en attente de 100 Go libres")
        }
        var attempted = false
        let result: String
        do {
            guard let present = try hasSnapshots() else { return unknown }
            guard present else { return tr("No local snapshots", "Aucun instantané local") }
            guard let stopped = try idle() else { return unknown }
            guard stopped else { return tr("Backup in progress", "Sauvegarde en cours") }
            guard let current = measure(), current >= 0 else { return unknown }
            guard current < Self.threshold else { return ready }
            guard enabled else { return off }
            // Persist before launch so even a restart cannot repeat a failed or interrupted deletion.
            defaults.set(true, forKey: latch)
            guard defaults.synchronize(), enabled else { return unknown }
            attempted = true
            _ = try run(["deletelocalsnapshots", "/"])
            if try hasSnapshots() == false {
                result = tr("Local snapshots removed", "Instantanés locaux supprimés")
            } else {
                result = tr("Removal unconfirmed", "Suppression non confirmée")
            }
        } catch {
            let failure = tr("Check permissions", "Vérifier les autorisations") + " · " + error.localizedDescription
            guard attempted else { return failure }
            result = failure
        }
        defaults.set(Date.now.formatted() + " · " + result, forKey: "lastSnapshotRemoval")
        return tr("Attempt finished", "Tentative terminée")
    }
}
