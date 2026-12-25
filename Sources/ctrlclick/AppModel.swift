import AppKit
import CtrlClickCore
import Observation

@MainActor @Observable
final class AppModel {
    enum Tab: Hashable { case commands, library }
    enum Route: Hashable { case editor(String) }

    static let shared = AppModel()
    @ObservationIgnored var showWindow: () -> Void = {}

    var tab: Tab = .commands
    var path: [Route] = []
    var commands: [Command] = []
    var activeIDs: Set<String> = []
    var libraryCommands: [Command] = []
    var expandedID: String?
    var errorMessage: String?
    enum Sheet: Identifiable {
        case received(Command), share(Command)
        var id: String { switch self { case .received(let c): "reçue-\(c.id)"; case .share(let c): "partage-\(c.id)" } }
    }
    var sheet: Sheet?
    var picksImport = false
    /// Montre l'invitation à connecter une IA.
    var showsNoAI = false
    var consentRequest: ConsentRequest?
    struct ConsentRequest { let use: AIUse; let action: () -> Void }

    var preferences = Preferences.load() {
        didSet {
            guard preferences != oldValue else { return }
            do { try preferences.save() } catch { errorMessage = error.localizedDescription }
            refreshAI()
            if preferences.shortcut != oldValue.shortcut { textShortcut.register(preferences.shortcut) }
        }
    }
    private(set) var isAIReady = false

    @ObservationIgnored private let store = Store()
    @ObservationIgnored private lazy var textShortcut = TextShortcut(model: self)

    init() {
        perform { try store.prepare() }
        libraryCommands = store.library.commands()
        refreshAI()
        if let shortcut = preferences.shortcut { textShortcut.register(shortcut) }
        reload()
    }

    func reload() {
        commands = store.commands()
        activeIDs = Set(commands.filter(store.isActive).map(\.id))
    }

    func command(_ id: String) -> Command? { commands.first { $0.id == id } }
    func isActive(_ command: Command) -> Bool { activeIDs.contains(command.id) }
    func isInstalled(_ command: Command) -> Bool { commands.contains { $0.id == command.id } }

    /// Les commandes de texte appellent une IA à chaque usage : il faut d'abord un fournisseur.
    func needsAI(_ command: Command) -> Bool { command.manifest.kind == .prompt && !isAIReady }
    func refreshAI() { isAIReady = preferences.isReady }

    /// Lance `action` si une IA est prête et que l'utilisateur a accepté ce qui part chez elle.
    func withAI(_ use: AIUse, _ action: @escaping () -> Void) {
        guard isAIReady else { showsNoAI = true; return }
        guard preferences.hasConsent(for: use) else { consentRequest = ConsentRequest(use: use, action: action); return }
        action()
    }

    func grantConsent(_ request: ConsentRequest) {
        preferences.grantConsent(for: request.use)
        request.action()
    }

    var consentMessage: String {
        let host = preferences.destination
        if consentRequest?.use == .creation {
            return tr("Ta phrase part chez \(host), avec le code de la commande si tu la corriges. Tes fichiers restent sur ce Mac.",
                      "Your request goes to \(host), along with the command's code when you change it. Your files stay on this Mac.")
        }
        return tr("À chaque usage, le texte sélectionné et ton contexte personnel partent chez \(host).",
                  "Each time, the selected text and your personal context go to \(host).")
    }

    var takenIDs: Set<String> { Set((commands + libraryCommands).map(\.id)) }
    var activeTextCommands: [Command] { commands.filter { $0.manifest.kind == .prompt && isActive($0) } }

    /// L'interrupteur. Une commande modifiée passe d'abord par l'essai.
    func setActive(_ command: Command, _ on: Bool) {
        let lacksConsent = command.manifest.kind == .prompt && !preferences.hasConsent(for: .text)
        if on && lacksConsent { withAI(.text) { self.setActive(command, true) }; return }
        if on && !store.isTrusted(command) { path = [.editor(command.id)]; return }
        if on { activate(command) } else { perform { try store.deactivate(command) } }
        refreshServices()
    }

    func activate(_ command: Command) {
        perform { try store.activate(command) }
        refreshServices()
    }

    func save(_ command: Command) { perform { try store.save(command) }; refreshServices() }
    func add(_ command: Command) { perform { try store.save(command) } }

    /// Un fichier `.ctrlclick` ouvert : on le montre, rien n'est encore ajouté.
    func open(_ url: URL) {
        do {
            sheet = .received(Sharing.renamed(try Sharing.read(url), existing: commands + libraryCommands))
        } catch { errorMessage = error.localizedDescription }
    }
    func addReceived(_ command: Command) {
        add(command)
        guard self.command(command.id) != nil else { return }
        tab = .commands
        path = [.editor(command.id)]
    }

    func delete(_ command: Command) { perform { try store.delete(command) }; refreshServices() }

    private func refreshServices() { NSUpdateDynamicServices() }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { errorMessage = error.localizedDescription }
        reload()
    }
}
