import AppKit
import Carbon.HIToolbox
import CtrlClickCore
import SwiftUI

/// Transforme un texte avec l'IA, en montrant une petite fenêtre pendant l'attente.
@MainActor
final class TextAction {
    private var panel: FloatingPanel?

    func run(_ command: Command, text: String, preferences: Preferences) async throws -> String {
        guard preferences.isReady else { throw AIError.notConfigured }
        guard preferences.hasConsent(for: .text) else { throw AIError.needsConsent }
        let work = Task.detached { try await TextRunner(client: AIClient.current(preferences)).run(command, text: text) }
        let panel = FloatingPanel(WaitingView(title: command.name) { work.cancel() })
        self.panel = panel
        panel.show()
        defer { panel.close(); self.panel = nil }
        return try await work.value
    }
}

struct WaitingView: View {
    let title: String
    let stop: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(title).font(.headline).lineLimit(1)
            Spacer()
            Button(tr("Arrêter", "Stop"), action: stop).controlSize(.small)
        }
        .floatingCard()
    }
}

struct NoticeView: View {
    let message: String
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("Ton texte n'a pas changé", "Your text hasn't changed")).font(.headline)
                Spacer()
                IconButton(icon: "x", title: tr("Fermer", "Close"), size: 13, action: close)
            }
            Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .floatingCard()
        .task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { close() } }
    }
}

/// Secours pour les apps dont le clic droit n'a pas de menu Services :
/// un raccourci copie la sélection, la transforme, la recolle, puis rend le presse-papiers.
@MainActor
final class TextShortcut {
    private weak var model: AppModel?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var isBusy = false
    private var notice: FloatingPanel?
    private let action = TextAction()

    init(model: AppModel) { self.model = model }

    static var isAllowed: Bool { AXIsProcessTrusted() }
    /// Ouvre la demande de macOS. Appelé seulement quand l'utilisateur choisit un raccourci.
    static func askPermission() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    func register(_ shortcut: Shortcut?) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard let shortcut else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                let shortcut = Unmanaged<TextShortcut>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { shortcut.pressed() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x6363_6C6B, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { model?.errorMessage = tr("Ce raccourci est déjà pris par une autre app.", "Another app already uses this shortcut.") }
    }

    private func pressed() {
        guard !isBusy, let model else { return }
        guard Self.isAllowed else { return say(tr("Autorise ctrlclick dans Réglages Système > Confidentialité > Accessibilité.", "Allow ctrlclick in System Settings > Privacy > Accessibility.")) }
        let commands = model.activeTextCommands
        guard let first = commands.first else { return say(tr("Active d'abord une commande de texte.", "Turn on a text command first.")) }
        if commands.count == 1 { return start(first) }
        let menu = NSMenu()
        for command in commands { menu.addItem(ClosureItem(command.name) { [weak self] in self?.start(command) }) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func start(_ command: Command) {
        guard let model else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do { try await replaceSelection(command, model.preferences) } catch is CancellationError {} catch { say(error.localizedDescription) }
        }
    }

    private func replaceSelection(_ command: Command, _ preferences: Preferences) async throws {
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let clipboard = Clipboard()
        await releaseModifiers()
        let before = clipboard.board.changeCount
        press(CGKeyCode(kVK_ANSI_C))
        for _ in 0..<20 where clipboard.board.changeCount == before { try await Task.sleep(for: .milliseconds(50)) }
        guard clipboard.board.changeCount != before, let text = clipboard.board.string(forType: .string), !text.isEmpty else {
            throw EngineError.system(tr("Sélectionne d'abord du texte.", "Select some text first."))
        }
        clipboard.restore()

        let result = try await action.run(command, text: text, preferences: preferences)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app else {
            // L'utilisateur est parti ailleurs : ne rien coller au mauvais endroit.
            clipboard.put(result, isTemporary: false)
            throw EngineError.system(tr("Tu as changé d'app. Le résultat est dans le presse-papiers.", "You switched apps. The result is on the clipboard."))
        }
        let latest = Clipboard()
        latest.put(result, isTemporary: true)
        let mine = latest.board.changeCount
        await releaseModifiers()
        press(CGKeyCode(kVK_ANSI_V))
        try await Task.sleep(for: .milliseconds(600))
        if latest.board.changeCount == mine { latest.restore() }
    }

    /// Les touches du raccourci encore enfoncées fausseraient le ⌘C.
    private func releaseModifiers() async {
        for _ in 0..<40 where !CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskCommand, .maskAlternate, .maskControl, .maskShift]) {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func press(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private func say(_ message: String) {
        notice?.close()
        let panel = FloatingPanel(NoticeView(message: message) { [weak self] in self?.notice?.close(); self?.notice = nil })
        notice = panel
        panel.show()
    }
}

private final class ClosureItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { handler() }
}
