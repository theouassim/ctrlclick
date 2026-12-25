import Foundation

/// Bibliothèque livrée avec l'app. `index.json` contient l'empreinte de chaque fichier.
public struct Library {
    struct Index: Codable {
        struct Entry: Codable { var id: String; var files: [String: String] }
        var schema: Int
        var commands: [Entry]
    }

    public let directory: URL
    public init(directory: URL = AppInfo.libraryDirectory) { self.directory = directory }

    /// Seules les commandes dont les fichiers correspondent à l'index sont proposées.
    public func commands() -> [Command] {
        guard let data = try? Data(contentsOf: directory.appending(path: "index.json")),
              let index = try? JSONDecoder().decode(Index.self, from: data), index.schema == 1 else { return [] }
        return index.commands.compactMap { entry in
            guard Validator.isValidID(entry.id) else { return nil }
            let folder = directory.appending(path: entry.id)
            for (name, expected) in entry.files {
                guard !name.contains("/"), let content = try? Data(contentsOf: folder.appending(path: name)),
                      sha256(content) == expected else { return nil }
            }
            guard let command = try? Command.load(from: folder), command.id == entry.id,
                  entry.files["command.json"] != nil, entry.files[command.bodyFileName] != nil else { return nil }
            return command
        }
    }

    /// Régénère `index.json`. Lancé par `scripts/build-app.sh` et par les contributeurs.
    public func writeIndex() throws {
        let folders = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let entries = try folders.map { folder -> Index.Entry in
            let command = try Command.load(from: folder)
            guard command.id == folder.lastPathComponent else { throw ValidationError.identifier }
            var files: [String: String] = [:]
            for name in ["command.json", command.bodyFileName] {
                files[name] = sha256(try Data(contentsOf: folder.appending(path: name)))
            }
            return Index.Entry(id: command.id, files: files)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Index(schema: 1, commands: entries)).write(to: directory.appending(path: "index.json"), options: .atomic)
    }
}
