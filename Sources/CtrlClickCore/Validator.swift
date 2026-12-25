import Foundation
import UniformTypeIdentifiers

public enum ValidationError: LocalizedError, Equatable {
    case schema, identifier, name, types, network, empty
    case forbidden(String)

    public var errorDescription: String? {
        switch self {
        case .schema: tr("Cette commande demande une version plus récente de l'app.", "This command needs a newer version of the app.")
        case .identifier: tr("L'identifiant de la commande n'est pas valide.", "The command identifier is not valid.")
        case .name: tr("Le nom de la commande n'est pas valide.", "The command name is not valid.")
        case .types: tr("La commande ne dit pas quels fichiers elle accepte.", "The command doesn't say which files it accepts.")
        case .network: tr("Les commandes sur fichiers n'ont pas accès à Internet.", "File commands can't use the internet.")
        case .empty: tr("La commande est vide.", "The command is empty.")
        case .forbidden(let what): tr("Le code utilise « \(what) », ce qui est interdit.", "The code uses “\(what)”, which is not allowed.")
        }
    }
}

/// Premier filtre, avant l'exécution. La vraie protection est l'isolation, dans `Sandbox`.
public enum Validator {
    static let forbidden = ["sudo", "osascript", "launchctl", "security", "crontab", "curl", "wget", "ssh", "eval"]

    public static func isValidID(_ id: String) -> Bool {
        id.range(of: "^[a-z0-9][a-z0-9-]{0,63}$", options: .regularExpression) != nil
    }

    public static func validate(_ command: Command) throws {
        let m = command.manifest
        guard m.schema == 1 else { throw ValidationError.schema }
        guard isValidID(m.id), isValidID(m.icon) else { throw ValidationError.identifier }
        for name in [m.name.fr, m.name.en] {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty, name.count <= 60, !name.hasPrefix("."),
                  name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil
            else { throw ValidationError.name }
        }
        guard !command.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ValidationError.empty }
        // Ces noms sont affichés dans une ligne « brew install » à copier : aucun caractère spécial.
        guard m.dependencies.allSatisfy({ $0.range(of: "^[a-z0-9][a-z0-9+._-]{0,40}$", options: .regularExpression) != nil }) else { throw ValidationError.identifier }
        guard m.kind == .script else { return }
        guard !m.accepts.isEmpty, command.acceptedTypes.count == m.accepts.count else { throw ValidationError.types }
        guard !m.permissions.network else { throw ValidationError.network }
        // `isNewline` et pas "\n" : Swift voit "\r\n" comme un seul caractère, et tout le script passerait pour un commentaire.
        for line in command.body.split(whereSeparator: \.isNewline) {
            let code = line.trimmingCharacters(in: .whitespaces)
            if code.hasPrefix("#") { continue }
            for word in forbidden
            where code.range(of: "(^|[^A-Za-z0-9_.-])\(word)($|[^A-Za-z0-9_.-])", options: .regularExpression) != nil {
                throw ValidationError.forbidden(word)
            }
        }
    }
}
