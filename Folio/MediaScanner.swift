import AVFoundation
import Foundation
import ImageIO

/// Returns one cancellable snapshot of media metadata and navigable directories.
struct MediaScanResult {
    let assets: [MediaAsset]
    let directories: [FolderDirectory]
    let unreadableFolders: [String]
}

/// Enumerates workspace roots off the main actor and avoids full image decoding.
actor MediaScanner {
    private let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .fileSizeKey,
        .creationDateKey, .contentModificationDateKey
    ]

    /// Scans all authorized roots, retaining directory navigation even in nonrecursive mode.
    /// - Parameters:
    ///   - roots: Security-scoped folders currently open by Folio.
    ///   - recursively: Whether to index assets under every nested directory.
    ///   - focusedPath: Nested directory additionally indexed when recursive scanning is off.
    ///   - previousAssets: Last completed index, used to reuse durations of unchanged clips.
    /// - Returns: Metadata, directory paths, and roots that became unreadable.
    func scan(
        roots: [WorkspaceFolder],
        recursively: Bool,
        focusedPath: String?,
        previousAssets: [MediaAsset]
    ) async -> MediaScanResult {
        let previousClips = Dictionary(uniqueKeysWithValues: previousAssets.lazy
            .filter { $0.kind.usesPlayer && $0.duration != nil }
            .map { ($0.id, $0) })
        var assets: [MediaAsset] = []
        var directories: [FolderDirectory] = []
        var unreadable: [String] = []
        var seenAssets: Set<String> = []
        var seenDirectories: Set<String> = []
        let manager = FileManager.default

        // Parent roots are scanned first so a nested root does not duplicate IDs.
        for root in roots.sorted(by: { $0.path.count < $1.path.count }) where root.permissionAvailable {
            if Task.isCancelled { break }
            guard manager.isReadableFile(atPath: root.path),
                  let enumerator = manager.enumerator(
                    at: root.url,
                    includingPropertiesForKeys: Array(resourceKeys),
                    options: [.skipsHiddenFiles, .skipsPackageDescendants],
                    errorHandler: { url, _ in
                        unreadable.append(url.path)
                        return true
                    }
                  ) else {
                unreadable.append(root.path)
                continue
            }

            if seenDirectories.insert(root.path).inserted {
                directories.append(FolderDirectory(rootID: root.id, url: root.url, parentPath: nil))
            }
            while let url = enumerator.nextObject() as? URL {
                if Task.isCancelled { break }
                guard let values = try? url.resourceValues(forKeys: resourceKeys) else { continue }
                if values.isDirectory == true {
                    if seenDirectories.insert(url.standardizedFileURL.path).inserted {
                        directories.append(FolderDirectory(
                            rootID: root.id,
                            url: url,
                            parentPath: url.deletingLastPathComponent().standardizedFileURL.path
                        ))
                    }
                    continue
                }
                guard values.isRegularFile == true, let kind = MediaKind(url: url) else { continue }
                let parent = url.deletingLastPathComponent().standardizedFileURL.path
                guard recursively || parent == root.path || parent == focusedPath else { continue }
                let path = url.standardizedFileURL.path
                guard seenAssets.insert(path).inserted else { continue }
                let size = values.fileSize.map { Int64($0) }
                let dimensions: (width: Int, height: Int)?
                let duration: TimeInterval?
                if kind == .image {
                    dimensions = Self.dimensions(for: url)
                    duration = nil
                } else if let previous = previousClips[path], let size, previous.fileSize == size,
                          let modified = values.contentModificationDate, previous.modifiedAt == modified {
                    // An edit to one file should not reopen every recording in a large folder.
                    dimensions = previous.pixelWidth.flatMap { width in previous.pixelHeight.map { (width, $0) } }
                    duration = previous.duration
                } else if kind == .audio {
                    dimensions = nil
                    duration = try? await AVURLAsset(url: url).load(.duration).seconds
                } else {
                    (dimensions, duration) = await Self.videoMetadata(for: url)
                }
                assets.append(MediaAsset(
                    id: path,
                    parentPath: parent,
                    rootID: root.id,
                    url: url,
                    kind: kind,
                    fileSize: size,
                    pixelWidth: dimensions?.width,
                    pixelHeight: dimensions?.height,
                    duration: duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
                    createdAt: values.creationDate,
                    modifiedAt: values.contentModificationDate
                ))
            }
        }

        return MediaScanResult(assets: assets, directories: directories, unreadableFolders: unreadable)
    }

    /// Reads track headers without starting playback and accounts for phone camera rotation.
    /// - Parameter url: A local movie within an authorized workspace folder.
    /// - Returns: Available display dimensions and duration. Unreadable movies stay in the browser.
    private static func videoMetadata(for url: URL) async -> ((Int, Int)?, TimeInterval?) {
        let movie = AVURLAsset(url: url)
        let duration = try? await movie.load(.duration).seconds
        guard let track = try? await movie.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else {
            return (nil, duration)
        }
        let bounds = CGRect(origin: .zero, size: size).applying(transform)
        guard let width = Int(exactly: bounds.width.rounded()), width > 0,
              let height = Int(exactly: bounds.height.rounded()), height > 0 else {
            return (nil, duration)
        }
        return ((width, height), duration)
    }

    /// Reads image container properties without creating a bitmap.
    /// - Parameter url: Supported file URL.
    /// - Returns: Pixel size when ImageIO or an SVG viewBox can report one.
    private static func dimensions(for url: URL) -> (width: Int, height: Int)? {
        if url.pathExtension.lowercased() == "svg" {
            return svgDimensions(for: url)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber else {
            return nil
        }
        return (width.intValue, height.intValue)
    }

    /// Extracts numeric SVG width/height or viewBox values from a small header slice.
    /// - Parameter url: SVG file URL.
    /// - Returns: Approximate canvas dimensions, if declared by the document.
    private static func svgDimensions(for url: URL) -> (width: Int, height: Int)? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let header = String(data: data.prefix(16_384), encoding: .utf8) else {
            return nil
        }
        if let width = svgAttribute("width", in: header),
           let height = svgAttribute("height", in: header) {
            return (Int(width), Int(height))
        }
        guard let expression = try? NSRegularExpression(
            pattern: #"\bviewBox\s*=\s*["']\s*[-\d.]+[\s,]+[-\d.]+[\s,]+([\d.]+)[\s,]+([\d.]+)"#,
            options: [.caseInsensitive]
        ), let match = expression.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
           let widthRange = Range(match.range(at: 1), in: header),
           let heightRange = Range(match.range(at: 2), in: header),
           let width = Double(header[widthRange]),
           let height = Double(header[heightRange]) else {
            return nil
        }
        return (Int(width), Int(height))
    }

    /// Finds a positive numeric SVG dimension while ignoring units such as px.
    /// - Parameters:
    ///   - name: SVG attribute name.
    ///   - header: Initial document text.
    /// - Returns: Parsed numeric value when present.
    private static func svgAttribute(_ name: String, in header: String) -> Double? {
        let pattern = "\\b\(name)\\s*=\\s*[\\\"']([0-9]+(?:\\.[0-9]+)?)"
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = expression.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
              let range = Range(match.range(at: 1), in: header) else {
            return nil
        }
        return Double(header[range])
    }
}
