import AppKit
import SwiftUI
import WebKit

enum MmTab: String, CaseIterable, Identifiable {
    case overview, agents, cloud, storage, homebrew, security, settings, activity, guide
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return tr("Overview", "Vue d'ensemble")
        case .agents: return tr("AI agents", "Agents IA")
        case .cloud: return "Cloud"
        case .storage: return tr("Storage", "Stockage")
        case .homebrew: return "Homebrew"
        case .security: return tr("Security", "Sécurité")
        case .settings: return tr("Settings", "Réglages")
        case .activity: return tr("Activity", "Activité")
        case .guide: return tr("Guide", "Guide")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.50percent"
        case .agents: return "terminal"
        case .cloud: return "cloud"
        case .storage: return "internaldrive"
        case .homebrew: return "shippingbox"
        case .security: return "lock.shield"
        case .settings: return "gearshape"
        case .activity: return "text.alignleft"
        case .guide: return "book"
        }
    }
}

// MARK: - Shared pieces

struct StateMark: View {
    var state: String

    var body: some View {
        switch state {
        case "ok", "bundled": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case "warn", "outdated": Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case "error", "unsupported": Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        default: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }
}

struct ProblemRow: View {
    @ObservedObject var store: MmStore
    var problem: Problem

    var body: some View {
        HStack(spacing: 10) {
            StateMark(state: problem.serious ? "error" : "warn")
            VStack(alignment: .leading, spacing: 1) {
                Text(problem.title)
                Text(problem.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if let button = problem.button, let action = problem.action {
                Button(button) { store.perform(action) }.controlSize(.small)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct DiskMeter: View {
    var body: some View {
        let used = DiskSpace.current.used
        ProgressView(value: used)
            .tint(used >= 0.9 ? .red : used >= 0.8 ? .orange : .accentColor)
            .accessibilityLabel(tr("Disk used", "Disque utilisé"))
    }
}

struct AskField: View {
    @ObservedObject var store: MmStore
    @State private var question = ""

    var body: some View {
        let provider = store.snapshot?.settings.aiProvider ?? "local"
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField(tr("Ask about this Mac", "Une question sur ce Mac"), text: $question)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { store.ask(question) }
                    .disabled(store.asking)
                if store.asking {
                    ProgressView().controlSize(.small)
                } else {
                    Button(tr("Ask", "Demander")) { store.ask(question) }.controlSize(.small).disabled(question.isEmpty)
                }
            }
            ForEach(store.answerProblems) { ProblemRow(store: store, problem: $0) }
            if let answer = store.answer, !answer.isEmpty {
                Text(answer).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Text(provider == "local" ? tr("Understood by on-device AI, answered by mm. Nothing leaves this Mac.", "Comprise par l'IA locale, réponse de mm. Rien ne quitte ce Mac.")
                : tr("\(provider.capitalized) answers. mm asks before sending.", "\(provider.capitalized) répond. mm demande avant d'envoyer."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Panel under the menu bar item

struct PanelView: View {
    @ObservedObject var store: MmStore

    var body: some View {
        let problems = store.problems
        VStack(alignment: .leading, spacing: 0) {
            header(problems).padding(16)
            let rest = problems.first?.serious == true ? Array(problems.dropFirst()) : problems
            if !rest.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(rest.prefix(5)) { ProblemRow(store: store, problem: $0) }
                    if rest.count > 5 {
                        Button(tr("\(rest.count - 5) more", "\(rest.count - 5) de plus")) { store.perform(.tab(.overview)) }.buttonStyle(.link)
                    }
                }.padding(16)
            }
            let fine = (store.snapshot?.checks ?? []).filter { $0.state == "ok" }.map { displayName($0.label) }
            if !fine.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 10) {
                    StateMark(state: "ok")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("\(fine.count) checks are fine", "\(fine.count) contrôles sans problème"))
                        Text(fine.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(16)
            }
            Divider()
            AskField(store: store).padding(16)
            Divider()
            HStack {
                Button(tr("Check now", "Vérifier")) { store.check() }.disabled(store.running != nil)
                Spacer()
                Button(tr("Dashboard", "Tableau de bord")) { store.perform(.tab(.overview)) }
                Button(tr("Settings", "Réglages")) { store.perform(.tab(.settings)) }
            }.controlSize(.small).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(width: 348)
    }

    @ViewBuilder private func header(_ problems: [Problem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let running = store.running {
                Text(running).font(.title3.weight(.semibold))
                ProgressView().progressViewStyle(.linear)
                Button(tr("See details", "Voir le détail")) { store.perform(.tab(.activity)) }.controlSize(.small)
            } else if let error = store.error {
                Text(tr("Cannot read the last check", "Dernier contrôle illisible")).font(.title3.weight(.semibold))
                Text(tr("Rebuild the menu extra with: mm menubar enable", "Reconstruis l'app avec : mm menubar enable"))
                    .foregroundStyle(.secondary).help(error)
            } else if let first = problems.first, first.serious {
                Text(first.title).font(.title3.weight(.semibold))
                Text(first.detail).foregroundStyle(.secondary)
                if first.id == "Disk" { DiskMeter().padding(.vertical, 4) }
                if let button = first.button, let action = first.action {
                    Button(button) { store.perform(action) }.buttonStyle(.borderedProminent)
                }
            } else if let snapshot = store.snapshot {
                Text(problems.isEmpty ? tr("Everything is fine", "Tout va bien")
                    : problems.count == 1 ? tr("1 thing to look at", "1 point à surveiller")
                    : tr("\(problems.count) things to look at", "\(problems.count) points à surveiller"))
                    .font(.title3.weight(.semibold))
                Text(tr("Checked \(age(since: snapshot.checkedAt))", "Vérifié \(age(since: snapshot.checkedAt))")).foregroundStyle(.secondary)
            } else {
                Text(tr("First check in progress", "Premier contrôle en cours")).font(.title3.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Window

struct Page<Content: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title2.weight(.semibold))
                    if !subtitle.isEmpty { Text(subtitle).foregroundStyle(.secondary) }
                }
                content
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct MainView: View {
    @ObservedObject var store: MmStore

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(MmTab.allCases) { tab in
                    Button { store.tab = tab } label: {
                        Label(tab.title, systemImage: tab.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(store.tab == tab ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.tab == tab ? .isSelected : [])
                }
                Spacer()
                if let running = store.running {
                    HStack { ProgressView().controlSize(.small); Text(running).font(.caption).lineLimit(2) }.padding(8)
                }
            }
            .padding(10).frame(width: 180).background(.quaternary.opacity(0.4))
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 700, minHeight: 440)
    }

    @ViewBuilder private var page: some View {
        switch store.tab {
        case .overview: overview
        case .agents: tools(.agents, store.snapshot?.agents)
        case .cloud: tools(.cloud, store.snapshot?.cloud)
        case .storage: storage
        case .homebrew: homebrew
        case .security: security
        case .settings: SettingsPage(store: store)
        case .activity: ActivityPage(store: store)
        case .guide: GuideView(url: URL(fileURLWithPath: store.root + "/docs/user-guide.html"), language: tr("en", "fr"))
        }
    }

    private var overview: some View {
        let host = store.snapshot.map { "\($0.host.model) · macOS \($0.host.macos) · mm \($0.version)" } ?? ""
        return Page(title: MmTab.overview.title, subtitle: host) {
            ForEach(store.problems) { ProblemRow(store: store, problem: $0) }
            if !store.problems.isEmpty { Divider() }
            checks { !["warn", "error"].contains($0.state) }
            Divider()
            AskField(store: store)
        }
    }

    private func checks(_ include: @escaping (Check) -> Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            ForEach((store.snapshot?.checks ?? []).filter(include), id: \.label) { check in
                GridRow {
                    StateMark(state: check.state)
                    Text(displayName(check.label))
                    Text(localDetail(check)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func localDetail(_ check: Check) -> String {
        let known = ["enabled": "activé", "disabled": "désactivé", "healthy": "en bon état", "normal": "normale", "up to date": "à jour",
                     "unavailable": "indisponible", "not checked yet": "pas encore vérifié",
                     "date needs Full Disk Access": "date lisible avec l'accès complet au disque",
                     "check on · download on · install on": "recherche, téléchargement et installation automatiques",
                     "check on · download on": "recherche et téléchargement automatiques"]
        return tr(check.detail, known[check.detail] ?? localAge(check.detail))
    }

    /// AI agents or cloud CLIs. The tab name is also the mm command.
    private func tools(_ tab: MmTab, _ table: Table<Agent>?) -> some View {
        Page(title: tab == .cloud ? displayName("Cloud CLIs") : tab.title, subtitle: table.map { tr("Checked \(age(since: $0.checkedAt))", "Dernière vérification \(age(since: $0.checkedAt))") }
            ?? tr("Not checked yet", "Pas encore de vérification")) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                ForEach(table?.items ?? []) { agent in
                    GridRow {
                        StateMark(state: agent.state)
                        Text(agent.label)
                        Text(agent.state == "outdated" ? "\(agent.version) → \(agent.latest.isEmpty ? tr("newer", "plus récente") : agent.latest)" : agent.version)
                            .monospacedDigit()
                        Text(["cask": "Homebrew", "formula": "Homebrew", "npm": "npm", "app": agent.package][agent.channel] ?? tr("Own updater", "Autonome"))
                            .foregroundStyle(.secondary)
                        switch agent.state {
                        case "outdated" where !agent.todo.isEmpty: Text(tr("See below", "Voir plus bas"))
                        case "outdated":
                            Button(tr("Update…", "Mettre à jour…")) { store.updateAgent(agent, tab.rawValue) }.controlSize(.small).disabled(store.running != nil)
                        case "ok": Text(tr("Up to date", "À jour")).foregroundStyle(.secondary)
                        case "bundled": Text(tr("Updated with \(agent.package)", "Mis à jour avec \(agent.package)")).foregroundStyle(.secondary)
                        case "unsupported": Text(tr("Discontinued", "Abandonné"))
                        default: Text(tr("Latest version unknown", "Dernière version inconnue")).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            ForEach((table?.items ?? []).filter { !["ok", "bundled"].contains($0.state) && !($0.todo + $0.replacement).isEmpty }) { agent in
                VStack(alignment: .leading, spacing: 4) {
                    Text(explanation(agent))
                    if let page = URL(string: agent.todo), page.scheme == "https" {
                        Link(agent.todo, destination: page)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(agent.todo.isEmpty ? agent.replacement : agent.todo).font(.body.monospaced()).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if !agent.todo.isEmpty {
                                Button(tr("Run…", "Lancer…")) { store.fix(agent, tab.rawValue) }.controlSize(.small).disabled(store.running != nil)
                            }
                        }
                    }
                }
            }
            Button(tr("Check versions", "Vérifier les versions")) {
                store.start(tr("Checking versions", "Vérification des versions"), tab == .cloud ? ["cloud", "versions"] : [tab.rawValue], show: false)
            }.disabled(store.running != nil)
            if tab == .cloud { accounts }
        }
    }

    private func explanation(_ agent: Agent) -> String {
        let installed = ", already installed"
        if agent.todo.hasPrefix("https://") {
            return tr("\(agent.label) installs with an administrator password. Download it, then open the file:",
                      "\(agent.label) s'installe avec un mot de passe administrateur. Télécharge-le, puis ouvre le fichier :")
        }
        if agent.replacement.hasSuffix(installed) {
            let name = agent.replacement.dropLast(installed.count)
            return tr("\(name) replaces \(agent.label) and is already installed. To remove \(agent.label):",
                      "\(name) remplace \(agent.label) et est déjà installé. Pour retirer \(agent.label) :")
        }
        switch agent.state {
        case "unsupported": return tr("To install what replaces \(agent.label):", "Pour installer ce qui remplace \(agent.label) :")
        case "outdated": return tr("\(agent.label) has moved within Homebrew. To update it:", "\(agent.label) a changé de place dans Homebrew. Pour le mettre à jour :")
        default: return tr("Homebrew does not trust the source of \(agent.label), so its updates are hidden. To allow it:",
                           "Homebrew n'approuve pas la source de \(agent.label) et masque donc ses mises à jour. Pour l'autoriser :")
        }
    }

    @ViewBuilder private var accounts: some View {
        Divider()
        HStack {
            Text(tr("Connected accounts", "Comptes connectés")).font(.headline)
            Spacer()
            Button(store.accounts == nil ? tr("Show", "Afficher") : tr("Hide", "Masquer")) {
                if store.accounts == nil { store.showAccounts() } else { store.accounts = nil }
            }.controlSize(.small)
        }
        if let accounts = store.accounts {
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(accounts, id: \.label) { account in
                    GridRow {
                        StateMark(state: account.state)
                        Text(account.label)
                        Text(accountDetail(account.detail)).foregroundStyle(.secondary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        Text(tr("Read from this Mac when you ask. mm does not store these names or give them to an AI.",
                "Lus sur ce Mac à ta demande. mm n'enregistre pas ces noms et ne les transmet à aucune IA."))
            .font(.caption).foregroundStyle(.secondary)
    }

    private func accountDetail(_ detail: String) -> String {
        let words = [("no account found", "aucun compte trouvé"), ("no active profile", "aucun profil actif"), (" configured: ", " configurés : "),
                     ("sign-in expired", "connexion expirée le"), ("signed in to", "connecté à"), ("signed in", "connecté"),
                     ("profile ", "profil "), ("account ", "compte "), ("context ", "contexte "), ("project ", "projet "),
                     ("no subscription", "aucun abonnement"), ("access key from the environment", "clé fournie par l'environnement"),
                     ("token from the environment", "jeton fourni par l'environnement")]
        // Only the first words of each part, which mm wrote. The names after them stay as they are.
        return detail.components(separatedBy: " · ").map { part in
            guard let (english, frenchText) = words.first(where: { part.hasPrefix($0.0) || ($0.0 == " configured: " && part.contains($0.0)) }) else { return part }
            return part.replacingOccurrences(of: english, with: tr(english, frenchText), range: part.range(of: english))
        }.joined(separator: " · ")
    }

    private var storage: some View {
        let folders = store.snapshot?.storage?.items ?? []
        let largest = max(folders.map(\.bytes).max() ?? 1, 1)
        return Page(title: MmTab.storage.title, subtitle: DiskSpace.current.text) {
            DiskMeter()
            ForEach([("agent", tr("AI agents", "Agents IA")), ("dev", tr("Developer tools and caches", "Outils de développement et caches"))], id: \.0) { kind, title in
                let group = folders.filter { $0.kind == kind }
                if !group.isEmpty {
                    Text("\(title) · \(size(group.map(\.bytes).reduce(0, +)))").font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        ForEach(group, id: \.path) { folder in
                            GridRow {
                                Text(displayName(folder.label)).frame(width: 110, alignment: .leading)
                                GeometryReader { area in
                                    RoundedRectangle(cornerRadius: 3).fill(Color.accentColor)
                                        .frame(width: max(2, area.size.width * Double(folder.bytes) / Double(largest)))
                                }.frame(height: 10)
                                Text(size(folder.bytes)).monospacedDigit().gridColumnAlignment(.trailing)
                                Button(tr("Show", "Afficher")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path)]) }
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            }
            HStack {
                Button(folders.isEmpty ? tr("Measure folders", "Mesurer les dossiers") : tr("Measure again", "Mesurer à nouveau")) { store.measureStorage() }
                    .disabled(store.running != nil)
                Button(tr("macOS storage settings", "Réglages de stockage macOS")) { store.perform(.open("x-apple.systempreferences:com.apple.settings.Storage")) }
            }
            Text(tr("mm only measures known folders, and never deletes anything.", "mm ne mesure que des dossiers connus et ne supprime jamais rien."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var homebrew: some View {
        let count = store.snapshot?.packages ?? 0
        return Page(title: "Homebrew", subtitle: count == 0 ? tr("Everything is up to date", "Tout est à jour")
            : tr("\(count) packages to update", "\(count) paquets à mettre à jour")) {
            ForEach([(tr("Formulae", "Formules"), store.snapshot?.homebrew?.formulae ?? []), ("Casks", store.snapshot?.homebrew?.casks ?? [])], id: \.0) { title, names in
                if !names.isEmpty {
                    Text(title).font(.headline)
                    Text(names.joined(separator: "\n")).textSelection(.enabled)
                }
            }
            if count > 0 { Button(tr("Update…", "Mettre à jour…")) { store.upgradePackages() }.disabled(store.running != nil) }
        }
    }

    private var security: some View {
        let names = ["FileVault", "SIP", "Gatekeeper", "macOS updates", "Time Machine"]
        return Page(title: MmTab.security.title, subtitle: tr("mm never changes these settings", "mm ne modifie jamais ces réglages")) {
            checks { names.contains($0.label) || $0.label.hasSuffix(" access") }
            Button(tr("Full report, including AI agent permissions", "Rapport complet, avec les droits des agents IA")) {
                store.start(tr("Security report", "Rapport de sécurité"), ["security"])
            }.disabled(store.running != nil)
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var store: MmStore

    private func toggle(_ title: String, _ help: String, _ value: KeyPath<Settings, Bool>, _ change: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { store.snapshot?.settings[keyPath: value] ?? false }, set: change)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !help.isEmpty { Text(help).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func setting(_ key: String) -> (Bool) -> Void { { store.set(key, $0 ? "true" : "false") } }

    var body: some View {
        let settings = store.snapshot?.settings
        let daily = String(format: "%02d:%02d", settings?.dailyHour ?? 9, settings?.dailyMinute ?? 15)
        let day = weekday(settings?.weeklyDay ?? 0)
        let weekly = "\(day) " + String(format: "%02d:%02d", settings?.weeklyHour ?? 10, settings?.weeklyMinute ?? 0)
        Page(title: MmTab.settings.title, subtitle: "") {
            Picker(tr("Language", "Langue"), selection: Binding(get: { settings?.language ?? "system" }, set: { choice in
                store.snapshot?.settings.language = choice
                store.set("language", choice)
            })) {
                Text(tr("Same as macOS", "Comme macOS")).tag("system")
                Text("English").tag("en")
                Text("Français").tag("fr")
            }.fixedSize()
            Divider()
            Text(tr("Menu bar", "Barre des menus")).font(.headline)
            toggle(tr("Keep mm on the right", "Garder mm à droite"),
                   tr("Next to Control Center. Turn off to place it yourself with ⌘ and drag.", "À côté du Centre de contrôle. Désactive pour le placer toi-même avec ⌘ et glisser."),
                   \.menubarRight, setting("menubar_right"))
            Divider()
            Text(tr("Automation", "Automatisation")).font(.headline)
            Toggle(isOn: Binding(get: { store.cleanup.enabled }, set: { enabled in
                store.cleanup.enabled = enabled
                store.cleanupStatus = ""
                store.checkSnapshots()
            })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Remove local Time Machine snapshots below 100 GB free",
                            "Supprimer les instantanés locaux Time Machine sous 100 Go libres"))
                    Text(tr("While mm is open, including on activation. Local restore points on the startup disk will be lost.",
                            "Tant que mm est ouvert, dès l’activation. Les points de restauration locaux du disque de démarrage seront perdus."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text(store.cleanup.enabled ? store.cleanupStatus : tr("Off", "Désactivé")).font(.caption)
                    if let result = store.cleanup.lastResult {
                        Text(result).font(.caption).textSelection(.enabled)
                    }
                }
            }
            toggle(tr("Daily check, \(daily)", "Contrôle quotidien, \(daily)"), tr("Looks for updates, installs nothing", "Cherche les mises à jour, n'installe rien"),
                   \.dailyEnabled) { store.schedule("daily", $0) }
            toggle(tr("Weekly job, \(weekly)", "Tâche hebdomadaire, \(weekly)"), "", \.weeklyEnabled) { store.schedule("weekly", $0) }
            Group {
                toggle(tr("Update Homebrew packages every week", "Mettre à jour les paquets Homebrew chaque semaine"), "", \.weeklyUpgrade, setting("weekly_upgrade"))
                toggle(tr("Update AI agents every week", "Mettre à jour les agents IA chaque semaine"), tr("Skips agents that are running", "Ignore les agents en cours d'utilisation"),
                       \.weeklyAgents, setting("weekly_agents"))
            }.padding(.leading, 20).disabled(settings?.weeklyEnabled != true)
            toggle(tr("Include apps installed as casks", "Inclure les apps installées en cask"), tr("Applies to every package update", "S'applique à toute mise à jour de paquets"),
                   \.upgradeCasks, setting("upgrade_casks"))
            Divider()
            Text(tr("AI answers", "Réponses IA")).font(.headline)
            Picker(tr("Answered by", "Répond"), selection: Binding(get: { settings?.aiProvider ?? "local" }, set: { store.set("ai_provider", $0) })) {
                Text(tr("This Mac (private)", "Ce Mac (privé)")).tag("local")
                Text("Claude").tag("claude")
                Text("Codex").tag("codex")
            }.fixedSize()
        }
    }
}

struct ActivityPage: View {
    @ObservedObject var store: MmStore

    private var logs: String {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/mm")
        return ["daily.log", "daily.error.log", "weekly.log", "weekly.error.log"].compactMap { name in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), !data.isEmpty else { return nil }
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).suffix(40)
            return "\(name)\n\(lines.joined(separator: "\n"))"
        }.joined(separator: "\n\n")
    }

    var body: some View {
        Page(title: MmTab.activity.title, subtitle: store.running ?? (store.output.isEmpty ? tr("Scheduled runs", "Tâches planifiées") : tr("Last job", "Dernière tâche"))) {
            Text(store.output.isEmpty ? logs : store.output).font(.callout.monospaced()).textSelection(.enabled)
        }
        .defaultScrollAnchor(.bottom)
    }
}

struct GuideView: NSViewRepresentable {
    var url: URL
    var language: String

    /// The page holds both languages and shows the one after the #.
    private var page: URL { URL(string: url.absoluteString + "#" + language) ?? url }

    func makeNSView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.loadFileURL(page, allowingReadAccessTo: url.deletingLastPathComponent())
        return web
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if view.url != page { view.loadFileURL(page, allowingReadAccessTo: url.deletingLastPathComponent()) }
    }
}

// MARK: - `mm-extra --render status.json folder`: screens as PNG, for the docs

func renderScreens(snapshot path: String, into folder: String) -> Int32 {
    let store = MmStore()
    do {
        store.snapshot = try Snapshot.load(URL(fileURLWithPath: path))
    } catch {
        print(error)
        return 2
    }

    func save<V: View>(_ view: V, _ name: String, size: NSSize?) {
        for (suffix, look) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: look)
            window.contentView = host
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name)\(suffix).png"))
        }
    }

    save(PanelView(store: store), "panel", size: nil)
    save(HStack(spacing: 20) {
        Image(nsImage: statusImage(problems: store.problems, running: false))
        Image(nsImage: statusImage(problems: store.problems.filter { !$0.serious }, running: false))
        Image(nsImage: statusImage(problems: [], running: false))
        Image(nsImage: statusImage(problems: [], running: true))
    }.padding(12), "icons", size: nil)
    for tab in MmTab.allCases where tab != .guide && tab != .activity {
        store.tab = tab
        save(MainView(store: store), tab.rawValue, size: NSSize(width: 820, height: 560))
    }
    return 0
}
