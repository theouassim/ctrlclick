import CtrlClickCore
import SwiftUI
import UniformTypeIdentifiers

/// Écran de création : une colonne, un seul bouton principal.
struct EditorView: View {
    enum Phase: Equatable {
        case idle, running
        case done([FileFacts], note: String?)
        case failed(String)
    }

    @Environment(AppModel.self) private var model
    @State var command: Command
    @State private var input: FileFacts?
    @State private var phase: Phase = .idle
    @State private var job: Job?
    @State private var testFolder: URL?
    /// Empreinte de la dernière version essayée avec succès.
    @State private var testedFingerprint: String?
    @State private var showsCode = false
    @State private var isTargeted = false
    @State private var picksFile = false

    private var isTested: Bool { testedFingerprint == command.fingerprint }
    private var isActive: Bool { model.isActive(command) }
    private var missing: [Dependency] { Dependency.missing(for: command) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if command.manifest.kind == .prompt {
                    Text(tr("Cette commande s'essaie avec une clé d'IA, à ajouter dans les réglages.", "Trying this command needs an AI key, added in Settings."))
                        .foregroundStyle(.secondary)
                } else {
                    if !missing.isEmpty { missingTools }
                    testZone
                }
                code
            }
            .padding(.horizontal, 42)
            .padding(.vertical, 22)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if command.manifest.kind == .script { footer } }
        .navigationTitle(command.name)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: command.acceptedTypes) { if case .success(let url) = $0 { choose(url) } }
        .onDisappear { job?.cancel(); cleanUp() }
        #if DEBUG
        .task {
            if let path = Preview.env["CTRLCLICK_TEST_FILE"] {
                input = await FileFacts.read(URL(fileURLWithPath: path))
                test()
            }
            if Preview.env["CTRLCLICK_CODE"] != nil { showsCode = true }
        }
        #endif
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Icon(name: command.manifest.icon, size: 24).foregroundStyle(.secondary).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(command.summary).font(.title3)
                Text(command.permissionsLabel).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var missingTools: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(missing) { tool in
                Text(tr("Il manque \(tool.package), qui \(tool.purpose).", "\(tool.package) is missing. It \(tool.purpose)."))
            }
            let line = "brew install " + Set(missing.map(\.package)).sorted().joined(separator: " ")
            HStack {
                Text(line).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Button(tr("Copier", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(line, forType: .string)
                }.controlSize(.small)
            }
        }
    }

    // MARK: Essai

    @ViewBuilder private var testZone: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let input {
                HStack(alignment: .top, spacing: 24) {
                    FileTile(title: tr("Avant", "Before"), facts: input)
                    result
                }
                if case .done(let outputs, _) = phase, outputs.count > 1 {
                    Text(outputs.dropFirst().map(\.url.lastPathComponent).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                }
                Button(tr("Choisir un autre fichier", "Choose another file")) { picksFile = true }.buttonStyle(.link).disabled(phase == .running)
            } else {
                Button { picksFile = true } label: {
                    VStack(spacing: 6) {
                        Text(tr("Dépose un fichier pour essayer", "Drop a file to try it"))
                        Text(tr("L'essai se fait sur une copie.", "The test runs on a copy.")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 132)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard phase != .running, let url = urls.first(where: command.accepts) else { return false }
            choose(url)
            return true
        } isTargeted: { isTargeted = $0 }
    }

    @ViewBuilder private var result: some View {
        switch phase {
        case .idle: Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        case .running:
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Après", "After")).font(.subheadline).foregroundStyle(.secondary)
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 118)
            }
        case .done(let outputs, let note):
            if let first = outputs.first {
                FileTile(title: tr("Après", "After"), facts: first)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Après", "After")).font(.subheadline).foregroundStyle(.secondary)
                    Text(note ?? "").fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Label { Text(tr("L'essai n'a pas marché", "The test didn't work")) } icon: { Icon(name: "triangle-alert", size: 14) }
                Text(message).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(6)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var code: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showsCode.toggle() } label: {
                HStack(spacing: 6) {
                    Icon(name: "chevron-right", size: 12).rotationEffect(.degrees(showsCode ? 90 : 0))
                    Text(tr("Voir le code", "Show code"))
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityValue(showsCode ? tr("ouvert", "expanded") : tr("fermé", "collapsed"))
            if showsCode {
                CodeText(text: $command.body, isEditable: phase != .running).frame(height: 230)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if isActive {
                Label { Text(tr("Dans le clic droit", "In the right-click menu")) } icon: { Icon(name: "check", size: 13) }.foregroundStyle(.secondary)
            }
            Spacer()
            if phase == .running {
                Button(tr("Arrêter", "Stop")) { job?.cancel() }.keyboardShortcut(.cancelAction)
            } else if isTested && !isActive {
                Button(tr("Essayer encore", "Try Again")) { test() }
                Button(tr("Ajouter au clic droit", "Add to Right-Click")) {
                    model.save(command)
                    model.activate(command)
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button(tr("Tester", "Test")) { test() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(input == nil || !missing.isEmpty)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(.bar)
    }

    // MARK: Actions

    private func choose(_ url: URL) {
        phase = .idle
        Task { input = await FileFacts.read(url) }
    }

    private func cleanUp() {
        if let testFolder { try? FileManager.default.removeItem(at: testFolder) }
        testFolder = nil
    }

    private func test() {
        guard let input, phase != .running else { return }
        cleanUp()
        let job = Job(), command = command
        self.job = job
        phase = .running
        Task {
            do {
                let folder = try TestFolder.make()
                testFolder = folder
                let result = try await Task.detached { try job.run(command, input: input.url, destination: folder) }.value
                var facts: [FileFacts] = []
                for output in result.outputs { facts.append(await FileFacts.read(output)) }
                // Le fichier principal d'abord : même famille que l'original, sinon le plus gros.
                let kind = UTType(filenameExtension: input.url.pathExtension)
                facts.sort { a, b in
                    let same = [a, b].map { UTType(filenameExtension: $0.url.pathExtension)?.supertypes.contains(.movie) == kind?.supertypes.contains(.movie) }
                    return same[0] == same[1] ? a.bytes > b.bytes : same[0]
                }
                phase = .done(facts, note: result.note)
                testedFingerprint = command.fingerprint
            } catch {
                phase = .failed((error as? EngineError)?.technicalDetail ?? error.localizedDescription)
            }
        }
    }
}

enum TestFolder {
    static func make() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(AppInfo.bundleID)-essai/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
