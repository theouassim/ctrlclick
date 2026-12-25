import AppKit
import CtrlClickCore
import SwiftUI

/// Appelé par les actions rapides : `ctrlclick run <commande> -- fichiers…`
@MainActor enum CLI {
    static func run(_ arguments: [String]) {
        guard let id = arguments.first, let separator = arguments.firstIndex(of: "--") else { exit(64) }
        let files = arguments[(separator + 1)...].map { URL(fileURLWithPath: $0) }
        guard !files.isEmpty else { exit(64) }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        #if DEBUG
        if let look = Preview.env["CTRLCLICK_APPEARANCE"] { app.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }
        #endif
        let store = Store()
        let session = RunSession(command: store.command(id: id), isApproved: store.command(id: id).map(store.isActive) ?? false, files: files)
        let panel = ResultPanel(session: session)
        panel.show()
        session.start()
        #if DEBUG
        Preview.capture()
        #endif
        app.run()
    }

    #if DEBUG
    /// Pour les essais : `ctrlclick activate <commande>`.
    static func setActive(_ id: String, _ on: Bool) {
        let store = Store()
        do {
            try store.prepare()
            guard let command = store.command(id: id) else { exit(66) }
            if on { try store.activate(command) } else { try store.deactivate(command) }
            NSUpdateDynamicServices()
        } catch { print(error.localizedDescription); exit(1) }
    }
    #endif

    static func text(_ arguments: [String]) {
        // Les commandes de texte arrivent avec le branchement de l'IA. En attendant, le texte ressort inchangé.
        FileHandle.standardOutput.write(FileHandle.standardInput.readDataToEndOfFile())
    }
}

@MainActor @Observable
final class RunSession {
    struct Failure: Identifiable { let id = UUID(); let name: String; let message: String }

    let command: Command?
    let isApproved: Bool
    let files: [URL]
    var done = 0
    var results: [(before: Int64, facts: FileFacts)] = []
    var notes: [Failure] = []
    var failures: [Failure] = []
    var isFinished = false
    var isStopped = false
    @ObservationIgnored private var job: Job?

    init(command: Command?, isApproved: Bool, files: [URL]) { self.command = command; self.isApproved = isApproved; self.files = files }

    func start() {
        Task {
            defer { isFinished = true }
            guard let command, isApproved else {
                failures = [Failure(name: tr("Commande à vérifier", "Command needs review"), message: EngineError.notApproved.localizedDescription)]
                return
            }
            for file in files where !isStopped {
                let job = Job()
                self.job = job
                do {
                    let result = try await Task.detached { try job.run(command, input: file, destination: file.deletingLastPathComponent()) }.value
                    let before = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    for output in result.outputs { results.append((before, await FileFacts.read(output))) }
                    if let note = result.note { notes.append(Failure(name: file.lastPathComponent, message: note)) }
                } catch {
                    failures.append(Failure(name: file.lastPathComponent, message: error.localizedDescription))
                }
                done += 1
            }
        }
    }

    func stop() { isStopped = true; job?.cancel() }
}

/// Petite fenêtre flottante en bas à droite : progression, puis résultat à glisser où on veut.
@MainActor final class ResultPanel {
    private let panel: NSPanel

    init(session: RunSession) {
        panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingController(rootView: ResultView(session: session, close: { NSApp.terminate(nil) }))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak panel] _ in
            MainActor.assumeIsolated { panel.map(Self.place) }
        }
    }

    func show() { Self.place(panel); panel.orderFrontRegardless() }

    private static func place(_ panel: NSPanel) {
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width - 16, y: area.minY + 16))
    }
}

struct ResultView: View {
    let session: RunSession
    let close: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                if session.isFinished {
                    IconButton(icon: "x", title: tr("Fermer", "Close"), size: 13, action: close)
                } else {
                    Button(tr("Arrêter", "Stop")) { session.stop() }.controlSize(.small)
                }
            }
            if !session.isFinished {
                if session.files.count > 1 { ProgressView(value: Double(session.done), total: Double(session.files.count)) } else { ProgressView().progressViewStyle(.linear) }
                Text(session.files[min(session.done, session.files.count - 1)].lastPathComponent)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            ForEach(session.results.suffix(4), id: \.facts.id) { item in resultRow(item.before, item.facts) }
            ForEach((session.notes + session.failures).suffix(3)) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Text(item.message).font(.subheadline).foregroundStyle(.secondary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { isHovered = $0 }
        .task(id: "\(session.isFinished)\(isHovered)") {
            guard session.isFinished, !isHovered else { return }
            try? await Task.sleep(for: .seconds(session.failures.isEmpty ? 8 : 15))
            if !Task.isCancelled { close() }
        }
    }

    private var title: String {
        guard session.isFinished else { return session.command?.name ?? AppInfo.name }
        if session.isStopped { return tr("Arrêté", "Stopped") }
        if session.results.isEmpty { return session.failures.isEmpty ? tr("Rien à changer", "Nothing to change") : tr("Ça n'a pas marché", "That didn't work") }
        if !session.failures.isEmpty {
            let count = session.failures.count
            return count == 1 ? tr("Terminé, 1 échec", "Done, 1 failed") : tr("Terminé, \(count) échecs", "Done, \(count) failed")
        }
        return tr("C'est prêt", "Ready")
    }

    private func resultRow(_ before: Int64, _ facts: FileFacts) -> some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([facts.url]) } label: {
            HStack(spacing: 10) {
                Group {
                    if let image = facts.thumbnail { Image(nsImage: image).resizable().scaledToFill() } else { Icon(name: "file", size: 20) }
                }
                .frame(width: 54, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(facts.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Text("\(before.formatted(.byteCount(style: .file))) → \(facts.weight)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tr("Montrer dans le Finder, ou glisser ailleurs", "Show in Finder, or drag it anywhere"))
        .onDrag { NSItemProvider(contentsOf: facts.url) ?? NSItemProvider() }
    }
}
