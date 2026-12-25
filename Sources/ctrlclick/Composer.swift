import CtrlClickCore
import SwiftUI

/// Une demande en cours : la phrase, l'attente, l'éventuelle question de l'IA.
@MainActor @Observable
final class Composer {
    var text = ""
    private(set) var isWorking = false
    private(set) var question: String?
    private(set) var message: String?
    @ObservationIgnored private var original = ""
    @ObservationIgnored private var task: Task<Void, Never>?

    func submit(_ model: AppModel, current: Command? = nil, then deliver: @escaping (Command) -> Void) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return }
        model.withAI(.creation) { [self] in start(text, model, current, deliver) }
    }

    private func start(_ text: String, _ model: AppModel, _ current: Command?, _ deliver: @escaping (Command) -> Void) {
        var request = text
        if let question { request = "\(original)\n\nYou asked: \(question)\nAnswer: \(text)" } else { original = text }
        let mayAsk = question == nil, preferences = model.preferences, taken = model.takenIDs
        isWorking = true
        message = nil
        task = Task {
            defer { isWorking = false }
            do {
                let client = try await Task.detached { try AIClient.current(preferences) }.value
                let reply = try await Generator(client: client, takenIDs: taken).reply(to: request, current: current, mayAsk: mayAsk)
                try Task.checkCancellation()
                switch reply {
                case .command(let command): reset(); deliver(command)
                case .question(let asked): question = asked; self.text = ""
                case .impossible(let reason): question = nil; message = reason
                }
            } catch is CancellationError {
            } catch { message = error.localizedDescription }
        }
    }

    func stop() { task?.cancel() }
    func reset() { text = ""; question = nil; message = nil; original = "" }
}

/// Le champ principal, le même pour créer et pour corriger. On écrit ou on dicte.
struct RequestField: View {
    @Environment(AppModel.self) private var model
    @Bindable var composer: Composer
    let placeholder: String
    var isLarge = true
    let onSubmit: () -> Void
    @State private var dictation = Dictation()
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let question = composer.question {
                HStack(alignment: .firstTextBaseline) {
                    Text(question).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button(tr("Recommencer", "Start Over")) { composer.reset() }.buttonStyle(.link).disabled(composer.isWorking)
                }
            }
            field
            if let status { Text(status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            if dictation.phase == .needsDownload {
                Button(tr("Télécharger la langue", "Download Language")) { dictation.download() }.controlSize(.small)
            }
        }
        .onDisappear { dictation.stop() }
        #if DEBUG
        .task {
            if Preview.env["CTRLCLICK_DICTATION_FILE"] != nil, isLarge { dictate() }
            if let ask = Preview.env["CTRLCLICK_ASK"], isLarge, composer.text.isEmpty { composer.text = ask; onSubmit() }
            if let fix = Preview.env["CTRLCLICK_FIX"], !isLarge { composer.text = fix; onSubmit() }
        }
        #endif
    }

    private var status: String? {
        switch dictation.phase {
        case .idle: composer.isWorking ? tr("L'IA écrit la commande…", "The AI is writing the command…") : composer.message
        case .starting: tr("Préparation du micro…", "Getting the microphone ready…")
        case .listening: tr("Je t'écoute. Ta voix reste sur ce Mac.", "Listening. Your voice stays on this Mac.")
        case .needsDownload: tr("Cette langue n'est pas encore sur ce Mac. Apple la fournit gratuitement.", "This language isn't on this Mac yet. Apple provides it for free.")
        case .downloading: tr("Téléchargement de la langue…", "Downloading the language…")
        case .failed(let text): text
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField(composer.question == nil ? placeholder : tr("Ta réponse", "Your answer"), text: $composer.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(isLarge ? .title3 : .body)
                .lineLimit(1...4)
                .focused($isFocused)
                .disabled(composer.isWorking)
                .onSubmit(submit)
            if composer.isWorking {
                ProgressView().controlSize(.small)
                IconButton(icon: "circle-stop", title: tr("Arrêter", "Stop"), size: 18) { composer.stop() }
            } else if dictation.phase == .listening {
                IconButton(icon: "circle-stop", title: tr("Terminer la dictée", "Finish dictating"), size: 18) { dictation.stop() }
                    .foregroundStyle(.red)
            } else {
                IconButton(icon: "mic", title: tr("Dicter", "Dictate"), size: 18, action: dictate)
                    .disabled(dictation.phase == .starting || dictation.phase == .downloading)
            }
        }
        .padding(.leading, isLarge ? 16 : 12)
        .padding(.trailing, isLarge ? 10 : 6)
        .padding(.vertical, isLarge ? 11 : 5)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: isLarge ? 12 : 9, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }

    private func submit() {
        guard !composer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        dictation.stop()
        onSubmit()
    }

    private func dictate() {
        dictation.start(after: composer.text, language: model.preferences.dictationLocale) { previous, text in
            // L'utilisateur a corrigé à la main pendant la dictée : son texte l'emporte.
            guard composer.text == previous, !composer.isWorking else { return false }
            composer.text = text
            return true
        }
        isFocused = true
    }
}
