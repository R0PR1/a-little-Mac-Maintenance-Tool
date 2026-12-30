import Foundation

func tr(_ english: String, _ french: String) -> String { english }

@main
enum SnapshotTests {
    static func main() {
        let suite = "mm.tests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let lock = URL(fileURLWithPath: CommandLine.arguments[1])
        let limit: Int64 = 100_000_000_000
        var readings: [Int64?] = []
        let empty = "Snapshots for disk /:"
        let full = empty + "\ncom.apple.TimeMachine.2026-12-29-120000.local"
        var listing = full
        var running = "0"
        var deletes = 0
        var deny = false
        var calls = 0
        var onStatus = {}
        func make() -> LocalSnapshots {
            LocalSnapshots(defaults: UserDefaults(suiteName: suite)!, measure: {
                readings.removeFirst()
            }, run: { args in
                calls += 1
                switch args {
                case ["listlocalsnapshots", "/"]: return listing
                case ["status"]:
                    onStatus()
                    return "Backup session status:\n{ ClientID = \"com.apple.backupd\"; Running = \(running); }"
                case ["deletelocalsnapshots", "/"]:
                    deletes += 1
                    if deny { throw CocoaError(.fileWriteNoPermission) }
                    listing = empty
                    return ""
                default: fatalError("Unexpected command")
                }
            }, lock: lock)
        }
        let check = make()
        assert(!check.enabled && check.check() == "Off")
        check.enabled = true
        assert(make().enabled)
        func test(_ values: Int64?...) -> String {
            readings = values
            return check.check()
        }
        let low = limit - 1
        assert(test(nil).contains("Unknown"))
        assert(test(limit).contains("At least"))
        assert(test(limit + 1).contains("At least"))
        assert(calls == 0)
        listing = empty
        assert(test(low).contains("No local"))
        listing = "unrecognized"
        assert(test(low).contains("Unknown"))
        listing = full
        running = "1"
        assert(test(low).contains("progress"))
        running = "unknown"
        assert(test(low).contains("Unknown"))
        running = "0"
        assert(test(low, nil).contains("Unknown"))
        assert(test(low, limit).contains("At least"))
        onStatus = { check.enabled = false }
        assert(test(low, low) == "Off")
        assert(deletes == 0)
        check.enabled = true
        onStatus = { assert(make().check().contains("busy")) }
        assert(test(low, low).contains("finished"))
        assert(deletes == 1 && make().lastResult!.contains("removed"))
        readings = [low]
        assert(make().check().contains("Already"))
        assert(test(limit).contains("At least"))
        listing = full
        deny = true
        assert(test(0, 0).contains("finished"))
        assert(make().lastResult!.contains("permissions"))
        assert(test(low).contains("Already") && deletes == 2)
    }
}
