import Foundation

public enum Provider: String, Codable, CaseIterable, Identifiable, Sendable {
    case anthropic, openai, ollama
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openai: tr("Compatible OpenAI", "OpenAI compatible")
        case .ollama: tr("Ollama (sur ce Mac)", "Ollama (on this Mac)")
        }
    }
    public var needsKey: Bool { self != .ollama }
}

/// Raccourci clavier global : code de touche et modificateurs Carbon.
public struct Shortcut: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var label: String
    public init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.label = label
    }
}

/// Créer une commande envoie une phrase. Une commande de texte envoie la sélection à chaque usage : deux accords.
public enum AIUse: String, Sendable { case creation, text }

/// Réglages enregistrés dans `settings.json`. Aucune clé ici : elles vont dans le trousseau.
public struct Preferences: Codable, Equatable, Sendable {
    public var provider: Provider = .anthropic
    public var models: [String: String] = [:]
    public var openAIBaseURL = "https://api.openai.com/v1"
    public var dictationLocale: String?
    public var shortcut: Shortcut?
    /// Nom affiché sur les commandes partagées.
    public var authorName: String?
    /// Envois acceptés par l'utilisateur, par usage et par serveur.
    public var consents: Set<String> = []

    public init() {}

    static var fileURL: URL { AppInfo.supportDirectory.appending(path: "settings.json") }
    public static func load() -> Preferences {
        (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }
    public func save() throws {
        try FileManager.default.createDirectory(at: AppInfo.supportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.fileURL, options: .atomic)
    }

    public var baseURL: URL? {
        switch provider {
        case .anthropic: return URL(string: "https://api.anthropic.com/v1")
        case .ollama: return URL(string: "http://localhost:11434/api")
        case .openai:
            guard let url = URL(string: openAIBaseURL.trimmingCharacters(in: .whitespaces)), let host = url.host() else { return nil }
            // Une clé ne part jamais en clair, sauf vers ce Mac.
            let isLocal = ["localhost", "127.0.0.1", "::1"].contains(host)
            return url.scheme == "https" || (url.scheme == "http" && isLocal) ? url : nil
        }
    }
    /// Là où part le texte, par exemple « api.anthropic.com ».
    public var host: String { baseURL?.host() ?? "" }
    /// Compte du trousseau. Il contient l'hôte : changer d'adresse n'envoie jamais l'ancienne clé ailleurs.
    public var keyAccount: String { "\(provider.rawValue)@\(host)" }
    private var modelSlot: String { keyAccount }
    public var model: String? {
        get { models[modelSlot] }
        set { models[modelSlot] = newValue }
    }

    /// Là où le texte est vraiment traité : un modèle « cloud » d'Ollama passe par ses serveurs, pas par ce Mac.
    public var destination: String { provider == .ollama && usesOllamaCloud ? "ollama.com" : host }
    private var usesOllamaCloud: Bool { (model ?? "").hasSuffix("cloud") }
    /// Vrai si rien ne quitte ce Mac.
    public var staysOnThisMac: Bool {
        ["localhost", "127.0.0.1", "::1"].contains(destination)
    }
    /// Fournisseur, clé et modèle sont en place.
    public var isReady: Bool {
        guard let baseURL, model != nil else { return false }
        return !provider.needsKey || baseURL.scheme == "http" || Keychain.contains(keyAccount)
    }
    public func hasConsent(for use: AIUse) -> Bool { staysOnThisMac || consents.contains(consentID(use)) }
    public mutating func grantConsent(for use: AIUse) { consents.insert(consentID(use)) }
    private func consentID(_ use: AIUse) -> String { "\(use.rawValue)@\(destination)" }
}

/// `moi.md` : contexte personnel, utilisé seulement par les commandes de texte.
public enum AboutMe {
    static var fileURL: URL { AppInfo.supportDirectory.appending(path: "moi.md") }
    public static func load() -> String { (try? String(contentsOf: fileURL, encoding: .utf8)) ?? "" }
    public static func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: AppInfo.supportDirectory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: fileURL, options: .atomic)
    }
}
