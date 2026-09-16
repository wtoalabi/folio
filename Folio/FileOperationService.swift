import Foundation

/// Chooses whether a transferred image stays at its source or moves to a new folder.
enum ImageTransferMode {
    case copy
    case move
}

/// Describes file conflicts and invalid names without hiding the failed operation.
enum FileOperationFailure: LocalizedError {
    case invalidName
    case destinationExists(String)
    case sameLocation
    case unsupportedFile

    var errorDescription: String? {
        switch self {
        case .invalidName: return "Enter a filename without slashes or colons."
        case .destinationExists(let name): return "“\(name)” already exists in the destination folder."
        case .sameLocation: return "The file is already in that folder."
        case .unsupportedFile: return "Folio can only import supported image files."
        }
    }
}

/// Performs file mutations away from the UI actor and refuses silent overwrites.
actor FileOperationService {
    /// Renames a single image while preserving its current extension when omitted.
    /// - Parameters:
    ///   - source: Existing image URL.
    ///   - proposedName: Name entered by the user.
    /// - Returns: URL of the renamed image.
    func rename(_ source: URL, to proposedName: String) throws -> URL {
        let clean = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("/"), !clean.contains(":") else {
            throw FileOperationFailure.invalidName
        }
        let finalName = URL(fileURLWithPath: clean).pathExtension.isEmpty
            ? "\(clean).\(source.pathExtension)" : clean
        let destination = source.deletingLastPathComponent().appendingPathComponent(finalName)
        if source.standardizedFileURL == destination.standardizedFileURL { return source }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw FileOperationFailure.destinationExists(finalName)
        }
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
    }

    /// Copies an image alongside its source using an available numbered copy name.
    /// - Parameter source: Existing image URL.
    /// - Returns: URL of the created duplicate.
    func duplicate(_ source: URL) throws -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let parent = source.deletingLastPathComponent()
        var sequence = 1
        var destination: URL
        repeat {
            let suffix = sequence == 1 ? " copy" : " copy \(sequence)"
            destination = parent.appendingPathComponent("\(base)\(suffix).\(source.pathExtension)")
            sequence += 1
        } while FileManager.default.fileExists(atPath: destination.path)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    /// Copies or moves a supported image into a user-authorized destination.
    /// - Parameters:
    ///   - source: Image in Folio or a file dragged from Finder.
    ///   - folder: Destination chosen in the workspace or an open panel.
    ///   - mode: Whether to retain or remove the source.
    /// - Returns: URL of the transferred image.
    func transfer(_ source: URL, to folder: URL, mode: ImageTransferMode) throws -> URL {
        guard SupportedImageType.contains(source) else { throw FileOperationFailure.unsupportedFile }
        let sourceAccess = source.startAccessingSecurityScopedResource()
        let folderAccess = folder.startAccessingSecurityScopedResource()
        defer {
            if sourceAccess { source.stopAccessingSecurityScopedResource() }
            if folderAccess { folder.stopAccessingSecurityScopedResource() }
        }
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        guard source.standardizedFileURL != destination.standardizedFileURL else {
            throw FileOperationFailure.sameLocation
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw FileOperationFailure.destinationExists(destination.lastPathComponent)
        }
        switch mode {
        case .copy: try FileManager.default.copyItem(at: source, to: destination)
        case .move: try FileManager.default.moveItem(at: source, to: destination)
        }
        return destination
    }

    /// Sends an image to the system Trash so Finder can restore it.
    /// - Parameter source: Existing image URL.
    func trash(_ source: URL) throws {
        try FileManager.default.trashItem(at: source, resultingItemURL: nil)
    }
}
