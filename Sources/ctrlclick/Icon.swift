import AppKit
import CtrlClickCore
import SwiftUI

/// Icône Lucide, teintée comme du texte.
struct Icon: View {
    let name: String
    var size: CGFloat = 16

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor static func image(_ name: String) -> NSImage? {
        if let image = cache[name] { return image }
        let folder = AppInfo.iconsDirectory
        guard Validator.isValidID(name),
              let image = NSImage(contentsOf: folder.appending(path: "\(name).svg")) ?? NSImage(contentsOf: folder.appending(path: "file.svg"))
        else { return nil }
        image.isTemplate = true
        cache[name] = image
        return image
    }

    var body: some View {
        Group {
            if let image = Self.image(name) { Image(nsImage: image).resizable().scaledToFit() } else { Color.clear }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Bouton qui ne montre qu'une icône, avec son nom pour VoiceOver et au survol.
struct IconButton: View {
    let icon: String
    let title: String
    var size: CGFloat = 16
    let action: () -> Void

    var body: some View {
        Button(action: action) { Icon(name: icon, size: size).padding(5).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .help(title)
            .accessibilityLabel(title)
    }
}
