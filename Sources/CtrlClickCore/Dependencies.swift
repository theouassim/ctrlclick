import Foundation

public struct Dependency: Identifiable, Hashable, Sendable {
    public let tool: String
    public var id: String { tool }
    public var package: String { ["ffprobe": "ffmpeg", "cwebp": "webp", "magick": "imagemagick", "gs": "ghostscript", "pdfunite": "poppler", "pdftotext": "poppler", "pdftoppm": "poppler"][tool] ?? tool }
    public var purpose: String {
        switch package {
        case "ffmpeg": tr("convertit les vidéos et le son", "converts video and audio")
        case "imagemagick": tr("retouche les images", "edits images")
        case "exiftool": tr("lit les informations des photos", "reads photo metadata")
        case "ghostscript", "poppler", "qpdf": tr("travaille sur les PDF", "works with PDFs")
        case "pandoc": tr("convertit les documents", "converts documents")
        case "webp": tr("crée des images WebP", "creates WebP images")
        default: tr("outil utilisé par cette commande", "tool used by this command")
        }
    }

    /// Outils que l'IA peut utiliser en plus de ceux de macOS.
    static let known = ["ffmpeg", "ffprobe", "cwebp", "magick", "exiftool", "gs", "pdfunite", "pdftotext", "pdftoppm", "qpdf", "pandoc"]

    static let directories = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]

    public var isInstalled: Bool {
        Self.directories.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(tool)") }
    }

    public static func missing(for command: Command) -> [Dependency] {
        command.manifest.dependencies.map(Dependency.init).filter { !$0.isInstalled }
    }

    public init(tool: String) { self.tool = tool }
}
