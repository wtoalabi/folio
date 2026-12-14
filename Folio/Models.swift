import Foundation

/// Gives scanning, file transfers and the gallery a single definition of supported media.
enum MediaKind: String {
    case image
    case video

    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "svg", "heic", "tiff", "tif", "bmp", "avif", "apng"
    ]
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "qt", "mpg", "mpeg", "m2v", "3gp", "3g2", "avi",
        "mkv", "webm", "mts", "m2ts", "wmv", "flv"
    ]

    /// Classifies a file without decoding it, including movies that may need an external codec.
    /// - Parameter url: Local file being indexed or imported. Unknown extensions return nil.
    init?(url: URL) {
        let ext = url.pathExtension.lowercased()
        if Self.imageExtensions.contains(ext) { self = .image }
        else if Self.videoExtensions.contains(ext) { self = .video }
        else { return nil }
    }
}

/// Stores a user-chosen root and whether its saved security scope still works.
struct WorkspaceFolder: Identifiable, Hashable {
    let id: UUID
    let url: URL
    let permissionAvailable: Bool

    var name: String { url.lastPathComponent }
    var path: String { url.standardizedFileURL.path }
}

/// Represents a folder discovered beneath a workspace root, including the root itself.
struct FolderDirectory: Identifiable, Hashable {
    let rootID: UUID
    let url: URL
    let parentPath: String?

    var id: String { url.standardizedFileURL.path }
    var name: String { url.lastPathComponent }
}

/// Keeps stable paths and container metadata for a photo or movie without retaining decoded frames.
struct MediaAsset: Identifiable, Hashable {
    let id: String
    let parentPath: String
    let rootID: UUID
    let url: URL
    let kind: MediaKind
    let fileSize: Int64
    let pixelWidth: Int?
    let pixelHeight: Int?
    let duration: TimeInterval?
    let createdAt: Date?
    let modifiedAt: Date?

    var filename: String { url.lastPathComponent }
    var fileType: String { url.pathExtension.uppercased() }
    var durationLabel: String? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return Duration.seconds(duration.rounded(.up)).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
    var dimensionsLabel: String {
        guard let pixelWidth, let pixelHeight else { return "—" }
        return "\(pixelWidth) × \(pixelHeight)"
    }
    var fileSizeLabel: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

/// Identifies Folio's three media browsing layouts.
enum FolioViewMode: String, CaseIterable, Identifiable {
    case gallery
    case list
    case columns

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .gallery: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .columns: return "rectangle.split.3x1"
        }
    }
}

/// Names the metadata values available for sorting in every browsing layout.
enum MediaSortField: String, CaseIterable, Identifiable {
    case name
    case dateCreated
    case dateModified
    case fileSize
    case fileType
    case dimensions
    case duration

    var id: String { rawValue }
    var title: String {
        switch self {
        case .name: return "Name"
        case .dateCreated: return "Date Created"
        case .dateModified: return "Date Modified"
        case .fileSize: return "File Size"
        case .fileType: return "File Type"
        case .dimensions: return "Dimensions"
        case .duration: return "Duration"
        }
    }
}

/// Limits filename searches to the visible folder or all indexed workspace roots.
enum SearchScope: String, CaseIterable, Identifiable {
    case currentFolder
    case entireWorkspace

    var id: String { rawValue }
    var title: String {
        switch self {
        case .currentFolder: return "Current Folder"
        case .entireWorkspace: return "Entire Workspace"
        }
    }
}

/// Displays an actionable filesystem or image loading failure in the main window.
struct FolioAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Holds one node in the sidebar's expandable directory hierarchy.
struct FolderTreeNode: Identifiable {
    let directory: FolderDirectory
    let children: [FolderTreeNode]

    var id: String { directory.id }
}
