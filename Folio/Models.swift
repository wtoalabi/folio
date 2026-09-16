import Foundation

/// Names every image extension accepted by the scanner and import workflow.
enum SupportedImageType {
    static let extensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "svg", "heic", "tiff", "tif", "bmp", "avif", "apng"
    ]

    /// Checks the extension without opening or decoding the file.
    /// - Parameter url: Candidate file URL.
    /// - Returns: Whether Folio can include the file in its workspace.
    static func contains(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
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

/// Carries metadata gathered without decoding full-resolution image pixels.
struct ImageAsset: Identifiable, Hashable {
    let rootID: UUID
    let url: URL
    let fileSize: Int64
    let pixelWidth: Int?
    let pixelHeight: Int?
    let createdAt: Date?
    let modifiedAt: Date?

    var id: String { url.standardizedFileURL.path }
    var filename: String { url.lastPathComponent }
    var parentPath: String { url.deletingLastPathComponent().standardizedFileURL.path }
    var fileType: String { url.pathExtension.uppercased() }
    var dimensionsLabel: String {
        guard let pixelWidth, let pixelHeight else { return "—" }
        return "\(pixelWidth) × \(pixelHeight)"
    }
    var fileSizeLabel: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

/// Identifies Folio's three image browsing layouts.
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
enum ImageSortField: String, CaseIterable, Identifiable {
    case name
    case dateCreated
    case dateModified
    case fileSize
    case fileType
    case dimensions

    var id: String { rawValue }
    var title: String {
        switch self {
        case .name: return "Name"
        case .dateCreated: return "Date Created"
        case .dateModified: return "Date Modified"
        case .fileSize: return "File Size"
        case .fileType: return "File Type"
        case .dimensions: return "Dimensions"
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
