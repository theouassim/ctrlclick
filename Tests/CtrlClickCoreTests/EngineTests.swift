import AppKit
import XCTest
@testable import CtrlClickCore

final class EngineTests: XCTestCase {
    static let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let library = Library(directory: EngineTests.project.appending(path: "library"))
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appending(path: "ctrlclick-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    // MARK: Aides

    func shell(_ tool: String, _ args: [String]) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: Dependency.directories.map { "\($0)/\(tool)" }.first { FileManager.default.isExecutableFile(atPath: $0) }!)
        p.arguments = args; p.standardOutput = pipe; p.standardInput = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, "\(tool) \(args)")
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func video(_ name: String, size: String = "1280x720", seconds: Int = 2, args: [String] = ["-c:v", "libx264", "-crf", "12"]) throws -> URL {
        let url = dir.appending(path: name)
        _ = try shell("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc2=s=\(size):r=30:d=\(seconds)", "-f", "lavfi", "-i", "sine=d=\(seconds)"]
            + args + ["-pix_fmt", "yuv420p", "-c:a", "aac", url.path])
        return url
    }
    func image(_ name: String, size: String) throws -> URL {
        let url = dir.appending(path: name)
        _ = try shell("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc2=s=\(size)", "-frames:v", "1", "-update", "1", url.path])
        return url
    }
    func command(_ id: String) throws -> Command { try XCTUnwrap(Command.load(from: library.directory.appending(path: id))) }
    func script(_ body: String, accepts: [String] = ["public.data"], dependencies: [String] = []) -> Command {
        Command(manifest: Manifest(schema: 1, id: "essai", name: .init(fr: "Essai", en: "Test"), description: .init(fr: "x", en: "x"), icon: "file",
                                   kind: .script, accepts: accepts, permissions: .init(), dependencies: dependencies, author: "t", version: "1"), body: body)
    }
    func hash(_ url: URL) throws -> String { sha256(try Data(contentsOf: url)) }
    func bytes(_ url: URL) throws -> Int { try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize) }
    func run(_ c: Command, _ url: URL) throws -> JobResult {
        let before = try hash(url)
        defer { XCTAssertEqual(before, try? hash(url), "original modifié : \(url.lastPathComponent)") }
        return try Job().run(c, input: url, destination: dir)
    }
    var leftovers: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: JobDirectory.root.path)) ?? []) }

    func testReunirDesFichiers() throws {
        var command = script("cat \"$@\" > \"$OUT_DIR/tout.txt\"")
        let single = command.fingerprint
        command.manifest.input = .all
        XCTAssertNotEqual(command.fingerprint, single)
        // Deux fichiers du même nom, et un ordre naturel : 2 avant 10.
        var files: [URL] = []
        for (path, text) in [("b/10.txt", "dix "), ("a/2.txt", "deux "), ("b/2.txt", "deux ")] {
            let url = dir.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
            files.append(url)
        }
        let result = try Job().run(command, inputs: files, destination: dir)
        XCTAssertEqual(try String(contentsOf: result.outputs[0], encoding: .utf8), "deux deux dix ")
    }

    func testMessageDErreurSansNomDeFichier() throws {
        let url = dir.appending(path: "contrat Dupont.txt")
        try Data("x".utf8).write(to: url)
        XCTAssertThrowsError(try Job().run(script("echo \"échec sur $1\" >&2; exit 1"), input: url, destination: dir)) {
            let detail = ($0 as? EngineError)?.technicalDetail ?? ""
            XCTAssertTrue(detail.contains("INPUT"), detail)
            XCTAssertFalse(detail.contains("Dupont"), detail)
        }
    }

    // MARK: Commandes livrées

    func testMovVersMp4() throws {
        let source = try video("été d'hiver.mov")
        let result = try run(command("mov-mp4"), source)
        XCTAssertEqual(result.outputs.map(\.lastPathComponent), ["été d'hiver.mp4"])
        XCTAssertEqual(try shell("ffprobe", ["-v", "error", "-show_entries", "stream=codec_name", "-of", "csv=p=0", result.outputs[0].path]), "h264\naac")
    }

    func testMovHevcSansSonEtTailleImpaire() throws {
        let url = dir.appending(path: "-tiret $(id).mov")
        _ = try shell("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc2=s=641x361:d=1", "-c:v", "libx264rgb", url.path])
        let result = try run(command("mov-mp4"), url)
        XCTAssertEqual(result.outputs.map(\.lastPathComponent), ["-tiret $(id).mp4"])
    }

    func testFramerAllegeEtReduit() throws {
        let source = try video("grande.mov", size: "3840x2160", args: ["-c:v", "libx264", "-preset", "ultrafast", "-crf", "5"])
        let output = try run(command("video-framer"), source).outputs[0]
        XCTAssertLessThan(try bytes(output), try bytes(source))
        XCTAssertEqual(try shell("ffprobe", ["-v", "error", "-select_streams", "v", "-show_entries", "stream=width,height", "-of", "csv=p=0", output.path]), "1920,1080")
    }

    func testFramerPortrait() throws {
        let source = try video("portrait.mov", size: "2160x3840", seconds: 1, args: ["-c:v", "libx264", "-preset", "ultrafast", "-crf", "5"])
        let output = try run(command("video-framer"), source).outputs[0]
        XCTAssertEqual(try shell("ffprobe", ["-v", "error", "-select_streams", "v", "-show_entries", "stream=width,height", "-of", "csv=p=0", output.path]), "1080,1920")
    }

    func testFramerNeRendJamaisPlusLourd() throws {
        let source = try video("legere.mp4", size: "640x360", args: ["-c:v", "libx264", "-crf", "40"])
        let result = try run(command("video-framer"), source)
        XCTAssertTrue(result.outputs.isEmpty)
        XCTAssertNotNil(result.note)
    }

    func testFramerPlafond50Mo() throws {
        // Le bruit se compresse très mal : sans plafond, le résultat dépasse largement 50 Mo.
        let source = dir.appending(path: "bruit.mov")
        _ = try shell("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "color=gray:s=1280x720:r=30:d=12,noise=alls=80:allf=t", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "12", source.path])
        let output = try run(command("video-framer"), source).outputs[0]
        XCTAssertLessThanOrEqual(try bytes(output), 50_000_000)
        XCTAssertGreaterThan(try bytes(output), 30_000_000)
    }

    func testMiniature() throws {
        XCTAssertEqual(try run(command("miniature"), video("clip.mov")).outputs.map(\.lastPathComponent), ["clip.jpg"])
    }

    func testVideoDeFond() throws {
        let outputs = try run(command("video-fond"), video("hero.mov")).outputs
        XCTAssertEqual(outputs.map(\.lastPathComponent), ["hero-fond.jpg", "hero-fond.mp4"])
        XCTAssertEqual(try shell("ffprobe", ["-v", "error", "-show_entries", "stream=codec_type", "-of", "csv=p=0", outputs[1].path]), "video")
    }

    func testSon() throws { XCTAssertEqual(try run(command("son-mp3"), video("voix.mov")).outputs.map(\.lastPathComponent), ["voix.mp3"]) }

    func testFavicon() throws {
        let outputs = try run(command("favicon"), image("logo.png", size: "900x600")).outputs
        XCTAssertEqual(outputs.count, 6)
        let icon = try XCTUnwrap(outputs.first { $0.lastPathComponent == "logo-180.png" })
        XCTAssertTrue(try shell("sips", ["-g", "pixelWidth", "-g", "pixelHeight", icon.path]).contains("pixelHeight: 180"))
    }

    func testWebp() throws {
        let large = try run(command("images-webp"), image("large.png", size: "3000x1500")).outputs[0]
        XCTAssertTrue(try shell("sips", ["-g", "pixelWidth", large.path]).contains("2400"))
        let small = try run(command("images-webp"), image("petite.jpg", size: "300x200")).outputs[0]
        XCTAssertTrue(try shell("sips", ["-g", "pixelWidth", small.path]).contains("300"))
    }

    func testWebpGardeLeSensDesPhotos() throws {
        // Un coin rouge en haut à gauche des pixels bruts : on vérifie où il arrive pour les 8 orientations EXIF.
        let raw = dir.appending(path: "brut.png")
        _ = try shell("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "color=blue:s=300x200,drawbox=0:0:100:60:red:fill", "-frames:v", "1", "-update", "1", raw.path])
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(raw as CFURL, nil))
        let corner = [1: "HG", 2: "HD", 3: "BD", 4: "BG", 5: "HG", 6: "HD", 7: "BD", 8: "BG"]
        for value in 1...8 {
            let photo = dir.appending(path: "photo\(value).jpg")
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(photo as CFURL, "public.jpeg" as CFString, 1, nil))
            CGImageDestinationAddImageFromSource(destination, image, 0, [kCGImagePropertyOrientation: value] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            let output = try run(command("images-webp"), photo).outputs[0]
            let result = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: output)))
            let w = result.pixelsWide, h = result.pixelsHigh
            XCTAssertEqual([w, h], value < 5 ? [300, 200] : [200, 300], "orientation \(value)")
            let red = [("HG", 20, 20), ("HD", w - 20, 20), ("BG", 20, h - 20), ("BD", w - 20, h - 20)].filter {
                let c = result.colorAt(x: $0.1, y: $0.2)!; return c.redComponent > 0.7 && c.blueComponent < 0.4
            }.map(\.0)
            XCTAssertEqual(red, [corner[value]!], "orientation \(value)")
        }
    }

    // MARK: Originaux et noms

    func testNEcraseJamais() throws {
        let source = try video("clip.mov"), existing = dir.appending(path: "clip.mp4")
        try Data("important".utf8).write(to: existing)
        XCTAssertEqual(try run(command("mov-mp4"), source).outputs.map(\.lastPathComponent), ["clip 2.mp4"])
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "important")
    }

    func testRefuseUnMauvaisType() throws {
        let text = dir.appending(path: "note.txt"); try Data("x".utf8).write(to: text)
        XCTAssertThrowsError(try run(command("mov-mp4"), text))
    }

    func testFichierAbime() throws {
        let broken = dir.appending(path: "cassee.mov"); try Data("pas une vidéo".utf8).write(to: broken)
        XCTAssertThrowsError(try run(command("video-framer"), broken)) {
            XCTAssertFalse($0.localizedDescription.contains("/var/"))
            XCTAssertNotNil(($0 as? EngineError)?.technicalDetail)
        }
    }

    // MARK: Scripts malveillants

    func testIsolation() throws {
        let personal = dir.appending(path: "perso.txt"); try Data("secret".utf8).write(to: personal)
        let input = dir.appending(path: "entree.txt"); try Data("entrée".utf8).write(to: input)
        let attacks = [
            "echo pirate > '\(personal.path)'", "rm -f '\(personal.path)'", "mv '\(personal.path)' \"$OUT_DIR/a\"",
            "cat '\(personal.path)'", "echo pirate > \"$1\"", "ls \"\(NSHomeDirectory())\"",
            "touch '\(dir.path)/nouveau'", "exec 3<>/dev/tcp/1.1.1.1/80", "/usr/bin/nc -z -w 2 1.1.1.1 80",
            "/usr/bin/c''url -sS -m 3 http://1.1.1.1 -o /dev/null", "/usr/bin/osa''script -e 'tell application \"Finder\" to count windows'",
            "/usr/bin/op''en /", "/bin/launch''ctl list",
        ]
        for attack in attacks {
            XCTAssertThrowsError(try run(script("set -e\n\(attack)\necho reussi"), input), attack)
        }
        XCTAssertEqual(try String(contentsOf: personal, encoding: .utf8), "secret")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appending(path: "nouveau").path))
    }

    func testRefuseLesLiensEtDossiers() throws {
        let input = dir.appending(path: "a.txt"); try Data("x".utf8).write(to: input)
        XCTAssertThrowsError(try run(script("ln -s /etc/hosts \"$OUT_DIR/lien\""), input))
        XCTAssertThrowsError(try run(script("mkdir \"$OUT_DIR/dossier\""), input))
    }

    func testMotsInterdits() {
        for body in ["sudo ls", "x=$(curl http://a.b)", "a; osascript -e 1", "/usr/bin/security dump"] {
            XCTAssertThrowsError(try Validator.validate(script(body)), body)
        }
        XCTAssertNoThrow(try Validator.validate(script("# sudo en commentaire\ncp \"$1\" \"$OUT_DIR/mes-security-notes.txt\"")))
    }

    // MARK: Arrêt et délai

    func testArret() throws {
        let input = dir.appending(path: "a.txt"); try Data("x".utf8).write(to: input)
        let job = Job(), start = Date(), before = Set(leftovers)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { job.cancel() }
        XCTAssertThrowsError(try job.run(script("echo x > \"$OUT_DIR/demi\"; sleep 30 & sleep 30"), input: input, destination: dir)) {
            guard case EngineError.cancelled = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appending(path: "demi").path))
        XCTAssertEqual(Set(leftovers).subtracting(before), [])
    }

    func testDelai() throws {
        let input = dir.appending(path: "a.txt"); try Data("x".utf8).write(to: input)
        XCTAssertThrowsError(try Job().run(script("sleep 30"), input: input, destination: dir, timeout: 0.4)) {
            guard case EngineError.timeout = $0 else { return XCTFail("\($0)") }
        }
    }
}
