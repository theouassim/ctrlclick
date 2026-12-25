import AppKit

/// Copie complète du presse-papiers, pour le rendre tel quel.
@MainActor
public struct Clipboard {
    public let board: NSPasteboard
    private let saved: [[NSPasteboard.PasteboardType: Data]]

    public init(_ board: NSPasteboard = .general) {
        self.board = board
        saved = (board.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        }
    }

    public func restore() {
        board.clearContents()
        board.writeObjects(saved.filter { !$0.isEmpty }.map { content in
            let item = NSPasteboardItem()
            for (type, data) in content { item.setData(data, forType: type) }
            return item
        })
    }

    public func put(_ text: String, isTemporary: Bool) {
        board.clearContents()
        board.setString(text, forType: .string)
        // Convention suivie par les gestionnaires de presse-papiers : ne pas garder ce passage.
        if isTemporary { board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) }
    }
}
