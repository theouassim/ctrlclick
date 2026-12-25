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
    @State private var inputs: [FileFacts] = []
    @State private var composer = Composer()
    /// Version d'avant la dernière correction de l'IA.
    @State private var previous: Command?
    @State private var sample = ""
    @State private var rewritten: String?
    @State private var textTask: Task<Void, Never>?
    @State private var phase: Phase = .idle
    @State private var job: Job?
    @State private var testFolder: URL?
    /// Empreinte de la dernière version essayée avec succès.
    @State private var testedFingerprint: String?
    @State private var showsCode = false
    @State private var isTargeted = false
    @State private var picksFile = false

    private var isTested: Bool { testedFingerprint == command.fingerprint }
    private var isText: Bool { command.manifest.kind == .prompt }
    /// La version affichée est bien celle du clic droit.
    private var isActive: Bool { model.isActive(command) && model.command(command.id) == command }
    private var input: FileFacts? { inputs.first }
    private var canTest: Bool { isText ? !sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : input != nil && missing.isEmpty }
    private var missing: [Dependency] { Dependency.missing(for: command) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if isText { textZone } else {
                    if !missing.isEmpty { missingTools }
                    testZone
                }
                correction
                code
            }
            .padding(.horizontal, 42)
            .padding(.vertical, 22)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .navigationTitle(command.name)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: command.acceptedTypes, allowsMultipleSelection: command.takesAllFiles) {
            if case .success(let urls) = $0 { choose(urls) }
        }
        .onDisappear { job?.cancel(); textTask?.cancel(); composer.stop(); cleanUp() }
        #if DEBUG
        .task {
            if let path = Preview.env["CTRLCLICK_TEST_FILE"] {
                for file in path.split(separator: "|") { inputs.append(await FileFacts.read(URL(fileURLWithPath: String(file)))) }
                test()
            }
            if let text = Preview.env["CTRLCLICK_TEST_TEXT"] { sample = text; test() }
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

    // MARK: Correction

    private var correction: some View {
        VStack(alignment: .leading, spacing: 8) {
            RequestField(composer: composer, placeholder: isText
                ? tr("Changer quelque chose, par exemple « plus court »", "Change something, like “shorter”")
                : tr("Changer quelque chose, par exemple « sans le son »", "Change something, like “without sound”"), isLarge: false, onSubmit: correct)
            if let previous, !composer.isWorking {
                Button(tr("Revenir à la version d'avant", "Go back to the previous version")) { self.previous = nil; replace(with: previous) }
                    .buttonStyle(.link).font(.callout)
            }
        }
        .disabled(phase == .running)
    }

    private func correct() {
        let old = command
        composer.submit(model, current: command) { new in
            previous = old
            replace(with: new)
        }
    }

    private func replace(with new: Command) {
        command = new
        phase = .idle
        rewritten = nil
        // Une commande déjà dans le clic droit garde son ancienne version jusqu'à l'essai de la nouvelle.
        if !model.isActive(new) { model.save(new) }
        if canTest { test() }
    }

    // MARK: Essai

    private var textZone: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $sample)
                    .font(.body).scrollContentBackground(.hidden).padding(.horizontal, 7).padding(.vertical, 10)
                    .accessibilityLabel(tr("Texte d'essai", "Sample text"))
                    .disabled(phase == .running)
                if sample.isEmpty {
                    Text(tr("Colle un texte pour essayer", "Paste some text to try it")).foregroundStyle(.tertiary)
                        .padding(.horizontal, 12).padding(.vertical, 10).allowsHitTesting(false)
                }
            }
            .frame(height: 96)
            .background { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.quaternary, lineWidth: 1.5) }
            if phase == .running { ProgressView().controlSize(.small) }
            if let rewritten {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Après", "After")).font(.subheadline).foregroundStyle(.secondary)
                    Text(rewritten).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            if case .failed(let message) = phase { Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder private var testZone: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let input {
                if inputs.count > 1 { Text(inputs.map(\.url.lastPathComponent).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary) }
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
                        Text(command.takesAllFiles ? tr("Dépose plusieurs fichiers pour essayer", "Drop several files to try it") : tr("Dépose un fichier pour essayer", "Drop a file to try it"))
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
            let accepted = urls.filter(command.accepts)
            guard phase != .running, !accepted.isEmpty else { return false }
            choose(accepted)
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
                Button(tr("Demander une correction à l'IA", "Ask the AI to fix it")) {
                    composer.text = tr("L'essai a échoué. Corrige la commande.", "The test failed. Fix the command.") + "\n" + message
                    correct()
                }
                .controlSize(.small).disabled(composer.isWorking)
                .help(tr("Envoie ce message et le code, jamais le fichier.", "Sends this message and the code, never the file."))
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var code: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showsCode.toggle() } label: {
                HStack(spacing: 6) {
                    Icon(name: "chevron-right", size: 12).rotationEffect(.degrees(showsCode ? 90 : 0))
                    Text(isText ? tr("Voir les consignes", "Show instructions") : tr("Voir le code", "Show code"))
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
                Button(tr("Arrêter", "Stop")) { job?.cancel(); textTask?.cancel() }.keyboardShortcut(.cancelAction)
            } else if isTested && !isActive {
                Button(tr("Essayer encore", "Try Again")) { test() }
                Button(model.isActive(command) ? tr("Mettre à jour le clic droit", "Update Right-Click") : tr("Ajouter au clic droit", "Add to Right-Click")) {
                    model.save(command)
                    model.activate(command)
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button(tr("Tester", "Test")) { test() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!canTest || composer.isWorking)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(.bar)
    }

    // MARK: Actions

    private func choose(_ urls: [URL]) {
        phase = .idle
        Task {
            var facts: [FileFacts] = []
            for url in command.takesAllFiles ? urls : Array(urls.prefix(1)) { facts.append(await FileFacts.read(url)) }
            inputs = facts
        }
    }

    private func testText() {
        guard phase != .running else { return }
        model.withAI(.text) {
            let command = command, sample = sample, preferences = model.preferences
            phase = .running
            rewritten = nil
            textTask = Task {
                do {
                    let client = try await Task.detached { try AIClient.current(preferences) }.value
                    rewritten = try await TextRunner(client: client).run(command, text: sample)
                    phase = .idle
                    testedFingerprint = command.fingerprint
                } catch is CancellationError { phase = .idle; rewritten = nil
                } catch { phase = .failed(error.localizedDescription) }
            }
        }
    }

    private func cleanUp() {
        if let testFolder { try? FileManager.default.removeItem(at: testFolder) }
        testFolder = nil
    }

    private func test() {
        if isText { return testText() }
        guard let input, missing.isEmpty, phase != .running else { return }
        cleanUp()
        let job = Job(), command = command, files = inputs.map(\.url)
        self.job = job
        phase = .running
        Task {
            do {
                let folder = try TestFolder.make()
                testFolder = folder
                let result = try await Task.detached { try job.run(command, inputs: files, destination: folder) }.value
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
