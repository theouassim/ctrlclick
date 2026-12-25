import Foundation

public enum SharingError: LocalizedError, Equatable {
    case unreadable, tooBig, hidden, details, author, exists(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable: tr("Ce fichier n'est pas une commande ctrlclick.", "This file isn't a ctrlclick command.")
        case .tooBig: tr("Ce fichier est trop gros pour être une commande.", "This file is too big to be a command.")
        case .hidden: tr("Cette commande contient des caractères invisibles, qui peuvent cacher du code.", "This command contains invisible characters, which can hide code.")
        case .details: tr("La description, l'auteur ou la version de cette commande n'est pas valide.", "This command's description, author or version is not valid.")
        case .author: tr("Indique un nom d'auteur, 40 caractères au plus.", "Enter an author name, 40 characters at most.")
        case .exists(let name): tr("Un dossier « \(name) » existe déjà ici.", "A folder named “\(name)” already exists here.")
        }
    }
}

/// Partager une commande : un seul fichier lisible, sans clé, sans contexte personnel et sans accord.
public enum Sharing {
    public static let fileExtension = "ctrlclick"
    static let maximumSize = 256 * 1024

    private struct Envelope: Codable { var command: Manifest; var body: String }

    // MARK: Envoyer

    public static func signed(_ command: Command, author: String) throws -> Command {
        let author = author.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidAuthor(author) else { throw SharingError.author }
        var copy = command
        copy.manifest.author = author
        try check(copy)
        return copy
    }

    public static func fileName(for command: Command) -> String { "\(command.name).\(fileExtension)" }

    public static func data(for command: Command) throws -> Data {
        try check(command)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Envelope(command: command.manifest, body: command.body))
        guard data.count <= maximumSize else { throw SharingError.tooBig }
        return data
    }

    /// Prépare le dossier attendu dans `library/`. N'écrase jamais un dossier existant.
    public static func writeContribution(_ command: Command, in directory: URL) throws -> URL {
        try check(command)
        let folder = directory.appending(path: command.id)
        guard !FileManager.default.fileExists(atPath: folder.path) else { throw SharingError.exists(command.id) }
        try command.write(to: folder)
        return folder
    }

    /// Ce qui ressemble à une information personnelle, à relire avant d'envoyer.
    public static func personalDetails(in command: Command, user: String = NSUserName(), home: String = NSHomeDirectory()) -> [String] {
        let m = command.manifest
        let text = [m.name.fr, m.name.en, m.description.fr, m.description.en, command.body].joined(separator: "\n")
        let patterns = [NSRegularExpression.escapedPattern(for: home) + #"[^\s"']*"#, #"/Users/[^\s"'/$]+[^\s"']*"#,
                        #"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#, #"\b(sk|pk|ghp|gho|github_pat|xox[a-z]|AKIA)[-_A-Za-z0-9]{12,}"#]
            + (user.count > 2 ? [#"(?i)(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: user) + #"(?![\p{L}\p{N}])"#] : [])
        var found: [String] = []
        for pattern in patterns {
            var rest = text.startIndex..<text.endIndex
            while let range = text.range(of: pattern, options: .regularExpression, range: rest), !range.isEmpty {
                let match = String(text[range])
                if !found.contains(where: { $0.contains(match) }) { found.append(match) }
                rest = range.upperBound..<text.endIndex
            }
        }
        return found
    }

    // MARK: Recevoir

    public static func read(_ url: URL) throws -> Command {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw SharingError.unreadable }
        defer { try? handle.close() }
        // On borne la lecture elle-même : la taille annoncée d'un fichier ne prouve rien.
        guard let data = try? handle.read(upToCount: maximumSize + 1) else { throw SharingError.unreadable }
        guard data.count <= maximumSize else { throw SharingError.tooBig }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { throw SharingError.unreadable }
        let command = Command(manifest: envelope.command, body: envelope.body)
        try check(command)
        return command
    }

    /// Une commande reçue ne remplace jamais une commande existante : si l'identifiant est pris, elle en change.
    public static func renamed(_ command: Command, existing: [Command]) -> Command {
        if existing.contains(where: { $0.id == command.id && $0.fingerprint == command.fingerprint }) { return command }
        var copy = command
        copy.manifest.id = freeID(command.id, taken: Set(existing.map(\.id)))
        return copy
    }

    static func freeID(_ base: String, taken: Set<String>) -> String {
        guard taken.contains(base) else { return base }
        let short = String(base.prefix(56))
        return (2...).lazy.map { "\(short)-\($0)" }.first { !taken.contains($0) }!
    }

    // MARK: Contrôle

    /// Plus strict que `Validator.validate` : la commande vient de quelqu'un d'autre, ou part chez quelqu'un d'autre.
    public static func check(_ command: Command) throws {
        try Validator.validate(command)
        let m = command.manifest
        for text in [m.description.fr, m.description.en] {
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty, text.count <= 200, !hasHidden(text) else { throw SharingError.details }
        }
        guard isValidAuthor(m.author), m.version.range(of: #"^[0-9]{1,4}(\.[0-9]{1,4}){0,2}$"#, options: .regularExpression) != nil
        else { throw SharingError.details }
        guard !hasHidden(command.body, allowed: "\n\t") else { throw SharingError.hidden }
    }

    private static func isValidAuthor(_ author: String) -> Bool {
        !author.trimmingCharacters(in: .whitespaces).isEmpty && author.count <= 40 && !hasHidden(author)
    }

    /// Caractères de contrôle et de mise en forme invisibles : ils peuvent montrer un code différent de celui qui s'exécute.
    private static func hasHidden(_ text: String, allowed: String = "") -> Bool {
        text.unicodeScalars.contains {
            switch $0.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: !allowed.unicodeScalars.contains($0)
            default: false
            }
        }
    }
}
