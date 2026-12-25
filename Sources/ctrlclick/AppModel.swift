import AppKit
import CtrlClickCore
import Observation

@MainActor @Observable
final class AppModel {
    enum Tab: Hashable { case commands, library }
    enum Route: Hashable { case editor(String) }

    var tab: Tab = .commands
    var path: [Route] = []
    var commands: [Command] = []
    var activeIDs: Set<String> = []
    var libraryCommands: [Command] = []
    var expandedID: String?
    var errorMessage: String?

    @ObservationIgnored private let store = Store()

    init() {
        perform { try store.prepare() }
        libraryCommands = store.library.commands()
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
    func needsAI(_ command: Command) -> Bool { command.manifest.kind == .prompt }

    /// L'interrupteur. Une commande modifiée passe d'abord par l'essai.
    func setActive(_ command: Command, _ on: Bool) {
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
    func delete(_ command: Command) { perform { try store.delete(command) }; refreshServices() }

    private func refreshServices() { NSUpdateDynamicServices() }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { errorMessage = error.localizedDescription }
        reload()
    }
}
