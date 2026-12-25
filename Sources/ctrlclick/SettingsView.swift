import Carbon.HIToolbox
import CtrlClickCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        Form {
            AISection()
            Section {
                LanguagePicker()
                ShortcutRow()
                LoginRow()
            }
            AboutMeSection()
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 660)
    }
}

private struct AISection: View {
    enum Loading: Equatable { case idle, loading, failed(String) }
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [AIModel] = []
    @State private var loading: Loading = .idle

    private var preferences: Preferences { model.preferences }

    var body: some View {
        @Bindable var model = model
        Section {
            Picker(tr("Fournisseur", "Provider"), selection: $model.preferences.provider) {
                ForEach(Provider.allCases) { Text($0.name).tag($0) }
            }
            if preferences.provider == .openai {
                TextField(tr("Adresse", "Address"), text: $model.preferences.openAIBaseURL).autocorrectionDisabled()
            }
            if preferences.provider.needsKey { keyRow }
            modelRow
            if case .failed(let message) = loading { Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        } header: {
            Text(tr("Intelligence artificielle", "Artificial intelligence"))
        } footer: {
            Text(footer).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: preferences.keyAccount) {
            key = ""
            models = []
            loading = .idle
            // L'adresse se tape lettre par lettre : on attend la fin de la frappe.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            hasKey = Keychain.contains(preferences.keyAccount)
            if hasKey || preferences.baseURL?.scheme == "http" { await load() }
        }
    }

    private var footer: String {
        preferences.staysOnThisMac
            ? tr("Tout reste sur ce Mac.", "Everything stays on this Mac.")
            : tr("Ta clé est rangée dans le trousseau du Mac. Les appels sont facturés par ton fournisseur.", "Your key is kept in the Mac's keychain. Your provider bills you for calls.")
    }

    @ViewBuilder private var keyRow: some View {
        if hasKey {
            LabeledContent(tr("Clé", "Key")) {
                HStack {
                    Text(tr("Enregistrée", "Saved")).foregroundStyle(.secondary)
                    Button(tr("Retirer", "Remove")) {
                        Keychain.remove(preferences.keyAccount)
                        hasKey = false
                        models = []
                        model.refreshAI()
                    }
                }
            }
        } else {
            HStack {
                SecureField(tr("Clé", "Key"), text: $key, prompt: Text(preferences.staysOnThisMac ? tr("Facultative", "Optional") : tr("Colle ta clé API", "Paste your API key"))).onSubmit(saveKey)
                Button(tr("Enregistrer", "Save"), action: saveKey).disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || preferences.baseURL == nil)
            }
            if preferences.provider == .anthropic {
                Link(tr("Créer une clé chez Anthropic", "Create a key at Anthropic"), destination: URL(string: "https://platform.claude.com/settings/keys")!)
            }
        }
    }

    private var modelRow: some View {
        LabeledContent(tr("Modèle", "Model")) {
            HStack {
                if loading == .loading { ProgressView().controlSize(.small) }
                Picker(tr("Modèle", "Model"), selection: Binding(get: { preferences.model }, set: { model.preferences.model = $0 })) {
                    Text(tr("Choisir…", "Choose…")).tag(String?.none)
                    if let current = preferences.model, !models.contains(where: { $0.id == current }) { Text(current).tag(String?.some(current)) }
                    ForEach(models) { Text($0.name).tag(String?.some($0.id)) }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(models.isEmpty && preferences.model == nil)
            }
        }
    }

    private func saveKey() {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, preferences.baseURL != nil else { return }
        do { try Keychain.save(value, for: preferences.keyAccount) } catch { loading = .failed(error.localizedDescription); return }
        key = ""
        hasKey = true
        model.refreshAI()
        Task { await load() }
    }

    private func load() async {
        loading = .loading
        let current = preferences
        do {
            let client = try await Task.detached { try AIClient.current(current, requiresModel: false) }.value
            let found = try await client.models()
            guard current.keyAccount == preferences.keyAccount else { return }
            models = found
            loading = found.isEmpty ? .failed(tr("Aucun modèle trouvé.", "No models found.")) : .idle
        } catch is CancellationError { loading = .idle
        } catch { if current.keyAccount == preferences.keyAccount { loading = .failed(error.localizedDescription) } }
    }
}

private struct LanguagePicker: View {
    @Environment(AppModel.self) private var model
    @State private var languages: [(id: String, name: String)] = []

    var body: some View {
        @Bindable var model = model
        Picker(tr("Langue de dictée", "Dictation language"), selection: $model.preferences.dictationLocale) {
            Text(tr("Celle du Mac", "Same as the Mac")).tag(String?.none)
            ForEach(languages, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
        }
        .task {
            let display = Locale(identifier: Lang.code)
            languages = await Dictation.languages().map { locale in
                let id = locale.identifier(.bcp47)
                return (id, (display.localizedString(forIdentifier: id) ?? id).capitalized(with: display))
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

private struct LoginRow: View {
    @Environment(AppModel.self) private var model
    @State private var isOn = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle(tr("Ouvrir au démarrage du Mac", "Open when the Mac starts"), isOn: $isOn)
            .onChange(of: isOn) { _, wanted in
                guard wanted != (SMAppService.mainApp.status == .enabled) else { return }
                do { if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
                    model.errorMessage = error.localizedDescription
                }
                isOn = SMAppService.mainApp.status == .enabled
            }
    }
}

/// Raccourci de secours, pour les apps sans menu Services.
private struct ShortcutRow: View {
    @Environment(AppModel.self) private var model
    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var isAllowed = TextShortcut.isAllowed

    var body: some View {
        LabeledContent {
            HStack {
                Button(isRecording ? tr("Tape le raccourci…", "Type the shortcut…") : model.preferences.shortcut?.label ?? tr("Choisir…", "Choose…")) {
                    if isRecording { finish() } else { record() }
                }
                if model.preferences.shortcut != nil && !isRecording {
                    IconButton(icon: "x", title: tr("Retirer le raccourci", "Remove the shortcut"), size: 12) { model.preferences.shortcut = nil }
                }
            }
        } label: {
            Text(tr("Raccourci pour le texte sélectionné", "Shortcut for selected text"))
            Text(model.preferences.shortcut != nil && !isAllowed
                ? tr("Il manque l'autorisation Accessibilité, dans Réglages Système > Confidentialité.", "Needs the Accessibility permission, in System Settings > Privacy.")
                : tr("Utile dans les apps où le clic droit ne propose pas tes commandes.", "Useful in apps whose right-click menu doesn't show your commands."))
        }
        .onDisappear(perform: finish)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in isAllowed = TextShortcut.isAllowed }
    }

    private func record() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) { finish(); return nil }
            let flags = event.modifierFlags
            var modifiers = 0, label = ""
            for (flag, carbon, symbol) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] where flags.contains(flag) {
                modifiers |= carbon
                label += symbol
            }
            // Sans ⌘, ⌥ ou ⌃, le raccourci bloquerait la frappe normale.
            guard !flags.isDisjoint(with: [.control, .option, .command]), let key = event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else { return nil }
            model.preferences.shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), label: label + (key == " " ? tr("Espace", "Space") : key))
            finish()
            if !TextShortcut.isAllowed { TextShortcut.askPermission() }
            isAllowed = TextShortcut.isAllowed
            return nil
        }
    }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }
}

private struct AboutMeSection: View {
    @Environment(AppModel.self) private var model
    @State private var text = AboutMe.load()

    var body: some View {
        Section {
            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .frame(height: 110)
                .accessibilityLabel(tr("Contexte personnel", "Personal context"))
                .onChange(of: text) { do { try AboutMe.save(text) } catch { model.errorMessage = error.localizedDescription } }
        } header: {
            Text(tr("Contexte personnel", "Personal context"))
        } footer: {
            Text(tr("Facultatif : ton métier, ton ton, tes outils. Les commandes de texte comme Reprompt s'en servent. Il n'est jamais partagé avec une commande.",
                    "Optional: your job, your tone, your tools. Text commands like Reprompt use it. It's never shared with a command."))
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
