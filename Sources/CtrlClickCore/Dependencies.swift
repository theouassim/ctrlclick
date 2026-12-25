import Foundation

public struct Dependency: Identifiable, Hashable, Sendable {
    public let tool: String
    public var id: String { tool }
    public var package: String { ["ffprobe": "ffmpeg", "cwebp": "webp"][tool] ?? tool }
    public var purpose: String {
        switch package {
        case "ffmpeg": tr("convertit les vidéos et le son", "converts video and audio")
        case "webp": tr("crée des images WebP", "creates WebP images")
        default: tr("outil utilisé par cette commande", "tool used by this command")
        }
    }

    static let directories = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]

    public var isInstalled: Bool {
        Self.directories.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(tool)") }
    }

    public static func missing(for command: Command) -> [Dependency] {
        command.manifest.dependencies.map(Dependency.init).filter { !$0.isInstalled }
    }

    public init(tool: String) { self.tool = tool }
}
