import AVFoundation
import CtrlClickCore
import ImageIO
import QuickLookThumbnailing
import SwiftUI

/// Ce qu'on montre d'un fichier avant et après : aperçu, poids, dimensions, durée.
struct FileFacts: Identifiable, Equatable {
    let url: URL
    var bytes: Int64 = 0
    var pixels: CGSize?
    var seconds: Double?
    var thumbnail: NSImage?
    var id: URL { url }

    static func read(_ url: URL) async -> FileFacts {
        var facts = FileFacts(url: url)
        facts.bytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = info[kCGImagePropertyPixelWidth] as? CGFloat, let height = info[kCGImagePropertyPixelHeight] as? CGFloat {
            let turned = ((info[kCGImagePropertyOrientation] as? Int) ?? 1) > 4
            facts.pixels = turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        } else {
            let asset = AVURLAsset(url: url)
            if let duration = try? await asset.load(.duration), duration.isNumeric, duration.seconds > 0 { facts.seconds = duration.seconds }
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                let box = CGRect(origin: .zero, size: size).applying(transform)
                facts.pixels = CGSize(width: abs(box.width), height: abs(box.height))
            }
        }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 240, height: 160), scale: 2, representationTypes: .all)
        facts.thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        return facts
    }

    var weight: String { bytes.formatted(.byteCount(style: .file)) }

    var details: String {
        var parts = [weight]
        if let pixels { parts.append("\(Int(pixels.width)) × \(Int(pixels.height))") }
        if let seconds { parts.append(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))) }
        return parts.joined(separator: "  ·  ")
    }
}

struct FileTile: View {
    let title: String
    let facts: FileFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Group {
                if let thumbnail = facts.thumbnail { Image(nsImage: thumbnail).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)) } else { Icon(name: "file", size: 28).foregroundStyle(.tertiary) }
            }
            .frame(maxWidth: .infinity, maxHeight: 118, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(facts.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(facts.details).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .onDrag { NSItemProvider(contentsOf: facts.url) ?? NSItemProvider() }
    }
}
