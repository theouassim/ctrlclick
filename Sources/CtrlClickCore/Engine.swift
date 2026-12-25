import Darwin
import Foundation
import ImageIO

public enum EngineError: LocalizedError {
    case notApproved, notAScript, cancelled, timeout
    case unsupportedFile(String)
    case missingTools([Dependency])
    case failed(String)
    case unsafeOutput(String)
    case system(String)

    public var errorDescription: String? {
        switch self {
        case .notApproved: tr("Cette commande a changé depuis ton accord. Ouvre l'app pour la vérifier.", "This command changed since you approved it. Open the app to review it.")
        case .notAScript: tr("Cette commande travaille sur du texte.", "This command works on text.")
        case .cancelled: tr("Arrêtée. Rien n'a été créé.", "Stopped. Nothing was created.")
        case .timeout: tr("La commande a pris trop de temps et a été arrêtée.", "The command took too long and was stopped.")
        case .unsupportedFile(let name): tr("« \(name) » n'est pas un type accepté par cette commande.", "“\(name)” isn't a type this command accepts.")
        case .missingTools(let tools): tr("Il manque \(tools.map(\.package).joined(separator: ", ")) sur ce Mac.", "\(tools.map(\.package).joined(separator: ", ")) is missing on this Mac.")
        case .failed: tr("Ce fichier n'a pas pu être traité. Il est peut-être abîmé.", "This file couldn't be processed. It may be damaged.")
        case .unsafeOutput(let name): tr("Résultat refusé : « \(name) » n'est pas un fichier ordinaire.", "Result refused: “\(name)” is not a regular file.")
        case .system(let text): text
        }
    }
}

extension EngineError {
    /// Message technique de l'outil, montré seulement dans l'écran d'essai.
    public var technicalDetail: String? {
        if case .failed(let log) = self, !log.isEmpty { return log }
        return nil
    }
}

public struct JobResult: Sendable {
    public let input: URL
    public let outputs: [URL]
    /// Message court écrit par le script, par exemple « déjà assez légère ».
    public let note: String?
}

/// Exécute une commande sur une copie du fichier, dans un espace isolé.
public final class Job: @unchecked Sendable {
    private let lock = NSLock()
    private var pid: pid_t = 0
    private var isCancelled = false

    public init() {}

    public func cancel() {
        lock.lock(); defer { lock.unlock() }
        isCancelled = true
        if pid > 0 { kill(-pid, SIGKILL) }
    }

    public func run(_ command: Command, input: URL, destination: URL, timeout: TimeInterval = 3600) throws -> JobResult {
        try run(command, inputs: [input], destination: destination, timeout: timeout)
    }

    public func run(_ command: Command, inputs: [URL], destination: URL, timeout: TimeInterval = 3600) throws -> JobResult {
        guard command.manifest.kind == .script else { throw EngineError.notAScript }
        try Validator.validate(command)
        let missing = Dependency.missing(for: command)
        guard missing.isEmpty else { throw EngineError.missingTools(missing) }
        // Un ordre stable quand on réunit des fichiers : 1, 2, 10.
        let inputs = inputs.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard let input = inputs.first else { throw EngineError.failed("") }
        for file in inputs where !isRegularFile(file) || !command.accepts(file) { throw EngineError.unsupportedFile(file.lastPathComponent) }

        let fm = FileManager.default
        let job = try JobDirectory.make()
        defer { try? fm.removeItem(at: job) }
        let inDir = job.appending(path: "in"), outDir = job.appending(path: "out"), tmpDir = job.appending(path: "tmp")
        for dir in [inDir, outDir, tmpDir] { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }

        // Sur un disque APFS, cette copie est instantanée et ne prend pas de place.
        // Un sous-dossier par fichier : deux fichiers du même nom peuvent venir de dossiers différents.
        var copies: [String] = []
        for (index, file) in inputs.enumerated() {
            let folder = inDir.appending(path: String(index))
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            let copy = folder.appending(path: file.lastPathComponent)
            try fm.copyItem(at: file, to: copy)
            copies.append(copy.path)
        }
        let script = job.appending(path: "run.sh")
        try Data(command.body.utf8).write(to: script)
        let stdout = job.appending(path: "stdout.txt"), stderr = job.appending(path: "stderr.txt")

        let status = try execute(
            ["/usr/bin/sandbox-exec", "-D", "JOB=\(job.path)", "-p", Sandbox.profile, "/bin/bash", script.path] + copies,
            environment: ["PATH": Dependency.directories.joined(separator: ":"), "HOME": tmpDir.path, "TMPDIR": tmpDir.path,
                          "OUT_DIR": outDir.path, "ORIENTATION": String(orientation(of: input)), "UI_LANG": Lang.code, "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"],
            directory: tmpDir.path, stdout: stdout.path, stderr: stderr.path, timeout: timeout)

        guard status == 0 else {
            // Ni chemin ni nom de fichier : ce message peut être envoyé à l'IA pour une correction.
            var log = tail(of: stderr)
            for (copy, file) in zip(copies, inputs) {
                log = log.replacingOccurrences(of: copy, with: "INPUT")
                    .replacingOccurrences(of: file.deletingPathExtension().lastPathComponent, with: "INPUT")
            }
            throw EngineError.failed(log.replacingOccurrences(of: job.path, with: "JOB"))
        }
        let note = tail(of: stdout)
        let outputs = try collect(from: outDir, to: destination)
        if outputs.isEmpty && note.isEmpty {
            throw EngineError.failed(tr("La commande n'a produit aucun fichier.", "The command produced no file."))
        }
        return JobResult(input: input, outputs: outputs, note: note.isEmpty ? nil : note)
    }

    // MARK: Processus

    private func execute(_ arguments: [String], environment: [String: String], directory: String,
                         stdout: String, stderr: String, timeout: TimeInterval) throws -> Int32 {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, stdout, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_addopen(&actions, 2, stderr, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_addchdir_np(&actions, directory)

        // Groupe de processus à part : « Arrêter » coupe le script et tout ce qu'il a lancé.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }

        var child: pid_t = 0
        lock.lock()
        if isCancelled { lock.unlock(); throw EngineError.cancelled }
        let error = posix_spawn(&child, arguments[0], &actions, &attributes, &argv, &envp)
        if error == 0 { pid = child }
        lock.unlock()
        guard error == 0 else { throw EngineError.system(String(cString: strerror(error))) }

        let deadline = Date().addingTimeInterval(timeout)
        var timedOut = false
        while true {
            // WNOWAIT garde le numéro réservé tant que le groupe n'est pas arrêté.
            var info = siginfo_t()
            let result = waitid(P_PID, id_t(child), &info, WEXITED | WNOWAIT | WNOHANG)
            if result == 0 && info.si_pid == child { break }
            if result == -1 && errno != EINTR { break }
            if !timedOut && Date() > deadline { timedOut = true; kill(-child, SIGKILL) }
            usleep(40_000)
        }
        lock.lock()
        kill(-child, SIGKILL)
        pid = 0
        let cancelled = isCancelled
        lock.unlock()
        var status: Int32 = 0
        while waitpid(child, &status, 0) == -1 && errno == EINTR {}

        if cancelled { throw EngineError.cancelled }
        if timedOut { throw EngineError.timeout }
        return (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
    }

    private func tail(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: end > 4000 ? end - 4000 : 0)
        let data = (try? handle.readToEnd()) ?? Data()
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "\n").suffix(4).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Résultats

    /// C'est l'app, jamais le script, qui dépose les fichiers à côté de l'original.
    private func collect(from outDir: URL, to destination: URL) throws -> [URL] {
        let names = try FileManager.default.contentsOfDirectory(atPath: outDir.path).filter { !$0.hasPrefix(".") }.sorted()
        let sources = names.map { outDir.appending(path: $0) }
        for source in sources where !isRegularFile(source) { throw EngineError.unsafeOutput(source.lastPathComponent) }
        var placed: [URL] = []
        do {
            for source in sources {
                chmod(source.path, 0o644)
                placed.append(try place(source, in: destination))
            }
        } catch {
            placed.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
        return placed
    }

    private func place(_ source: URL, in directory: URL) throws -> URL {
        let base = source.deletingPathExtension().lastPathComponent, ext = source.pathExtension
        for number in 1...999 {
            let name = number == 1 ? base : "\(base) \(number)"
            let target = directory.appending(path: ext.isEmpty ? name : "\(name).\(ext)")
            // COPYFILE_CLONE refuse d'écraser : si le nom est pris, on passe au numéro suivant.
            if copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0 { return target }
            guard errno == EEXIST else { throw EngineError.system(String(cString: strerror(errno))) }
        }
        throw EngineError.system(tr("Trop de fichiers portent déjà ce nom.", "Too many files already have this name."))
    }
}

/// Sens d'une photo selon la norme EXIF (1 à 8). `sips` ne le donne pas, on le fournit donc aux scripts.
func orientation(of url: URL) -> Int {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let value = properties[kCGImagePropertyOrientation] as? Int, (1...8).contains(value) else { return 1 }
    return value
}

/// Fichier ordinaire, sans suivre les liens.
func isRegularFile(_ url: URL) -> Bool {
    var info = stat()
    guard lstat(url.path, &info) == 0 else { return false }
    return (info.st_mode & S_IFMT) == S_IFREG
}

enum JobDirectory {
    /// Après un arrêt brutal, une copie peut rester : on nettoie celles de plus d'un jour, dans notre dossier seulement.
    static func removeStale() {
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for item in items where UUID(uuidString: item.lastPathComponent) != nil {
            let created = (try? item.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
            if created < Date().addingTimeInterval(-86_400) { try? FileManager.default.removeItem(at: item) }
        }
    }

    static var root: URL {
        let temp = NSTemporaryDirectory()
        let real = realpath(temp, nil).map { pointer -> String in defer { free(pointer) }; return String(cString: pointer) } ?? temp
        return URL(fileURLWithPath: real).appending(path: AppInfo.bundleID)
    }

    static func make() throws -> URL {
        let url = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }
}
