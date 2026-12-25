import CtrlClickCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var composer = Composer()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RequestField(composer: composer, placeholder: tr("Que veux-tu automatiser ?", "What do you want to automate?")) {
                    composer.submit(model) { command in
                        // Enregistrée tout de suite pour ne rien perdre, mais inactive tant qu'elle n'est pas essayée.
                        model.save(command)
                        model.path = [.editor(command.id)]
                    }
                }
                if model.commands.isEmpty { examples } else { rows }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(model.commands) { command in
                CommandRow(command: command, isExpanded: model.expandedID == command.id) {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        model.expandedID = model.expandedID == command.id ? nil : command.id
                    }
                }
            }
        }
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Par exemple", "For example")).font(.subheadline).foregroundStyle(.secondary)
            ForEach([tr("Compresse mes vidéos sous 50 Mo", "Compress my videos under 50 MB"),
                     tr("Convertis mes photos en JPG", "Convert my photos to JPG"),
                     tr("Réunis ces PDF en un seul", "Merge these PDFs into one")], id: \.self) { example in
                Button(example) { composer.text = example }.buttonStyle(.link)
            }
        }
    }
}

struct CommandRow: View {
    @Environment(AppModel.self) private var model
    let command: Command
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var isHovered = false
    @State private var confirmsDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Button(action: toggle) {
                    HStack(spacing: 14) {
                        Icon(name: command.manifest.icon, size: 18).foregroundStyle(.secondary).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(command.name)
                            Text(command.acceptsLabel).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isExpanded ? tr("Replie le détail", "Collapses the details") : tr("Montre le détail", "Shows the details"))

                Toggle(tr("Dans le clic droit", "In the right-click menu"), isOn: Binding(get: { model.isActive(command) }, set: { model.setActive(command, $0) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help(model.needsAI(command) ? tr("Demande une IA, à connecter dans les réglages", "Needs an AI, connected in Settings") : tr("Afficher dans le clic droit", "Show in the right-click menu"))
            }
            .padding(.vertical, 9)
            if isExpanded { details.transition(.opacity) }
        }
        .padding(.horizontal, 14)
        .background(isExpanded || isHovered ? AnyShapeStyle(.quaternary.opacity(isExpanded ? 0.45 : 0.3)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovered = $0 }
        .contextMenu { menu }
        .confirmationDialog(tr("Supprimer « \(command.name) » ?", "Delete “\(command.name)”?"), isPresented: $confirmsDelete) {
            Button(tr("Placer dans la corbeille", "Move to Trash"), role: .destructive) { model.delete(command) }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(command.summary)
                Text(command.permissionsLabel).foregroundStyle(.secondary)
                if model.needsAI(command) {
                    Text(tr("Demande une IA, à connecter dans les réglages.", "Needs an AI, connected in Settings.")).foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("Essayer", "Try It")) { model.path = [.editor(command.id)] }
                Button(tr("Partager…", "Share…")) { model.sheet = .share(command) }
            }
            .controlSize(.small)
        }
        .padding(.leading, 36)
        .padding(.bottom, 14)
    }

    @ViewBuilder private var menu: some View {
        Button { model.path = [.editor(command.id)] } label: { Label { Text(tr("Modifier…", "Edit…")) } icon: { menuIcon("pencil") } }
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command.body, forType: .string)
        } label: { Label { Text(tr("Copier le code", "Copy Code")) } icon: { menuIcon("code") } }
        Button { model.sheet = .share(command) } label: { Label { Text(tr("Partager…", "Share…")) } icon: { menuIcon("share") } }
        Divider()
        Button(role: .destructive) { confirmsDelete = true } label: { Label { Text(tr("Supprimer…", "Delete…")) } icon: { menuIcon("trash-2") } }
    }

    private func menuIcon(_ name: String) -> Image {
        guard let copy = Icon.image(name)?.copy() as? NSImage else { return Image(systemName: "circle") }
        copy.size = NSSize(width: 14, height: 14)
        return Image(nsImage: copy)
    }
}
