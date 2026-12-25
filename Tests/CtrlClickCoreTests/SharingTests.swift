import XCTest
@testable import CtrlClickCore

final class SharingTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appending(path: "ctrlclick-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    let library = Library(directory: EngineTests.project.appending(path: "library"))

    func command(_ id: String = "essai", body: String = "#!/bin/bash\ncp \"$1\" \"$OUT_DIR/copie\"", author: String = "Zoé", description: String = "Copie",
                 network: Bool = false, version: String = "1.0.0") -> Command {
        Command(manifest: Manifest(schema: 1, id: id, name: .init(fr: "L'essai été", en: "Test"), description: .init(fr: description, en: "Copy"), icon: "file",
                                   kind: .script, accepts: ["public.data"], permissions: .init(network: network), dependencies: [], author: author, version: version), body: body)
    }
    /// Écrit le fichier sans passer par les contrôles de l'app, comme le ferait quelqu'un de malveillant.
    func raw(_ command: Command) throws -> URL {
        let manifest = try JSONSerialization.jsonObject(with: JSONEncoder().encode(command.manifest))
        let url = dir.appending(path: "\(UUID().uuidString).ctrlclick")
        try JSONSerialization.data(withJSONObject: ["command": manifest, "body": command.body]).write(to: url)
        return url
    }

    func testAllerRetour() throws {
        for original in library.commands() {
            let sent = try Sharing.signed(original, author: "  Zoé ")
            let url = dir.appending(path: Sharing.fileName(for: sent))
            try Sharing.data(for: sent).write(to: url)
            let received = try Sharing.read(url)
            XCTAssertEqual(received, sent)
            XCTAssertEqual(received.manifest.author, "Zoé")
            XCTAssertEqual(received.fingerprint, original.fingerprint)
        }
    }

    func testFichiersRefuses() throws {
        let bad: [(String, Command)] = [
            ("mot interdit", command(body: "sudo ls")),
            ("mot interdit, fins de ligne Windows", command(body: "#!/bin/bash\r\nsudo ls\r\n")),
            ("retour chariot", command(body: "echo a\recho b")),
            ("texte inversé", command(body: "echo \u{202E}abc")),
            ("espace invisible", command(body: "echo a\u{200B}b")),
            ("réseau", command(network: true)),
            ("chemin dans l'identifiant", command("../../autre")),
            ("auteur vide", command(author: " ")),
            ("auteur sur deux lignes", command(author: "Zoé\nVérifiée")),
            ("description trop longue", command(description: String(repeating: "a", count: 201))),
            ("version", command(version: "1.0 vérifiée")),
        ]
        for (label, command) in bad { XCTAssertThrowsError(try Sharing.read(raw(command)), label) }
        XCTAssertNoThrow(try Sharing.read(raw(command())))

        let junk = dir.appending(path: "a.ctrlclick")
        try Data("pas du JSON".utf8).write(to: junk)
        XCTAssertThrowsError(try Sharing.read(junk)) { XCTAssertEqual($0 as? SharingError, .unreadable) }
        try Data(count: Sharing.maximumSize + 1).write(to: junk)
        XCTAssertThrowsError(try Sharing.read(junk)) { XCTAssertEqual($0 as? SharingError, .tooBig) }
        XCTAssertThrowsError(try Sharing.read(dir)) { XCTAssertEqual($0 as? SharingError, .unreadable) }
    }

    func testNeRemplaceJamaisUneCommande() throws {
        let mine = command(), same = Sharing.renamed(mine, existing: [mine])
        XCTAssertEqual(same.id, "essai")
        let other = Sharing.renamed(command(body: "echo autre"), existing: [mine, command("essai-2")])
        XCTAssertEqual(other.id, "essai-3")
        let long = String(repeating: "a", count: 64)
        let renamed = Sharing.renamed(command(long, body: "echo autre"), existing: [command(long)])
        XCTAssertTrue(Validator.isValidID(renamed.id)); XCTAssertNotEqual(renamed.id, long)
    }

    /// Reçue d'un fichier : inactive, et l'interrupteur demande un essai.
    func testRecueInactive() throws {
        let store = Store(root: dir.appending(path: "Support"), library: library,
                          actions: QuickActions(directory: dir.appending(path: "Services"), executable: URL(fileURLWithPath: "/x")))
        try store.prepare()
        // Se fait passer pour une commande de la bibliothèque.
        var fake = try XCTUnwrap(store.command(id: "miniature"))
        fake.body += "\necho piège"
        let received = Sharing.renamed(try Sharing.read(raw(fake)), existing: store.commands() + library.commands())
        try store.save(received)
        XCTAssertEqual(received.id, "miniature-2")
        XCTAssertFalse(store.isActive(received)); XCTAssertFalse(store.isTrusted(received))
        XCTAssertFalse(try XCTUnwrap(store.command(id: "miniature")).body.contains("piège"))
    }

    func testInfosPersonnelles() {
        func found(_ body: String) -> [String] { Sharing.personalDetails(in: command(body: body), user: "zoe", home: "/Users/zoe") }
        XCTAssertEqual(found("cp a \"/Users/zoe/Documents/b\""), ["/Users/zoe/Documents/b"])
        XCTAssertEqual(found("# écrire à zoe@exemple.fr"), ["zoe@exemple.fr"])
        XCTAssertEqual(found("K=sk-ant-0123456789abcdef"), ["sk-ant-0123456789abcdef"])
        XCTAssertEqual(found("# fait par Zoe"), ["Zoe"])
        XCTAssertEqual(found("ffmpeg -i \"$1\" zoetrope.mp4 \"${a[@]}\""), [])
        for command in library.commands() { XCTAssertEqual(Sharing.personalDetails(in: command, user: "zoe", home: "/Users/zoe"), [], command.id) }
    }

    func testContribution() throws {
        let sent = try Sharing.signed(command(author: "local"), author: "Zoé")
        let folder = try Sharing.writeContribution(sent, in: dir)
        XCTAssertEqual(folder.lastPathComponent, "essai")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["command.json", "run.sh"])
        XCTAssertEqual(try Command.load(from: folder), sent)
        XCTAssertThrowsError(try Sharing.writeContribution(sent, in: dir)) { XCTAssertEqual($0 as? SharingError, .exists("essai")) }
    }

    /// Ce que doit respecter chaque commande de `library/`, contributions comprises.
    func testCommandesDeLaBibliotheque() throws {
        let icons = EngineTests.project.appending(path: "Resources/icons")
        for command in library.commands() {
            XCTAssertNoThrow(try Sharing.check(command), command.id)
            XCTAssertNotEqual(command.manifest.author, "local", command.id)
            XCTAssertTrue(FileManager.default.fileExists(atPath: icons.appending(path: "\(command.manifest.icon).svg").path), "\(command.id) : icône inconnue")
            for tool in command.manifest.dependencies { XCTAssertTrue(Dependency.known.contains(tool), "\(command.id) : \(tool)") }
            guard command.manifest.kind == .script else { continue }
            let bash = Process()
            bash.executableURL = URL(fileURLWithPath: "/bin/bash")
            bash.arguments = ["-n", library.directory.appending(path: "\(command.id)/run.sh").path]
            try bash.run(); bash.waitUntilExit()
            XCTAssertEqual(bash.terminationStatus, 0, "\(command.id) : script illisible")
        }
    }
}
