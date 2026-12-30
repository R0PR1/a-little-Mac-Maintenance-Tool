import AppKit
import Combine
import SwiftUI

// MARK: - Language

/// The language chosen in Settings, or the one of macOS.
private(set) var french = false
private(set) var locale = Locale.current

func setLanguage(_ choice: String?) {
    switch choice {
    case "en", "fr":
        french = choice == "fr"
        locale = Locale(identifier: french ? "fr_FR" : "en_US")
    default:
        french = Locale.preferredLanguages.first?.hasPrefix("fr") ?? false
        locale = .current
    }
}

func tr(_ english: String, _ frenchText: String) -> String {
    french ? frenchText : english
}

// MARK: - Snapshot written by `mm status --json`

struct Check: Decodable {
    var label: String
    var detail: String
    var state: String
}

struct Agent: Decodable, Identifiable {
    var id: String
    var label: String
    var version: String
    var latest: String
    var channel: String
    var package: String
    var state: String
    var replacement: String
    var manual: String?
    /// What to do when mm cannot update it: a command or a download page. mm 0.2 did not write it.
    var todo: String { manual ?? "" }
}

struct Folder: Decodable {
    var label: String
    var kind: String
    var kb: String
    var path: String
    var bytes: Int64 { (Int64(kb) ?? 0) * 1024 }
}

struct Table<Item: Decodable>: Decodable {
    var checkedAt: Int
    var items: [Item]
}

struct Homebrew: Decodable {
    var formulae: [String]
    var casks: [String]
}

struct Running: Decodable {
    var job: String
}

struct Settings: Decodable {
    var dailyEnabled: Bool
    var weeklyEnabled: Bool
    var weeklyUpgrade: Bool
    var upgradeCasks: Bool
    var weeklyAgents: Bool
    var menubarRight: Bool
    var aiProvider: String
    /// mm 0.2 did not write it.
    var language: String?
    var dailyHour: Int
    var dailyMinute: Int
    var weeklyDay: Int
    var weeklyHour: Int
    var weeklyMinute: Int
}

struct Host: Decodable {
    var model: String
    var macos: String
    var arch: String
}

struct Snapshot: Decodable {
    var version: String
    var checkedAt: Int
    var running: Running?
    var host: Host
    var checks: [Check]
    var homebrew: Homebrew?
    var agents: Table<Agent>?
    var cloud: Table<Agent>?
    var storage: Table<Folder>?
    var settings: Settings

    static func load(_ url: URL) throws -> Snapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Snapshot.self, from: Data(contentsOf: url))
    }
}

// MARK: - Problems, most serious first

enum MmAction {
    case tab(MmTab)
    case open(String)
    case upgradePackages
    case enableDaily
}

struct Problem: Identifiable {
    var id: String
    var serious: Bool
    var title: String
    var detail: String
    var button: String?
    var action: MmAction?

    func covers(_ label: String) -> Bool {
        switch label {
        case "Formulae", "Casks": return id == "Homebrew"
        case "AI agents": return id == label || id.hasPrefix("agents-")
        case "Cloud CLIs": return id == label || id.hasPrefix("cloud-")
        default: return id == label
        }
    }
}

private func pane(_ path: String) -> MmAction { .open("x-apple.systempreferences:" + path) }

func localAge(_ text: String) -> String {
    guard french, let match = text.wholeMatch(of: #/(\d+)([mhd]) ago/#) else {
        return text == "just now" ? tr(text, "à l'instant") : text
    }
    let unit = ["m": "min", "h": "h", "d": "j"][String(match.2)] ?? ""
    return "il y a \(match.1) \(unit)"
}

func age(since epoch: Int) -> String {
    let delta = max(0, Int(Date().timeIntervalSince1970) - epoch)
    switch delta {
    case ..<60: return localAge("just now")
    case ..<3600: return localAge("\(delta / 60)m ago")
    case ..<86400: return localAge("\(delta / 3600)h ago")
    default: return localAge("\(delta / 86400)d ago")
    }
}

func weekday(_ index: Int) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    return calendar.weekdaySymbols[min(6, max(0, index))]
}

func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file).locale(locale))
}

struct DiskSpace {
    var free: Int64
    var total: Int64
    var used: Double { total > 0 ? 1 - Double(free) / Double(total) : 0 }
    var text: String { tr("\(size(free)) free of \(size(total))", "\(size(free)) libres sur \(size(total))") }

    static var current: DiskSpace {
        let url = URL(fileURLWithPath: "/System/Volumes/Data")
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        return DiskSpace(free: Int64(values?.volumeAvailableCapacity ?? 0), total: Int64(values?.volumeTotalCapacity ?? 0))
    }
}

func displayName(_ label: String) -> String {
    switch label {
    case "Daily check": return tr("Daily check", "Contrôle quotidien")
    case "Weekly upgrade": return tr("Weekly upgrade", "Mise à jour hebdo")
    case "Formulae": return tr("Formulae", "Formules")
    case "Disk": return tr("Disk", "Disque")
    case "Memory": return tr("Memory", "Mémoire")
    case "Thermal": return tr("Temperature", "Température")
    case "Battery": return tr("Battery", "Batterie")
    case "macOS updates": return tr("macOS updates", "Mises à jour macOS")
    case "AI agents": return tr("AI agents", "Agents IA")
    case "Cloud CLIs": return tr("Cloud CLIs", "CLI cloud")
    case "App caches": return tr("App caches", "Caches des apps")
    case "Tool caches": return tr("Tool caches", "Caches d'outils")
    case "Xcode tools": return tr("Xcode tools", "Outils Xcode")
    default: return label
    }
}

extension Snapshot {
    func state(_ label: String) -> String? { checks.first { $0.label == label }?.state }

    var packages: Int { (homebrew?.formulae.count ?? 0) + (homebrew?.casks.count ?? 0) }

    var problems: [Problem] {
        var found: [Problem] = []
        for check in checks where check.state == "warn" || check.state == "error" {
            let settings = tr("Settings", "Réglages")
            var problem = Problem(id: check.label, serious: check.state == "error",
                                  title: displayName(check.label), detail: localAge(check.detail))
            switch check.label {
            case "Formulae", "Casks":
                if found.contains(where: { $0.id == "Homebrew" }) { continue }
                let formulae = homebrew?.formulae.count ?? 0, casks = homebrew?.casks.count ?? 0
                problem.id = "Homebrew"
                problem.title = tr("\(packages) packages to update", "\(packages) paquets à mettre à jour")
                problem.detail = [formulae > 0 ? tr("Formulae: \(formulae)", "Formules : \(formulae)") : nil,
                                  casks > 0 ? "Casks\(tr(":", " :")) \(casks)" : nil].compactMap { $0 }.joined(separator: ", ")
                problem.button = tr("Update…", "Mettre à jour…")
                problem.action = .upgradePackages
            case "Disk":
                problem.title = problem.serious ? tr("Disk almost full", "Disque presque plein") : tr("Disk filling up", "Disque bientôt plein")
                problem.detail = DiskSpace.current.text
                problem.button = tr("See what uses space", "Voir ce qui prend de la place")
                problem.action = .tab(.storage)
            case "Memory":
                problem.title = tr("Memory under pressure", "Mémoire sous pression")
                problem.detail = tr("Quit apps you are not using", "Quitte les apps inutilisées")
                problem.button = tr("Activity", "Moniteur")
                problem.action = .open("/System/Applications/Utilities/Activity Monitor.app")
            case "Thermal":
                problem.title = tr("Slowed down by heat", "Ralenti par la chaleur")
                problem.detail = tr("The processor is limiting its speed", "Le processeur réduit sa vitesse")
            case "FileVault":
                problem.title = tr("FileVault is off", "FileVault désactivé")
                problem.detail = tr("The disk is not encrypted", "Le disque n'est pas chiffré")
                problem.button = settings
                problem.action = pane("com.apple.settings.PrivacySecurity.extension?FileVault")
            case "Time Machine":
                let dated = check.detail.hasSuffix("ago")
                problem.title = dated ? tr("Backup is getting old", "Sauvegarde trop ancienne") : tr("No backup", "Aucune sauvegarde")
                problem.detail = dated ? tr("Last one \(check.detail)", "La dernière date d'\(localAge(check.detail))")
                    : tr("Time Machine has never finished one", "Time Machine n'en a terminé aucune")
                problem.button = settings
                problem.action = pane("com.apple.Time-Machine-Settings.extension")
            case "macOS updates":
                problem.title = tr("macOS does not check for updates", "macOS ne cherche pas ses mises à jour")
                problem.detail = tr("Automatic checking is off", "La recherche automatique est désactivée")
                problem.button = settings
                problem.action = pane("com.apple.Software-Update-Settings.extension")
            case "Gatekeeper", "SIP":
                problem.title = tr("\(check.label) is off", "\(check.label) désactivé")
                problem.detail = tr("A macOS protection is disabled", "Une protection de macOS est coupée")
                problem.button = tr("Details", "Détails")
                problem.action = .tab(.security)
            case "Daily check":
                problem.title = tr("Daily check is not running", "Contrôle quotidien inactif")
                problem.detail = tr("Its schedule is not loaded", "Sa planification n'est pas chargée")
                problem.button = tr("Turn on", "Activer")
                problem.action = .enableDaily
            case "AI agents", "Cloud CLIs":
                let cloudTools = check.label == "Cloud CLIs"
                let tab: MmTab = cloudTools ? .cloud : .agents
                let items = (cloudTools ? cloud : agents)?.items ?? []
                for agent in items where agent.state == "unsupported" {
                    found.append(Problem(id: "\(tab.rawValue)-\(agent.id)", serious: false,
                                         title: tr("\(agent.label) is discontinued", "\(agent.label) abandonné"),
                                         detail: tr("It no longer gets updates", "Il ne reçoit plus de mises à jour"),
                                         button: tr("Details", "Détails"), action: .tab(tab)))
                }
                let outdated = items.filter { $0.state == "outdated" }
                if outdated.isEmpty { continue }
                problem.title = cloudTools ? tr("Cloud CLIs to update: \(outdated.count)", "CLI cloud à mettre à jour : \(outdated.count)")
                    : outdated.count == 1 ? tr("1 AI agent to update", "1 agent IA à mettre à jour")
                    : tr("\(outdated.count) AI agents to update", "\(outdated.count) agents IA à mettre à jour")
                problem.detail = outdated.map(\.label).joined(separator: ", ")
                problem.button = tr("See", "Voir")
                problem.action = .tab(tab)
            case let label where label.hasSuffix(" access"):
                let name = label.replacingOccurrences(of: " access", with: "")
                problem.title = tr("\(name) has too much access", "\(name) a trop de droits")
                problem.detail = tr("It can act without asking you", "Il peut agir sans te demander")
                problem.button = tr("Details", "Détails")
                problem.action = .tab(.security)
            default:
                break
            }
            found.append(problem)
        }
        return found.filter(\.serious) + found.filter { !$0.serious }
    }
}

// MARK: - Store: runs mm, publishes the result

final class MmStore: ObservableObject {
    @Published var snapshot: Snapshot? { didSet { setLanguage(snapshot?.settings.language) } }
    @Published var job: String?
    @Published var output = ""
    @Published var tab: MmTab = .overview { didSet { accounts = nil } }
    @Published var accounts: [Check]?
    @Published var answer: String?
    @Published var answerProblems: [Problem] = []
    @Published var asking = false
    @Published var error: String?

    var showWindow: () -> Void = {}
    let cleanup = LocalSnapshots(defaults: .standard, measure: LocalSnapshots.freeBytes,
                                 run: LocalSnapshots.tmutil,
                                 lock: FileManager.default.temporaryDirectory.appendingPathComponent("io.mm.extra.snapshots.lock"))
    @Published var cleanupStatus = ""
    private var checkingSnapshots = false

    func checkSnapshots() {
        guard cleanup.enabled, !checkingSnapshots else { return }
        checkingSnapshots = true
        cleanupStatus = tr("Checking…", "Vérification…")
        DispatchQueue.global(qos: .utility).async { [self] in
            let status = cleanup.check()
            DispatchQueue.main.async { [self] in
                checkingSnapshots = false
                cleanupStatus = cleanup.enabled ? status : ""
            }
        }
    }

    private var refreshing = false
    private var refreshAgain = false

    let root: String = ProcessInfo.processInfo.environment["MM_ROOT"]
        ?? Bundle.main.bundleURL.appendingPathComponent("../../..").standardizedFileURL.path
    private var bin: String { ProcessInfo.processInfo.environment["MM_BIN"] ?? root + "/bin/mm" }
    private let cache = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/mm/last-status.json")

    var problems: [Problem] { snapshot?.problems ?? [] }
    var running: String? { job ?? snapshot?.running?.job }

    func loadCache() {
        do {
            snapshot = try Snapshot.load(cache)
            error = nil
        } catch {
            if FileManager.default.fileExists(atPath: cache.path) { self.error = "\(error)" }
        }
    }

    /// `onChunk` gets output as it arrives, so a chatty command never fills the pipe and blocks.
    private func run(_ arguments: [String], onChunk: @escaping (String) -> Void = { _ in }, done: @escaping (Int32) -> Void) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: bin)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            onChunk("\(bin): \(error.localizedDescription)\n")
            return done(2)
        }
        DispatchQueue.global().async {
            while case let data = pipe.fileHandleForReading.availableData, !data.isEmpty {
                let text = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { onChunk(text) }
            }
            process.waitUntilExit()
            DispatchQueue.main.async { done(process.terminationStatus) }
        }
    }

    func refresh() {
        if refreshing {
            refreshAgain = true
            return
        }
        refreshing = true
        checkSnapshots()
        run(["status", "--json"]) { [self] _ in
            refreshing = false
            loadCache()
            if refreshAgain {
                refreshAgain = false
                refresh()
            }
        }
    }

    func start(_ title: String, _ arguments: [String], show: Bool = true) {
        guard running == nil else { return }
        job = title
        output = "mm \(arguments.joined(separator: " "))\n"
        if show {
            tab = .activity
            showWindow()
        }
        run(arguments, onChunk: { [self] in output = String((output + $0).suffix(60000)) }) { [self] code in
            // Exit code 1 means "needs attention", which is a normal result.
            output += code <= 1 ? tr("\nDone.\n", "\nTerminé.\n") : tr("\nFailed (code \(code)).\n", "\nÉchec (code \(code)).\n")
            job = nil
            refresh()
        }
    }

    func check() { start(tr("Checking", "Vérification"), ["internal", "daily"], show: false) }
    func measureStorage() { start(tr("Measuring folders", "Mesure des dossiers"), ["storage"], show: false) }
    func set(_ key: String, _ value: String) { run(["config", "set", key, value]) { [self] _ in refresh() } }
    func schedule(_ name: String, _ on: Bool) { run(["schedule", on ? "enable" : "disable", name]) { [self] _ in refresh() } }

    func confirm(_ title: String, _ text: String, _ button: String, payload: String? = nil) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: tr("Cancel", "Annuler"))
        if let payload {
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = NSRect(x: 0, y: 0, width: 420, height: 200)
            (scroll.documentView as? NSTextView)?.string = payload
            (scroll.documentView as? NSTextView)?.isEditable = false
            alert.accessoryView = scroll
        }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    func upgradePackages() {
        let names = (snapshot?.homebrew?.formulae ?? []) + (snapshot?.homebrew?.casks ?? [])
        let hasCasks = !(snapshot?.homebrew?.casks.isEmpty ?? true)
        guard confirm(tr("Update \(names.count) packages?", "Mettre à jour \(names.count) paquets ?"),
                      names.joined(separator: ", "), tr("Update", "Mettre à jour")) else { return }
        start(tr("Updating packages", "Mise à jour des paquets"), hasCasks ? ["upgrade", "--casks"] : ["upgrade"])
    }

    func updateAgent(_ agent: Agent, _ command: String) {
        guard confirm(tr("Update \(agent.label)?", "Mettre à jour \(agent.label) ?"),
                      tr("If it is running, mm skips it so no work is lost.", "S'il est en cours d'utilisation, mm le laisse tel quel pour ne rien interrompre."),
                      tr("Update", "Mettre à jour")) else { return }
        start(tr("Updating \(agent.label)", "Mise à jour de \(agent.label)"), [command, "update", agent.id])
    }

    /// mm works out the command again before running it, so only the name is passed.
    func fix(_ agent: Agent, _ command: String) {
        guard confirm(tr("Run this command?", "Lancer cette commande ?"),
                      agent.todo.replacingOccurrences(of: " && ", with: "\n"), tr("Run", "Lancer")) else { return }
        start(agent.label, [command, "fix", agent.id])
    }

    /// Account names can reveal clients: they stay in memory, only while they are shown.
    func showAccounts() {
        var text = ""
        accounts = []
        run(["cloud", "accounts", "--json"], onChunk: { text += $0 }) { [self] _ in
            guard accounts != nil else { return }
            accounts = (try? JSONDecoder().decode([Check].self, from: Data(text.utf8)))
                ?? [Check(label: tr("Error", "Erreur"), detail: text, state: "error")]
        }
    }

    func perform(_ action: MmAction) {
        switch action {
        case let .tab(target):
            tab = target
            showWindow()
        case let .open(target):
            let url = target.hasPrefix("/") ? URL(fileURLWithPath: target) : URL(string: target)
            if let url { NSWorkspace.shared.open(url) }
        case .upgradePackages: upgradePackages()
        case .enableDaily: schedule("daily", true)
        }
    }

    func ask(_ question: String) {
        guard !asking, !question.isEmpty else { return }
        let provider = snapshot?.settings.aiProvider ?? "local"
        answerProblems = []
        if provider == "local" {
            asking = true
            answer = nil
            Task { @MainActor in
                do {
                    answerLocally(try await MmAsk.topic(of: question))
                } catch {
                    answer = error.localizedDescription
                }
                asking = false
            }
            return
        }
        var preview = ""
        run(["ask", "--with", provider, "--preview", question], onChunk: { preview += $0 }) { [self] _ in
            let name = provider.capitalized
            if confirm(tr("Send this to \(name)?", "Envoyer ceci à \(name) ?"),
                       tr("This is everything that leaves your Mac.", "Voici tout ce qui quitte ton Mac."),
                       tr("Send", "Envoyer"), payload: preview) {
                send(["ask", "--with", provider, "--yes", question])
            }
        }
    }

    func answerLocally(_ topic: Topic) {
        guard topic != .other else {
            return answer = tr("mm only knows about the state of this Mac.", "mm ne connaît que l'état de ce Mac.")
        }
        let all = topic == .everything
        answerProblems = problems.filter { all || !topic.checks.filter($0.covers).isEmpty }
        let fine = (snapshot?.checks ?? []).filter { $0.state == "ok" && topic.checks.contains($0.label) }
        var lines: [String] = []
        if answerProblems.isEmpty {
            lines.append(tr("Nothing to report.", "Rien à signaler."))
        }
        if !fine.isEmpty {
            lines.append(tr("Fine: ", "Sans problème : ") + fine.map { displayName($0.label) }.joined(separator: ", ") + ".")
        }
        if topic == .disk, let folders = snapshot?.storage?.items.prefix(3), !folders.isEmpty {
            lines.append(tr("Largest folders measured: ", "Plus gros dossiers mesurés : ")
                + folders.map { "\(displayName($0.label)) (\(size($0.bytes)))" }.joined(separator: ", ") + ".")
        }
        answer = lines.joined(separator: " ")
    }

    private func send(_ arguments: [String]) {
        asking = true
        answer = ""
        run(arguments, onChunk: { [self] in answer = (answer ?? "") + $0 }) { [self] _ in
            asking = false
            answer = answer?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

// MARK: - Menu bar item

/// Four states that differ by shape as well as colour.
func statusImage(problems: [Problem], running: Bool) -> NSImage {
    let serious = problems.first?.serious ?? false
    let text = running || problems.isEmpty ? "mm" : "mm \(problems.count)"
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
        .foregroundColor: serious && !running ? NSColor.white : NSColor.labelColor,
    ]
    let textSize = (text as NSString).size(withAttributes: attributes)
    let bounds = NSRect(x: 0, y: 0, width: ceil(textSize.width) + 10, height: 18)
    return NSImage(size: bounds.size, flipped: false) { _ in
        if running {
            NSColor.systemGreen.setFill()
            NSRect(x: 5, y: 0, width: textSize.width, height: 2).fill()
        } else if serious {
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        } else if !problems.isEmpty {
            NSColor.systemOrange.setStroke()
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 5, yRadius: 5)
            outline.lineWidth = 1.5
            outline.stroke()
        }
        (text as NSString).draw(at: NSPoint(x: 5, y: (bounds.height - textSize.height) / 2), withAttributes: attributes)
        return true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = MmStore()
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var window: NSWindow?
    private var timer: Timer?
    private var watching: [AnyCancellable] = []
    private var pinnedRight: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.loadCache()
        store.showWindow = { [weak self] in self?.showWindow() }

        let host = NSHostingController(rootView: PanelView(store: store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        placeItem()
        // objectWillChange fires before the change, so read the store on the next turn.
        store.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }.store(in: &watching)
        store.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.store.refresh() }
        timer?.tolerance = 60
    }

    /// macOS keeps Control Center and the clock rightmost; position 0 is the slot just before them.
    /// The key is undocumented: if a future macOS ignores it, the item simply appears where macOS puts it.
    private func placeItem() {
        let right = store.snapshot?.settings.menubarRight ?? true
        guard item == nil || right != pinnedRight else { return }
        pinnedRight = right
        if item != nil, !right { return }
        if right { UserDefaults.standard.set(0, forKey: "NSStatusItem Preferred Position mm") }
        if let item { NSStatusBar.system.removeStatusItem(item) }

        let created = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        created.autosaveName = "mm"
        created.button?.target = self
        created.button?.action = #selector(clicked)
        created.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item = created
        update()
    }

    private func update() {
        placeItem()
        let problems = store.problems
        item?.button?.image = statusImage(problems: problems, running: store.running != nil)
        let summary = store.running ?? (problems.isEmpty ? tr("all good", "tout va bien") : problems.map(\.title).joined(separator: ", "))
        item?.button?.toolTip = "mm: \(summary)"
        item?.button?.setAccessibilityLabel("mm: \(summary)")
    }

    @objc private func clicked() {
        guard let button = item?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: tr("Open mm", "Ouvrir mm"), action: #selector(showWindow), keyEquivalent: "").target = self
            menu.addItem(withTitle: tr("Quit mm", "Quitter mm"), action: #selector(quit), keyEquivalent: "").target = self
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            if Int(Date().timeIntervalSince1970) - (store.snapshot?.checkedAt ?? 0) > 60 { store.refresh() }
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func showWindow() {
        popover.close()
        if window?.isVisible != true { store.accounts = nil }
        if window == nil {
            let created = NSWindow(contentViewController: NSHostingController(rootView: MainView(store: store)))
            created.title = "mm"
            created.setContentSize(NSSize(width: 820, height: 540))
            created.isReleasedWhenClosed = false
            created.center()
            window = created
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The LaunchAgent has KeepAlive, so quitting means unloading it.
    @objc private func quit() {
        let bootout = Process()
        bootout.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        bootout.arguments = ["bootout", "gui/\(getuid())/io.mm.menubar"]
        try? bootout.run()
        bootout.waitUntilExit()
        NSApp.terminate(nil)
    }
}

// MARK: - Entry point

@main
enum MmExtraMain {
    static let delegate = AppDelegate()

    static func main() {
        let arguments = CommandLine.arguments
        setLanguage(nil)
        if arguments.count == 2, arguments[1] == "--ask" {
            Task { exit(await MmAsk.run()) }
            dispatchMain()
        }
        if arguments.count == 3, arguments[1] == "--problems" {
            do {
                for problem in try Snapshot.load(URL(fileURLWithPath: arguments[2])).problems {
                    print(problem.serious ? "error" : "warn", problem.id)
                }
                exit(0)
            } catch {
                print(error)
                exit(2)
            }
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if arguments.count == 4, arguments[1] == "--render" {
            exit(renderScreens(snapshot: arguments[2], into: arguments[3]))
        }
        app.delegate = delegate
        app.run()
    }
}
