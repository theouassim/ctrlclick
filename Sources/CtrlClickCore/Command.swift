import CryptoKit
import Foundation
import UniformTypeIdentifiers

public struct LocalizedText: Codable, Hashable, Sendable {
    public var fr: String
    public var en: String
    public init(fr: String, en: String) { self.fr = fr; self.en = en }
    public var current: String { Lang.isFrench ? fr : en }
}

public enum CommandKind: String, Codable, Sendable { case script, prompt }

/// Le contenu de `command.json`.
public struct Manifest: Codable, Hashable, Sendable {
    public struct Permissions: Codable, Hashable, Sendable {
        public var network: Bool
        public init(network: Bool = false) { self.network = network }
    }

    public var schema: Int
    public var id: String
    public var name: LocalizedText
    public var description: LocalizedText
    public var icon: String
    public var kind: CommandKind
    public var accepts: [String]
    public var permissions: Permissions
    public var dependencies: [String]
    public var author: String
    public var version: String
    /// Absent : une exécution par fichier. `all` : une seule fois avec tous les fichiers, pour les réunir.
    public var input: InputMode?
}

public enum InputMode: String, Codable, Sendable { case all }

public enum CommandCategory: String, CaseIterable, Sendable { case video, images, text, files }

public struct Command: Identifiable, Hashable, Sendable {
    public var manifest: Manifest
    /// `run.sh` pour un script, `prompt.md` pour un texte.
    public var body: String

    public init(manifest: Manifest, body: String) { self.manifest = manifest; self.body = body }

    public var id: String { manifest.id }
    public var name: String { manifest.name.current }
    public var summary: String { manifest.description.current }
    public var bodyFileName: String { Self.bodyFileName(for: manifest.kind) }

    static func bodyFileName(for kind: CommandKind) -> String { kind == .script ? "run.sh" : "prompt.md" }

    /// Empreinte de tout ce qui change le comportement. L'accord de l'utilisateur porte sur elle :
    /// si le script, les types ou les permissions changent, l'accord tombe.
    public var fingerprint: String {
        let parts = [manifest.id, manifest.kind.rawValue, manifest.accepts.sorted().joined(separator: ","),
                     String(manifest.permissions.network), manifest.dependencies.sorted().joined(separator: ","), body]
            + (manifest.input.map { [$0.rawValue] } ?? [])
        return sha256(Data(parts.joined(separator: "\u{0}").utf8))
    }

    public var takesAllFiles: Bool { manifest.input == .all }
    public var acceptedTypes: [UTType] { manifest.accepts.compactMap { UTType($0) } }

    public func accepts(_ url: URL) -> Bool {
        guard let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension) else { return false }
        return acceptedTypes.contains { type.conforms(to: $0) }
    }

    public var category: CommandCategory {
        if manifest.kind == .prompt { return .text }
        if acceptedTypes.contains(where: { $0.conforms(to: .audiovisualContent) }) { return .video }
        if acceptedTypes.contains(where: { $0.conforms(to: .image) }) { return .images }
        return .files
    }

    public var acceptsLabel: String {
        switch category {
        case .video: tr("Vidéos", "Videos")
        case .images: tr("Images", "Images")
        case .text: tr("Texte sélectionné", "Selected text")
        case .files: tr("Fichiers", "Files")
        }
    }

    public var permissionsLabel: String {
        switch category {
        case .text:
            return tr("Lit le texte sélectionné et l'envoie à ton fournisseur d'IA.",
                      "Reads the selected text and sends it to your AI provider.")
        case .video:
            return tr("Lit tes vidéos. Crée un nouveau fichier. Pas d'accès à Internet.",
                      "Reads your videos. Creates a new file. No internet access.")
        case .images:
            return tr("Lit tes images. Crée un nouveau fichier. Pas d'accès à Internet.",
                      "Reads your images. Creates a new file. No internet access.")
        case .files:
            return tr("Lit les fichiers choisis. Crée un nouveau fichier. Pas d'accès à Internet.",
                      "Reads the files you pick. Creates a new file. No internet access.")
        }
    }

    // MARK: Lecture et écriture

    public static func load(from directory: URL) throws -> Command {
        let data = try Data(contentsOf: directory.appending(path: "command.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let body = try String(contentsOf: directory.appending(path: bodyFileName(for: manifest.kind)), encoding: .utf8)
        let command = Command(manifest: manifest, body: body)
        try Validator.validate(command)
        return command
    }

    public func write(to directory: URL) throws {
        try Validator.validate(self)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(to: directory.appending(path: "command.json"), options: .atomic)
        try Data(body.utf8).write(to: directory.appending(path: bodyFileName), options: .atomic)
    }
}

func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
