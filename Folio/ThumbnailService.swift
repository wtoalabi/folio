import AppKit
import QuickLookThumbnailing

/// Generates small previews asynchronously and reuses them while scrolling.
@MainActor
final class ThumbnailService {
    static let shared = ThumbnailService()

    private let cache = NSCache<NSString, NSImage>()

    /// Caps memory use; Quick Look retains its own disk-backed thumbnail cache.
    private init() {
        cache.countLimit = 500
        cache.totalCostLimit = 256 * 1_024 * 1_024
    }

    /// Returns a thumbnail for a particular file version and requested display size.
    /// - Parameters:
    ///   - asset: Indexed file metadata, including its modification date.
    ///   - pointSize: Side length of the target thumbnail in points.
    /// - Returns: Quick Look's thumbnail or nil when the file cannot be rendered.
    func thumbnail(for asset: ImageAsset, pointSize: CGFloat) async -> NSImage? {
        let key = "\(asset.id)|\(asset.modifiedAt?.timeIntervalSince1970 ?? 0)|\(Int(pointSize))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: asset.url,
            size: CGSize(width: pointSize, height: pointSize),
            scale: scale,
            representationTypes: .all
        )
        let image: NSImage? = await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                continuation.resume(returning: representation?.nsImage)
            }
        }
        if let image {
            let cost = Int(image.size.width * image.size.height * 4)
            cache.setObject(image, forKey: key, cost: cost)
        }
        return image
    }

    /// Evicts old thumbnails after filesystem events or a file operation.
    func clear() {
        cache.removeAllObjects()
    }
}
