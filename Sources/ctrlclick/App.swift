import AppKit
import CtrlClickCore
import SwiftUI

/// Reçoit les fichiers `.ctrlclick` ouverts depuis le Finder. La fenêtre revient si elle était fermée.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: \.isFileURL) else { return }
        AppModel.shared.showWindow()
        AppModel.shared.open(url)
        application.activate()
    }
}

struct CtrlClickApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 560, minHeight: 420)
        }
        .defaultSize(width: 720, height: 520)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(tr("Importer une commande…", "Import a Command…")) { model.picksImport = true }.keyboardShortcut("o")
            }
        }

        Settings { SettingsView().environment(model) }

        MenuBarExtra {
            MenuBarContent().environment(model)
        } label: {
            if let image = Icon.image("mouse-pointer-click") { Image(nsImage: menuBarSize(image)) } else { Text(AppInfo.name) }
        }
    }

    private func menuBarSize(_ image: NSImage) -> NSImage {
        let copy = image.copy() as! NSImage
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }
}

struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(model.commands) { command in
            Toggle(command.name, isOn: Binding(get: { model.isActive(command) }, set: { model.setActive(command, $0) }))
        }
        Divider()
        Button(tr("Ouvrir \(AppInfo.name)", "Open \(AppInfo.name)")) {
            openWindow(id: "main")
            NSApp.activate()
        }
        SettingsLink { Text(tr("Réglages…", "Settings…")) }
        Button(tr("Quitter", "Quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            Group {
                switch model.tab {
                case .commands: HomeView()
                case .library: LibraryView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker(tr("Affichage", "View"), selection: $model.tab) {
                        Text(tr("Mes commandes", "My Commands")).tag(AppModel.Tab.commands)
                        Text(tr("Bibliothèque", "Library")).tag(AppModel.Tab.library)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { openSettings() } label: { Icon(name: "settings", size: 16) }
                        .help(tr("Réglages", "Settings")).accessibilityLabel(tr("Réglages", "Settings"))
                }
            }
            .toolbar(removing: .title)
            .navigationDestination(for: AppModel.Route.self) { route in
                if case .editor(let id) = route, let command = model.command(id) {
                    EditorView(command: command).id(id)
                }
            }
        }
        .alert(tr("Impossible de continuer", "Couldn't continue"), isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(model.errorMessage ?? "") }
        .alert(tr("Connecte d'abord une IA", "Connect an AI first"), isPresented: $model.showsNoAI) {
            Button(tr("Ouvrir les réglages", "Open Settings")) { openSettings() }
            Button(tr("Plus tard", "Later"), role: .cancel) {}
        } message: {
            Text(tr("Il faut une clé API, ou un modèle installé sur ce Mac avec Ollama.", "You need an API key, or a model installed on this Mac with Ollama."))
        }
        .alert(tr("Envoyer à \(model.preferences.destination) ?", "Send to \(model.preferences.destination)?"),
               isPresented: Binding(get: { model.consentRequest != nil }, set: { if !$0 { model.consentRequest = nil } })) {
            if let request = model.consentRequest { Button(tr("Continuer", "Continue")) { model.grantConsent(request) } }
            Button(tr("Annuler", "Cancel"), role: .cancel) {}
        } message: { Text(model.consentMessage) }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .received(let command): ReceivedView(command: command)
            case .share(let command): ShareView(command: command)
            }
        }
        .fileImporter(isPresented: $model.picksImport, allowedContentTypes: [.sharedCommand]) {
            if case .success(let url) = $0 { model.open(url) }
        }
        .onAppear { model.showWindow = { openWindow(id: "main") } }
        #if DEBUG
        .onAppear { if Preview.env["CTRLCLICK_SCREEN"] == "settings" { openSettings() }; Preview.apply(to: model) }
        #endif
    }
}

#if DEBUG
/// Ouvre directement un écran, pour les captures : `CTRLCLICK_SCREEN=library`, `editor:video-framer`, `row:miniature`.
@MainActor enum Preview {
    static let env = ProcessInfo.processInfo.environment
    private static var isApplied = false
    static func apply(to model: AppModel) {
        guard !isApplied else { return }
        isApplied = true
        if let look = env["CTRLCLICK_APPEARANCE"] { NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }
        let parts = (env["CTRLCLICK_SCREEN"] ?? "").split(separator: ":").map(String.init)
        switch parts.first {
        case "library": model.tab = .library
        case "editor": model.path = [.editor(parts[1])]
        case "row": model.expandedID = parts[1]
        case "share": model.sheet = model.command(parts[1]).map { .share($0) }
        case "closed": DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.windows.first { $0.title == AppInfo.name || $0.frame.width >= 560 }?.close() }
        case "added":
            model.open(URL(fileURLWithPath: parts[1]))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if case .received(let command) = model.sheet { model.sheet = nil; model.addReceived(command) } }
        case "received": model.open(URL(fileURLWithPath: parts[1]))
        default: break
        }
        capture()
    }

    /// `CTRLCLICK_CAPTURE=chemin.png` : l'app photographie sa propre fenêtre puis se ferme.
    static func capture() {
        guard let path = env["CTRLCLICK_CAPTURE"] else { return }
        let delay = Double(env["CTRLCLICK_DELAY"] ?? "") ?? 1.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay - 0.6) { NSApp.activate(ignoringOtherApps: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            let window = NSApp.windows.filter { $0.isVisible && $0.frame.height > 60 && (env["CTRLCLICK_SCREEN"] != "settings" || $0.frame.width < 540) }.max { $0.frame.width < $1.frame.width }
            let target = window?.attachedSheet ?? window
            if env["CTRLCLICK_CAPTURE_MODE"] == "draw", let view = target?.contentView?.superview ?? target?.contentView,
               let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                // Écran verrouillé : la fenêtre se dessine elle-même.
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                exit(0)
            }
            if let window = target, let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
               let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1)?.takeRetainedValue(),
               let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }
}
#endif
