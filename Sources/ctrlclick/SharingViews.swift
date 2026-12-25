import AppKit
import CtrlClickCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Déclaré dans l'Info.plist par `scripts/build-app.sh`.
    static let sharedCommand = UTType(exportedAs: "\(AppInfo.bundleID).command", conformingTo: .json)
}

/// Le nom, ce que fait la commande et son code. Le même contenu pour la bibliothèque, l'envoi et la réception.
struct CommandSheet<Extra: View, Footer: View>: View {
    let command: Command
    let subtitle: String
    @ViewBuilder let extra: Extra
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Icon(name: command.manifest.icon, size: 26).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(command.name).font(.title2.weight(.semibold))
                    Text(subtitle).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(command.summary)
                Text(command.permissionsLabel).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            CodeText(text: .constant(command.body), isEditable: false)
            extra
            HStack { footer }
        }
        .padding(24)
        .frame(width: 560, height: 480)
    }
}

/// Une commande reçue dans un fichier : on montre tout avant de l'ajouter.
struct ReceivedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let command: Command

    var body: some View {
        CommandSheet(command: command, subtitle: tr("Signée « \(command.manifest.author) », sans vérification", "Signed “\(command.manifest.author)”, not verified")) {
            Text(model.isInstalled(command)
                 ? tr("Tu as déjà cette commande.", "You already have this command.")
                 : tr("Ajoute-la seulement si tu fais confiance à la personne qui te l'envoie. Elle restera inactive jusqu'à ton essai.",
                      "Add it only if you trust the person who sent it. It stays off until you try it."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            Spacer()
            Button(model.isInstalled(command) ? tr("Fermer", "Close") : tr("Annuler", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            if !model.isInstalled(command) {
                Button(tr("Ajouter", "Add")) { dismiss(); model.addReceived(command) }.buttonStyle(.borderedProminent)
            }
        }
    }
}

/// Avant d'envoyer : ce qui part, sous quel nom, et ce qui mérite une relecture.
struct ShareView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let command: Command
    @State private var author = ""
    /// Le fichier prêt à partir, réécrit à chaque changement de signature.
    @State private var file: URL?
    @State private var folder: URL?
    @State private var problem: String?

    private var details: [String] { Sharing.personalDetails(in: command) }

    var body: some View {
        CommandSheet(command: command, subtitle: tr("Le fichier contient la commande et ta signature. Ni ta clé, ni tes fichiers.", "The file holds the command and your signature. Not your key or your files.")) {
            VStack(alignment: .leading, spacing: 8) {
                if !details.isEmpty {
                    Label {
                        Text(tr("À relire avant d'envoyer : \(details.prefix(3).joined(separator: ", "))", "Check before sending: \(details.prefix(3).joined(separator: ", "))"))
                            .lineLimit(2).textSelection(.enabled)
                    } icon: { Icon(name: "triangle-alert", size: 14) }
                }
                LabeledContent(tr("Signée par", "Signed by")) {
                    TextField(tr("Ton nom ou un pseudo", "Your name or a nickname"), text: $author).textFieldStyle(.roundedBorder).labelsHidden()
                }
                if let problem, !author.isEmpty { Text(problem).font(.callout).foregroundStyle(.secondary) }
            }
        } footer: {
            if AppInfo.contributionPage != nil {
                Button(tr("Proposer à la bibliothèque…", "Submit to the Library…")) { contribute() }.disabled(file == nil)
            }
            Spacer()
            Button(tr("Fermer", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(tr("Enregistrer…", "Save…")) { save() }.disabled(file == nil)
            if let file {
                ShareLink(item: file) { Text(tr("Envoyer…", "Send…")) }.buttonStyle(.borderedProminent)
            } else {
                Button(tr("Envoyer…", "Send…")) {}.buttonStyle(.borderedProminent).disabled(true)
            }
        }
        .onAppear { author = model.preferences.authorName ?? (command.manifest.author == "local" ? "" : command.manifest.author) }
        .task(id: author) { prepare() }
        .onDisappear {
            if file != nil { model.preferences.authorName = author.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    private var signed: Command? { try? Sharing.signed(command, author: author) }

    private func prepare() {
        do {
            let command = try Sharing.signed(command, author: author)
            let folder = try folder ?? TestFolder.make()
            self.folder = folder
            let url = folder.appending(path: Sharing.fileName(for: command))
            try Sharing.data(for: command).write(to: url)
            file = url
            problem = nil
        } catch { file = nil; problem = error.localizedDescription }
    }

    private func save() {
        guard let signed else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Sharing.fileName(for: signed)
        panel.allowedContentTypes = [.sharedCommand]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Sharing.data(for: signed).write(to: url, options: .atomic); dismiss() } catch { problem = error.localizedDescription }
    }

    /// Prépare le dossier et ouvre le guide. Rien n'est envoyé : la contribution se fait sur GitHub, à la main.
    private func contribute() {
        guard let signed, let page = AppInfo.contributionPage else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = tr("Préparer ici", "Prepare Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        do {
            NSWorkspace.shared.activateFileViewerSelecting([try Sharing.writeContribution(signed, in: directory)])
            NSWorkspace.shared.open(page)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
