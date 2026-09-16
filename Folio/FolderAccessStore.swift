import Foundation

/// Restores user-selected folders and keeps their security scopes alive while Folio is open.
@MainActor
final class FolderAccessStore {
    private struct SavedFolder: Codable {
        let id: UUID
        let path: String
        let bookmark: Data
    }

    private let defaults: UserDefaults
    private let storageKey = "folio.workspaceFolders"
    private var records: [SavedFolder] = []
    private var activeURLs: [UUID: URL] = [:]

    /// Creates the bookmark store without claiming access until restoration or selection.
    /// - Parameter defaults: Persistent preference store used for bookmark data.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Resolves each bookmark, renews stale data, and retains successful security scopes.
    /// - Returns: All saved roots, including roots that need the user to grant access again.
    func restore() -> [WorkspaceFolder] {
        records = (try? defaults.data(forKey: storageKey).flatMap { try JSONDecoder().decode([SavedFolder].self, from: $0) }) ?? []
        var restored: [WorkspaceFolder] = []
        var renewed: [SavedFolder] = []

        for record in records {
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: record.bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else {
                restored.append(WorkspaceFolder(id: record.id, url: URL(fileURLWithPath: record.path), permissionAvailable: false))
                renewed.append(record)
                continue
            }

            let accessible = url.startAccessingSecurityScopedResource()
            if accessible {
                activeURLs[record.id] = url
            }
            let bookmark = isStale && accessible
                ? ((try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? record.bookmark)
                : record.bookmark
            renewed.append(SavedFolder(id: record.id, path: url.path, bookmark: bookmark))
            restored.append(WorkspaceFolder(id: record.id, url: url, permissionAvailable: accessible))
        }

        records = renewed
        persist()
        return restored
    }

    /// Saves a folder selected in NSOpenPanel and starts its app-scoped permission.
    /// - Parameter url: Folder URL returned by the native open panel.
    /// - Returns: The existing or newly created workspace root.
    func add(_ url: URL) throws -> WorkspaceFolder {
        let normalized = url.standardizedFileURL
        if let existing = records.first(where: { $0.path == normalized.path }) {
            return try reauthorize(id: existing.id, with: normalized)
        }

        let bookmark = try normalized.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        guard normalized.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        let record = SavedFolder(id: UUID(), path: normalized.path, bookmark: bookmark)
        records.append(record)
        activeURLs[record.id] = normalized
        persist()
        return WorkspaceFolder(id: record.id, url: normalized, permissionAvailable: true)
    }

    /// Replaces a lost bookmark after the user selects its folder again.
    /// - Parameters:
    ///   - id: Saved workspace root to recover.
    ///   - url: Newly authorized URL from NSOpenPanel.
    /// - Returns: The recovered root with its original identity.
    func reauthorize(id: UUID, with url: URL) throws -> WorkspaceFolder {
        let normalized = url.standardizedFileURL
        let bookmark = try normalized.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        guard normalized.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        activeURLs[id]?.stopAccessingSecurityScopedResource()
        activeURLs[id] = normalized
        records.removeAll { $0.id == id }
        records.append(SavedFolder(id: id, path: normalized.path, bookmark: bookmark))
        persist()
        return WorkspaceFolder(id: id, url: normalized, permissionAvailable: true)
    }

    /// Removes Folio's saved permission without touching the folder or its files.
    /// - Parameter id: Identity of the workspace root to forget.
    func remove(id: UUID) {
        activeURLs.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
        records.removeAll { $0.id == id }
        persist()
    }

    /// Writes the current bookmark set as one atomic UserDefaults value.
    private func persist() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: storageKey)
    }

    /// Releases all security scopes when the store is destroyed.
    deinit {
        for url in activeURLs.values {
            url.stopAccessingSecurityScopedResource()
        }
    }
}
