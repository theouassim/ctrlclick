import XCTest
@testable import CtrlClickCore

final class StoreTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appending(path: "ctrlclick-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    var services: URL { dir.appending(path: "Services") }
    func store(app: String = "/Applications/L'app.app/Contents/MacOS/ctrlclick") throws -> Store {
        let s = Store(root: dir.appending(path: "Support"), library: Library(directory: EngineTests.project.appending(path: "library")),
                      actions: QuickActions(directory: services, executable: URL(fileURLWithPath: app)))
        try s.prepare()
        return s
    }
    func workflows() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: services.path)) ?? []).sorted() }

    func testCinqCommandesInactivesAuDepart() throws {
        let s = try store()
        XCTAssertEqual(s.commands().map(\.id), Store.starterIDs)
        XCTAssertTrue(s.commands().allSatisfy { !s.isActive($0) })
        XCTAssertEqual(workflows(), [])
    }

    func testActiverPuisModifierRetireLAccord() throws {
        let s = try store()
        var c = try XCTUnwrap(s.command(id: "miniature"))
        try s.activate(c)
        XCTAssertTrue(s.isActive(c)); XCTAssertTrue(s.isTrusted(c)); XCTAssertEqual(workflows().count, 1)
        c.body += "\necho plus"
        try s.save(c)
        XCTAssertFalse(s.isActive(c)); XCTAssertFalse(s.isTrusted(c)); XCTAssertEqual(workflows(), [])
    }

    func testModificationEnDouceRefusee() throws {
        let s = try store(), c = try XCTUnwrap(s.command(id: "miniature"))
        try s.activate(c)
        let file = dir.appending(path: "Support/commands/miniature/run.sh")
        try Data((c.body + "\ntouch x").utf8).write(to: file)
        XCTAssertFalse(s.isActive(try XCTUnwrap(s.command(id: "miniature"))))
    }

    func testNeTouchePasAuxActionsDeLUtilisateur() throws {
        let s = try store(), c = try XCTUnwrap(s.command(id: "miniature"))
        let mine = services.appending(path: "\(c.name).workflow/Contents")
        try FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        try Data("à moi".utf8).write(to: mine.appending(path: "document.wflow"))
        try s.activate(c)
        XCTAssertEqual(workflows().count, 2)
        try s.deactivate(c)
        XCTAssertEqual(workflows(), ["\(c.name).workflow"])
        XCTAssertEqual(try String(contentsOf: mine.appending(path: "document.wflow"), encoding: .utf8), "à moi")
    }

    func testAppDeplacee() throws {
        let s = try store(); try s.activate(try XCTUnwrap(s.command(id: "miniature")))
        _ = try store(app: "/Users/x/ctrlclick")
        let url = try XCTUnwrap(QuickActions(directory: services, executable: URL(fileURLWithPath: "/")).installed().first?.url)
        XCTAssertTrue(try String(contentsOf: url.appending(path: "Contents/document.wflow"), encoding: .utf8).contains("/Users/x/ctrlclick"))
    }

    func testBibliothequeAlteree() throws {
        let copy = dir.appending(path: "library")
        try FileManager.default.copyItem(at: EngineTests.project.appending(path: "library"), to: copy)
        let library = Library(directory: copy)
        try library.writeIndex()
        let count = library.commands().count
        // Toutes les commandes du dossier sont dans la bibliothèque, contributions comprises.
        let folders = try FileManager.default.contentsOfDirectory(at: copy, includingPropertiesForKeys: nil).filter(\.hasDirectoryPath)
        XCTAssertEqual(count, folders.count)
        XCTAssertGreaterThanOrEqual(count, 8)
        let file = copy.appending(path: "miniature/run.sh")
        try Data((try String(contentsOf: file, encoding: .utf8) + "\n# altéré").utf8).write(to: file)
        XCTAssertEqual(library.commands().count, count - 1)
    }
}
