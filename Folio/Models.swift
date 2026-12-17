import Foundation

/// Gives scanning, file transfers and the gallery a single definition of supported media.
enum MediaKind: String {
    case image
    case video
    case audio

    /// Audio and video share single-click playback and a wrapping, same-kind gallery.
    var usesPlayer: Bool { self == .audio || self == .video }

    var openTitle: String {
        switch self {
        case .image: return "Open Image"
        case .video: return "Play Video"
        case .audio: return "Play Audio"
        }
    }

    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "svg", "heic", "tiff", "tif", "bmp", "avif", "apng"
    ]
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "qt", "mpg", "mpeg", "m2v", "3gp", "3g2", "avi",
        "mkv", "webm", "mts", "m2ts", "wmv", "flv"
    ]
    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "m4r", "aac", "wav", "wave", "aiff", "aif", "aifc",
        "flac", "caf", "au", "snd", "amr", "ac3", "eac3", "ogg", "oga", "opus", "wma"
    ]

    /// Classifies a file without decoding it, including movies that may need an external codec.
    /// - Parameter url: Local file being indexed or imported. Unknown extensions return nil.
    init?(url: URL) {
        let ext = url.pathExtension.lowercased()
        if Self.imageExtensions.contains(ext) { self = .image }
        else if Self.videoExtensions.contains(ext) { self = .video }
        else if Self.audioExtensions.contains(ext) { self = .audio }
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

/// Keeps stable paths and media metadata without retaining decoded frames or audio samples.
struct MediaAsset: Identifiable, Hashable {
    let id: String
    let parentPath: String
    let rootID: UUID
    let url: URL
    let kind: MediaKind
    let fileSize: Int64?
    let pixelWidth: Int?
    let pixelHeight: Int?
    let duration: TimeInterval?
    let createdAt: Date?
    let modifiedAt: Date?

    var filename: String { url.lastPathComponent }
    var fileType: String { url.pathExtension.uppercased() }
    var createdLabel: String { createdAt?.formatted(date: .abbreviated, time: .standard) ?? "—" }
    var modifiedLabel: String { modifiedAt?.formatted(date: .abbreviated, time: .standard) ?? "—" }
    var pixelCount: Double? {
        guard let pixelWidth, let pixelHeight, pixelWidth > 0, pixelHeight > 0 else { return nil }
        return Double(pixelWidth) * Double(pixelHeight)
    }
    var durationLabel: String? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        if kind == .audio, duration < 10 {
            return duration < 0.1 ? "<0.1s" : duration.formatted(.number.precision(.fractionLength(1))) + "s"
        }
        return Duration.seconds(duration.rounded(.up)).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
    var dimensionsLabel: String {
        guard let pixelWidth, let pixelHeight else { return "—" }
        return "\(pixelWidth) × \(pixelHeight)"
    }
    var fileSizeLabel: String {
        guard let fileSize else { return "—" }
        return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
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
    case dateModified
    case dateCreated
    case fileSize
    case duration
    case dimensions
    case fileType
    case folder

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
        case .folder: return "Folder"
        }
    }

    /// Text starts in alphabetical order. Dates start with recent files and quantities
    /// start with the largest values, including the longest videos.
    var defaultAscending: Bool {
        switch self {
        case .name, .fileType, .folder: return true
        case .dateCreated, .dateModified, .fileSize, .dimensions, .duration: return false
        }
    }

    /// Describes the direction in terms of the chosen field so its effect is clear.
    /// - Parameter ascending: Whether earlier dates or smaller values come first.
    /// - Returns: The label used by the browser and gallery direction pickers.
    func orderTitle(ascending: Bool) -> String {
        switch self {
        case .name, .fileType, .folder: return ascending ? "A to Z" : "Z to A"
        case .dateCreated, .dateModified: return ascending ? "Oldest First" : "Newest First"
        case .fileSize, .dimensions: return ascending ? "Smallest First" : "Largest First"
        case .duration: return ascending ? "Shortest First" : "Longest First"
        }
    }
}

/// Defines a single ordering for browser results, the open filmstrip and keyboard navigation.
struct MediaSort: Equatable {
    let field: MediaSortField
    var ascending: Bool

    /// Selects the field and its direction together so a change requires only one sort.
    /// - Parameters:
    ///   - field: Metadata to compare before falling back to filename and path.
    ///   - ascending: A saved or explicit direction. New fields use their natural default.
    init(field: MediaSortField, ascending: Bool? = nil) {
        self.field = field
        self.ascending = ascending ?? field.defaultAscending
    }

    /// Compares original metadata at full precision, independent of localized display labels.
    /// Equal values use a natural filename order followed by the path to distinguish nested files.
    /// - Parameters:
    ///   - left: First indexed file.
    ///   - right: Second indexed file.
    /// - Returns: Whether the first file comes before the second for this sort.
    func precedes(_ left: MediaAsset, _ right: MediaAsset) -> Bool {
        let order: ComparisonResult
        switch field {
        case .name: order = .orderedSame
        case .dateCreated: order = compare(left.createdAt, right.createdAt)
        case .dateModified: order = compare(left.modifiedAt, right.modifiedAt)
        case .fileSize: order = compare(left.fileSize, right.fileSize)
        case .duration: order = compare(left.duration, right.duration)
        case .dimensions: order = compare(left.pixelCount, right.pixelCount)
        case .fileType: order = left.fileType.localizedStandardCompare(right.fileType)
        case .folder: order = left.parentPath.localizedStandardCompare(right.parentPath)
        }
        let direction: ComparisonResult = ascending ? .orderedAscending : .orderedDescending
        if order != .orderedSame { return order == direction }
        let nameOrder = left.filename.localizedStandardCompare(right.filename)
        if nameOrder != .orderedSame { return nameOrder == direction }
        return left.id.localizedStandardCompare(right.id) == direction
    }

    /// Orders known values numerically or chronologically. Missing values, such as an
    /// image's duration, always follow the known values even when sorting in reverse.
    /// - Parameters:
    ///   - left: Optional metadata from the first file.
    ///   - right: Optional metadata from the second file.
    /// - Returns: The comparison before applying the selected sort direction.
    private func compare<T: Comparable>(_ left: T?, _ right: T?) -> ComparisonResult {
        switch (left, right) {
        case (nil, nil): return .orderedSame
        case (nil, _): return ascending ? .orderedDescending : .orderedAscending
        case (_, nil): return ascending ? .orderedAscending : .orderedDescending
        case let (left?, right?):
            if left == right { return .orderedSame }
            return left < right ? .orderedAscending : .orderedDescending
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
