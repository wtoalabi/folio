import Foundation
import ImageIO

/// Returns one cancellable snapshot of image metadata and navigable directories.
struct ImageScanResult {
    let images: [ImageAsset]
    let directories: [FolderDirectory]
    let unreadableFolders: [String]
}

/// Enumerates workspace roots off the main actor and avoids full image decoding.
actor ImageScanner {
    private let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .fileSizeKey,
        .creationDateKey, .contentModificationDateKey
    ]

    /// Scans all authorized roots, retaining directory navigation even in nonrecursive mode.
    /// - Parameters:
    ///   - roots: Security-scoped folders currently open by Folio.
    ///   - recursively: Whether to index images under every nested directory.
    ///   - focusedPath: Nested directory additionally indexed when recursive scanning is off.
    /// - Returns: Metadata, directory paths, and roots that became unreadable.
    func scan(
        roots: [WorkspaceFolder],
        recursively: Bool,
        focusedPath: String?
    ) -> ImageScanResult {
        var images: [ImageAsset] = []
        var directories: [FolderDirectory] = []
        var unreadable: [String] = []
        var seenImages: Set<String> = []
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
            for case let url as URL in enumerator {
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
                guard values.isRegularFile == true, SupportedImageType.contains(url) else { continue }
                let parent = url.deletingLastPathComponent().standardizedFileURL.path
                guard recursively || parent == root.path || parent == focusedPath else { continue }
                guard seenImages.insert(url.standardizedFileURL.path).inserted else { continue }
                let dimensions = Self.dimensions(for: url)
                images.append(ImageAsset(
                    rootID: root.id,
                    url: url,
                    fileSize: Int64(values.fileSize ?? 0),
                    pixelWidth: dimensions?.width,
                    pixelHeight: dimensions?.height,
                    createdAt: values.creationDate,
                    modifiedAt: values.contentModificationDate
                ))
            }
        }

        return ImageScanResult(images: images, directories: directories, unreadableFolders: unreadable)
    }

    /// Reads image container properties without creating a bitmap.
    /// - Parameter url: Supported image URL.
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
