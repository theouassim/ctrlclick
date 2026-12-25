import CtrlClickCore
import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var category: CommandCategory?
    @State private var detail: Command?

    private var results: [Command] {
        model.libraryCommands.filter { command in
            (category == nil || command.category == category)
                && (search.isEmpty || "\(command.name) \(command.summary)".localizedStandardContains(search))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker(tr("Catégorie", "Category"), selection: $category) {
                    Text(tr("Tout", "All")).tag(CommandCategory?.none)
                    Text(tr("Vidéo", "Video")).tag(CommandCategory?.some(.video))
                    Text(tr("Images", "Images")).tag(CommandCategory?.some(.images))
                    Text(tr("Texte", "Text")).tag(CommandCategory?.some(.text))
                    Text(tr("Fichiers", "Files")).tag(CommandCategory?.some(.files))
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.horizontal, 14)

                if results.isEmpty {
                    Text(search.isEmpty ? tr("Rien ici pour l'instant.", "Nothing here yet.") : tr("Aucune commande pour « \(search) ».", "No commands for “\(search)”."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    VStack(spacing: 2) { ForEach(results) { row($0) } }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .searchable(text: $search, prompt: tr("Rechercher", "Search"))
        .sheet(item: $detail) { LibraryDetail(command: $0) }
    }

    private func row(_ command: Command) -> some View {
        HStack(spacing: 14) {
            Button { detail = command } label: {
                HStack(spacing: 14) {
                    Icon(name: command.manifest.icon, size: 18).foregroundStyle(.secondary).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(command.name)
                        Text(command.summary).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(command.manifest.author).font(.subheadline).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            AddButton(command: command).frame(width: 78, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

struct AddButton: View {
    @Environment(AppModel.self) private var model
    let command: Command

    var body: some View {
        if model.isInstalled(command) {
            Label { Text(tr("Ajoutée", "Added")) } icon: { Icon(name: "check", size: 12) }
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            Button(tr("Ajouter", "Add")) { model.add(command) }.controlSize(.small)
        }
    }
}

struct LibraryDetail: View {
    @Environment(\.dismiss) private var dismiss
    let command: Command

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Icon(name: command.manifest.icon, size: 26).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(command.name).font(.title2.weight(.semibold))
                    Text(tr("Par \(command.manifest.author)", "By \(command.manifest.author)")).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(command.summary)
                Text(command.permissionsLabel).foregroundStyle(.secondary)
            }
            CodeText(text: .constant(command.body), isEditable: false)
            HStack {
                Spacer()
                Button(tr("Fermer", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                AddButton(command: command)
            }
        }
        .padding(24)
        .frame(width: 560, height: 460)
    }
}
