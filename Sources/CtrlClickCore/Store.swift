import Foundation

/// Les commandes de l'utilisateur et ses accords, sur le disque.
public final class Store {
    struct State: Codable {
        /// Commande vers empreinte approuvée. Absente : la commande est inactive.
        var approved: [String: String] = [:]
        var order: [String] = []
        var seeded = false
        var executable: String?
    }

    public static let starterIDs = ["video-framer", "mov-mp4", "miniature", "images-webp", "reprompt"]

    public let root: URL
    public let library: Library
    public let actions: QuickActions
    private var state: State

    public init(root: URL = AppInfo.supportDirectory, library: Library = Library(), actions: QuickActions = QuickActions()) {
        self.root = root
        self.library = library
        self.actions = actions
        let data = try? Data(contentsOf: root.appending(path: "state.json"))
        state = data.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private var commandsDirectory: URL { root.appending(path: "commands") }
    private func folder(_ id: String) -> URL { commandsDirectory.appending(path: id) }

    /// Au premier lancement, ajoute les cinq commandes de départ, toutes inactives.
    public func prepare() throws {
        JobDirectory.removeStale()
        if !state.seeded {
            for command in library.commands().filter({ Self.starterIDs.contains($0.id) }) where self.command(id: command.id) == nil {
                try command.write(to: folder(command.id))
            }
            state.order = Self.starterIDs
            state.seeded = true
            try save()
        }
        // L'app a été déplacée : les actions rapides doivent viser le nouvel emplacement.
        if state.executable != actions.executable.path {
            for command in commands() where isActive(command) { try actions.install(command) }
            state.executable = actions.executable.path
            try save()
        }
    }

    public func command(id: String) -> Command? {
        guard Validator.isValidID(id), let command = try? Command.load(from: folder(id)), command.id == id else { return nil }
        return command
    }

    public func commands() -> [Command] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: commandsDirectory.path)) ?? []
        return ids.compactMap(command(id:)).sorted {
            let a = state.order.firstIndex(of: $0.id) ?? .max, b = state.order.firstIndex(of: $1.id) ?? .max
            return a == b ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : a < b
        }
    }

    public func isActive(_ command: Command) -> Bool { state.approved[command.id] == command.fingerprint }

    /// Identique à la version relue de la bibliothèque : l'interrupteur suffit. Sinon, il faut un essai réussi.
    public func isTrusted(_ command: Command) -> Bool {
        library.commands().contains { $0.id == command.id && $0.fingerprint == command.fingerprint }
    }

    /// Enregistre une commande. Si son comportement change, elle redevient inactive.
    public func save(_ command: Command) throws {
        let wasActive = self.command(id: command.id).map(isActive) ?? false
        try command.write(to: folder(command.id))
        if !state.order.contains(command.id) { state.order.insert(command.id, at: 0) }
        if wasActive && !isActive(command) { try deactivate(command) }
        try save()
    }

    public func activate(_ command: Command) throws {
        try actions.install(command)
        state.approved[command.id] = command.fingerprint
        try save()
    }

    public func deactivate(_ command: Command) throws {
        try actions.remove(id: command.id)
        state.approved[command.id] = nil
        try save()
    }

    /// Place la commande dans la corbeille du Mac, jamais de suppression définitive.
    public func delete(_ command: Command) throws {
        try deactivate(command)
        try FileManager.default.trashItem(at: folder(command.id), resultingItemURL: nil)
        state.order.removeAll { $0 == command.id }
        try save()
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: root.appending(path: "state.json"), options: .atomic)
    }
}
