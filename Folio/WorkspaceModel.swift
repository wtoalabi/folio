import AppKit
import Combine
import UniformTypeIdentifiers

/// Coordinates authorized folders, indexed assets, navigation, and user file actions.
@MainActor
final class WorkspaceModel: ObservableObject {
    @Published private(set) var folders: [WorkspaceFolder] = []
    @Published private(set) var directories: [FolderDirectory] = []
    @Published private(set) var sidebarTrees: [FolderTreeNode] = []
    @Published private(set) var visibleAssets: [MediaAsset] = []
    @Published private(set) var isScanning = false
    @Published private(set) var selectedFolderPath: String?
    @Published var selectedAssetIDs: Set<String> = []
    @Published var viewingAssetID: String?
    @Published var quickLookURL: URL?
    @Published var viewerFitsWindow = true
    @Published var viewerZoom = 1.0
    @Published var viewMode: FolioViewMode = .gallery
    @Published var searchText = "" { didSet { rebuildVisibleAssets() } }
    @Published var searchScope: SearchScope = .currentFolder { didSet { rebuildVisibleAssets() } }
    @Published var sortField: MediaSortField = .name { didSet { rebuildVisibleAssets() } }
    @Published var sortsAscending = true { didSet { rebuildVisibleAssets() } }
    @Published var alert: FolioAlert?
    @Published var asksToTrash = false
    @Published var asksToRename = false
    @Published var searchFocusRequest = 0

    private let accessStore = FolderAccessStore()
    private let scanner = MediaScanner()
    private let watcher = FileSystemWatcher()
    private let fileOperations = FileOperationService()
    private var scanTask: Task<MediaScanResult, Never>?
    private var debounceTask: Task<Void, Never>?
    private var scanGeneration = 0
    private var hasRestored = false
    private var recursiveScanning = true
    private var remembersLastFolder = true
    private var backPaths: [String] = []
    private var forwardPaths: [String] = []
    private var selectionAnchorID: String?
    private var reportedUnreadablePaths: Set<String> = []
    private var assets: [MediaAsset] = []
    private var matchesByKind: [MediaKind: [MediaAsset]] = [:]
    private var folderFilters = UserDefaults.standard.dictionary(forKey: "folio.folderFilters") as? [String: String] ?? [:]

    var canGoBack: Bool { !backPaths.isEmpty }
    var canGoForward: Bool { !forwardPaths.isEmpty }
    var selectedAsset: MediaAsset? { visibleAssets.first { selectedAssetIDs.contains($0.id) } }
    var viewingAsset: MediaAsset? {
        guard let viewingAssetID else { return nil }
        return visibleAssets.first { $0.id == viewingAssetID }
    }
    var currentFolder: FolderDirectory? { directories.first { $0.id == selectedFolderPath } }
    var selectedCount: Int { selectedAssetIDs.count }
    var videoCount: Int { matchesByKind[.video]?.count ?? 0 }
    var imageCount: Int { matchesByKind[.image]?.count ?? 0 }

    /// Remembers explicit filter choices per folder so a video project can reopen on Videos
    /// while other folders keep showing all of their images and movies.
    var mediaFilter: MediaKind? {
        get {
            guard let path = selectedFolderPath, let saved = folderFilters[path] else { return nil }
            return MediaKind(rawValue: saved)
        }
        set {
            guard let path = selectedFolderPath else { return }
            folderFilters[path] = newValue?.rawValue
            UserDefaults.standard.set(folderFilters, forKey: "folio.folderFilters")
            rebuildVisibleAssets()
        }
    }

    /// Keeps keyboard navigation and the filmstrip in the same order, skipping stills
    /// during a movie session even when the browser shows all types together.
    var galleryAssets: [MediaAsset] {
        guard let kind = viewingAsset?.kind else { return [] }
        return matchesByKind[kind] ?? []
    }

    var statusText: String {
        if folders.isEmpty { return "Add a folder to begin" }
        if isScanning { return "Scanning media…" }
        let count = visibleAssets.count
        let noun = mediaFilter?.rawValue ?? "item"
        return "\(count) \(noun)\(count == 1 ? "" : "s") • \(selectedCount) selected"
    }

    /// Restores bookmarks once per app session and indexes authorized roots.
    /// - Parameter recursive: Current preference for nested media indexing.
    func restoreFolders(recursive: Bool) async {
        guard !hasRestored else { return }
        hasRestored = true
        recursiveScanning = recursive
        remembersLastFolder = UserDefaults.standard.object(forKey: "folio.remembersLastFolder") as? Bool ?? true
        folders = accessStore.restore()
        let remembered = remembersLastFolder ? UserDefaults.standard.string(forKey: "folio.lastFolderPath") : nil
        selectedFolderPath = remembered ?? folders.first(where: \.permissionAvailable)?.path
        watchFolders()
        await refresh(recursive: recursive)
        if let missing = folders.first(where: { !$0.permissionAvailable }) {
            alert = FolioAlert(
                title: "Folder Permission Needed",
                message: "Select “\(missing.name)” again from its sidebar menu to restore access."
            )
        }
    }

    /// Refreshes metadata after a preference change, file event, or explicit action.
    /// - Parameter recursive: Whether files below nested directories should be indexed.
    func refresh(recursive: Bool) async {
        recursiveScanning = recursive
        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        isScanning = true
        let roots = folders.filter(\.permissionAvailable)
        let focused = selectedFolderPath
        let task = Task { [scanner] in
            await scanner.scan(roots: roots, recursively: recursive, focusedPath: focused)
        }
        scanTask = task
        let result = await task.value
        guard generation == scanGeneration else { return }
        isScanning = false
        assets = result.assets
        directories = result.directories
        sidebarTrees = buildSidebarTrees()
        if selectedFolderPath == nil || !directories.contains(where: { $0.id == selectedFolderPath }) {
            selectedFolderPath = folders.first(where: \.permissionAvailable)?.path
        }
        if let viewingAssetID, !assets.contains(where: { $0.id == viewingAssetID }) {
            self.viewingAssetID = nil
            alert = FolioAlert(title: "File Unavailable", message: "The file was moved, renamed, or deleted while it was open.")
        }
        rebuildVisibleAssets()
        let newFailures = Set(result.unreadableFolders).subtracting(reportedUnreadablePaths)
        if let first = newFailures.first {
            reportedUnreadablePaths.formUnion(newFailures)
            alert = FolioAlert(title: "Folder Unavailable", message: "Folio could not read \(first). Check the drive or reauthorize the folder.")
        }
    }

    /// Debounces FSEvents so bursts of writes produce a single metadata refresh.
    func scheduleRefresh() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.refresh(recursive: self.recursiveScanning)
            ThumbnailService.shared.clear()
        }
    }

    /// Presents NSOpenPanel and saves every folder the user chooses.
    func promptToAddFolders() async {
        let panel = NSOpenPanel()
        panel.title = "Add Folders to Folio"
        panel.message = "Choose folders with images or videos to keep in your workspace."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        let urls = await openPanelURLs(panel)
        guard !urls.isEmpty else { return }
        for url in urls {
            do {
                let folder = try accessStore.add(url)
                folders.removeAll { $0.id == folder.id }
                folders.append(folder)
                selectedFolderPath = folder.path
            } catch {
                show(error, title: "Could Not Add Folder")
            }
        }
        watchFolders()
        await refresh(recursive: recursiveScanning)
    }

    /// Lets the user replace an expired bookmark with a newly authorized folder URL.
    /// - Parameter folder: Sidebar root whose permission failed.
    func promptToReauthorize(_ folder: WorkspaceFolder) async {
        let panel = NSOpenPanel()
        panel.title = "Restore Folder Permission"
        panel.message = "Select \(folder.name) to restore Folio's access."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = folder.url.deletingLastPathComponent()
        guard let url = await openPanelURLs(panel).first else { return }
        do {
            let recovered = try accessStore.reauthorize(id: folder.id, with: url)
            folders.removeAll { $0.id == folder.id }
            folders.append(recovered)
            selectedFolderPath = recovered.path
            reportedUnreadablePaths.remove(folder.path)
            watchFolders()
            await refresh(recursive: recursiveScanning)
        } catch {
            show(error, title: "Permission Not Restored")
        }
    }

    /// Forgets a root and its assets while leaving all files on disk untouched.
    /// - Parameter folder: Workspace root to remove from Folio.
    func removeFolder(_ folder: WorkspaceFolder) async {
        accessStore.remove(id: folder.id)
        folders.removeAll { $0.id == folder.id }
        backPaths.removeAll { $0 == folder.path || $0.hasPrefix(folder.path + "/") }
        forwardPaths.removeAll { $0 == folder.path || $0.hasPrefix(folder.path + "/") }
        if selectedFolderPath == folder.path || selectedFolderPath?.hasPrefix(folder.path + "/") == true {
            selectedFolderPath = folders.first(where: \.permissionAvailable)?.path
        }
        watchFolders()
        await refresh(recursive: recursiveScanning)
    }

    /// Opens a directory and records the old location in folder navigation history.
    /// - Parameter path: Discovered directory path.
    func navigate(to path: String) {
        guard path != selectedFolderPath else {
            viewingAssetID = nil
            return
        }
        guard directories.contains(where: { $0.id == path }) else { return }
        if let selectedFolderPath { backPaths.append(selectedFolderPath) }
        forwardPaths.removeAll()
        selectFolder(path)
    }

    /// Returns to the previous folder in the navigation history.
    func goBack() {
        guard let path = backPaths.popLast() else { return }
        if let selectedFolderPath { forwardPaths.append(selectedFolderPath) }
        selectFolder(path)
    }

    /// Reopens the next folder in the forward navigation stack.
    func goForward() {
        guard let path = forwardPaths.popLast() else { return }
        if let selectedFolderPath { backPaths.append(selectedFolderPath) }
        selectFolder(path)
    }

    /// Applies command-click and shift-click selection in the current sorted order.
    /// - Parameters:
    ///   - asset: Clicked file.
    ///   - extends: Whether Command is held.
    ///   - ranges: Whether Shift is held.
    func select(_ asset: MediaAsset, extends: Bool = false, ranges: Bool = false) {
        // A file in an ancestor column belongs to that folder's gallery.
        if !visibleAssets.contains(where: { $0.id == asset.id }) {
            navigate(to: asset.parentPath)
        }
        if ranges, let selectionAnchorID,
           let start = visibleAssets.firstIndex(where: { $0.id == selectionAnchorID }),
           let end = visibleAssets.firstIndex(where: { $0.id == asset.id }) {
            selectedAssetIDs.formUnion(visibleAssets[min(start, end)...max(start, end)].map(\.id))
        } else if extends {
            if selectedAssetIDs.contains(asset.id) {
                selectedAssetIDs.remove(asset.id)
            } else {
                selectedAssetIDs.insert(asset.id)
            }
            selectionAnchorID = asset.id
        } else {
            selectedAssetIDs = [asset.id]
            selectionAnchorID = asset.id
        }
    }

    /// Presents the full viewer for a selected file.
    /// - Parameter asset: File to open.
    func open(_ asset: MediaAsset) {
        select(asset)
        viewingAssetID = asset.id
        viewerFitsWindow = true
        viewerZoom = 1
    }

    /// Presents native Quick Look for the first selected file.
    func quickLookSelected() {
        quickLookURL = selectedAsset?.url
    }

    /// Switches the full viewer between fitting and one screen pixel per image pixel.
    func toggleViewerFit() {
        viewerFitsWindow.toggle()
        if !viewerFitsWindow { viewerZoom = 1 }
    }

    /// Fits the entire image inside the viewer without cropping.
    func fitViewer() {
        viewerFitsWindow = true
    }

    /// Displays the image at its unscaled pixel size.
    func actualViewerSize() {
        viewerFitsWindow = false
        viewerZoom = 1
    }

    /// Increases full-viewer magnification within a practical bound.
    func zoomViewerIn() {
        viewerFitsWindow = false
        viewerZoom = min(viewerZoom * 1.25, 8)
    }

    /// Decreases full-viewer magnification without reducing it to zero.
    func zoomViewerOut() {
        viewerFitsWindow = false
        viewerZoom = max(viewerZoom / 1.25, 0.1)
    }

    /// Steps through the active filmstrip without changing folders. Video navigation
    /// wraps at either end so the first clip can also be followed with the left arrow.
    /// - Parameter offset: Minus one for previous or plus one for next.
    func stepGallery(by offset: Int) {
        guard let current = viewingAsset, let sequence = matchesByKind[current.kind],
              sequence.count > 1, let index = sequence.firstIndex(where: { $0.id == current.id }) else { return }
        var next = index + offset
        if current.kind == .video {
            next = (next + sequence.count) % sequence.count
        }
        guard sequence.indices.contains(next) else { return }
        let asset = sequence[next]
        self.viewingAssetID = asset.id
        selectedAssetIDs = [asset.id]
        selectionAnchorID = asset.id
    }

    /// Exposes child directories for a Finder-style column or sidebar row.
    /// - Parameter path: Parent directory path.
    /// - Returns: Direct child directories sorted by localized name.
    func childDirectories(of path: String) -> [FolderDirectory] {
        directories.filter { $0.parentPath == path }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Uses the full browser results in the selected column and avoids repeating
    /// descendants in every ancestor column.
    /// - Parameter path: Directory represented by this column.
    /// - Returns: Sorted files that match the directory's media filter.
    func columnAssets(in path: String) -> [MediaAsset] {
        if path == selectedFolderPath { return visibleAssets }
        let filter = folderFilters[path].flatMap(MediaKind.init(rawValue:))
        return assets.filter { $0.parentPath == path && (filter == nil || $0.kind == filter) }
            .sorted(by: compareAssets)
    }

    /// Builds the root-to-current path used by Finder-style columns.
    /// - Returns: One directory path per visible hierarchy level.
    func columnPaths() -> [String] {
        guard let selectedFolderPath,
              let root = folders.first(where: {
                  selectedFolderPath == $0.path || selectedFolderPath.hasPrefix($0.path + "/")
              }) else { return [] }
        var paths = [selectedFolderPath]
        var cursor = selectedFolderPath
        while cursor != root.path {
            cursor = URL(fileURLWithPath: cursor).deletingLastPathComponent().path
            paths.append(cursor)
        }
        return paths.reversed()
    }

    /// Shows the rename prompt when exactly one file is selected.
    func requestRename() {
        guard selectedAssetIDs.count == 1 else { return }
        asksToRename = true
    }

    /// Applies the rename prompt and refreshes paths after a successful move.
    /// - Parameter name: User-entered filename.
    func renameSelected(to name: String) async {
        guard let asset = selectedAsset else { return }
        do {
            let destination = try await fileOperations.rename(asset.url, to: name)
            selectedAssetIDs = [destination.standardizedFileURL.path]
            if viewingAssetID == asset.id { viewingAssetID = destination.standardizedFileURL.path }
            await refresh(recursive: recursiveScanning)
        } catch {
            show(error, title: "Rename Failed")
        }
    }

    /// Creates copies next to all selected files and refreshes the current directory.
    func duplicateSelected() async {
        let selected = selectedAssets()
        for asset in selected {
            do { _ = try await fileOperations.duplicate(asset.url) }
            catch { show(error, title: "Duplicate Failed"); break }
        }
        await refresh(recursive: recursiveScanning)
    }

    /// Opens a folder chooser before copying or moving selected files.
    /// - Parameter mode: Requested transfer behavior.
    func promptToTransferSelected(mode: MediaTransferMode) async {
        guard !selectedAssetIDs.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.title = mode == .copy ? "Copy Files To" : "Move Files To"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = currentFolder?.url
        guard let folder = await openPanelURLs(panel).first else { return }
        let selected = selectedAssets()
        for asset in selected {
            do {
                _ = try await fileOperations.transfer(asset.url, to: folder, mode: mode)
            } catch {
                show(error, title: mode == .copy ? "Copy Failed" : "Move Failed")
                break
            }
        }
        await refresh(recursive: recursiveScanning)
    }

    /// Requests confirmation or immediately trashes selected files per preferences.
    /// - Parameter confirms: Whether the user enabled the Trash confirmation dialog.
    func requestTrash(confirms: Bool) {
        guard !selectedAssetIDs.isEmpty else { return }
        if confirms { asksToTrash = true }
        else { Task { await trashSelected() } }
    }

    /// Moves every selected file into macOS Trash and refreshes the index.
    func trashSelected() async {
        asksToTrash = false
        for asset in selectedAssets() {
            do { try await fileOperations.trash(asset.url) }
            catch { show(error, title: "Could Not Move to Trash"); break }
        }
        await refresh(recursive: recursiveScanning)
    }

    /// Reveals the first selected file in Finder.
    func revealSelectedInFinder() {
        guard let asset = selectedAsset else { return }
        NSWorkspace.shared.activateFileViewerSelecting([asset.url])
    }

    /// Places the first selected file's full path on the system clipboard.
    func copySelectedPath() {
        guard let asset = selectedAsset else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(asset.url.path, forType: .string)
    }

    /// Opens a file in its default external application.
    /// - Parameter asset: File to hand to Launch Services.
    func openExternally(_ asset: MediaAsset) {
        NSWorkspace.shared.open(asset.url)
    }

    /// Opens a file with a specific installed macOS application.
    /// - Parameters:
    ///   - asset: File to open.
    ///   - application: Application bundle URL chosen from Open With.
    func open(_ asset: MediaAsset, with application: URL) {
        NSWorkspace.shared.open([asset.url], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Lists installed apps that Launch Services reports for the selected file.
    /// - Parameter asset: File whose type determines the application list.
    /// - Returns: Available application bundle URLs.
    func applications(for asset: MediaAsset) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: asset.url)
    }

    /// Accepts file URL providers from Finder or another Folio folder.
    /// - Parameters:
    ///   - providers: Pasteboard file URL providers.
    ///   - targetPath: Destination directory in the workspace.
    /// - Returns: Whether Folio accepted at least one file URL provider.
    func acceptDrop(_ providers: [NSItemProvider], into targetPath: String) -> Bool {
        guard directories.contains(where: { $0.id == targetPath }) else { return false }
        let accepted = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        for provider in accepted {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
                let url: URL?
                if let item = item as? URL { url = item }
                else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let text = item as? String { url = URL(string: text) }
                else { url = nil }
                guard let url else { return }
                Task { @MainActor [weak self] in
                    await self?.importDroppedFile(url, into: targetPath)
                }
            }
        }
        return !accepted.isEmpty
    }

    /// Gives the search field keyboard focus through the main window.
    func focusSearch() {
        searchFocusRequest += 1
    }

    /// Rescans only when the recursive preference changes and updates folder memory.
    /// - Parameters:
    ///   - recursive: New scan setting.
    ///   - remember: Whether to save and restore the visited folder.
    func applyPreferences(recursive: Bool, remember: Bool) async {
        remembersLastFolder = remember
        if !remember { UserDefaults.standard.removeObject(forKey: "folio.lastFolderPath") }
        if recursive != recursiveScanning { await refresh(recursive: recursive) }
    }

    /// Shows one filesystem failure in the main window's native alert.
    /// - Parameters:
    ///   - error: Underlying Cocoa or Folio error.
    ///   - title: Operation-specific alert title.
    private func show(_ error: Error, title: String) {
        alert = FolioAlert(title: title, message: error.localizedDescription)
    }

    /// Uses a native open panel without blocking SwiftUI's actor during selection.
    /// - Parameter panel: Configured folder picker.
    /// - Returns: Selected URLs or an empty array after cancellation.
    private func openPanelURLs(_ panel: NSOpenPanel) async -> [URL] {
        await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.urls : [])
            }
        }
    }

    /// Starts FSEvents for all currently authorized workspace roots.
    private func watchFolders() {
        watcher.start(paths: folders.filter(\.permissionAvailable).map(\.path)) { [weak self] in
            Task { @MainActor [weak self] in self?.scheduleRefresh() }
        }
    }

    /// Updates selection, optional folder memory, and on-demand nonrecursive indexing.
    /// - Parameter path: New current directory path.
    private func selectFolder(_ path: String) {
        selectedFolderPath = path
        viewingAssetID = nil
        selectedAssetIDs.removeAll()
        selectionAnchorID = nil
        if remembersLastFolder { UserDefaults.standard.set(path, forKey: "folio.lastFolderPath") }
        rebuildVisibleAssets()
        if !recursiveScanning { Task { await refresh(recursive: false) } }
    }

    /// Scopes the browser, search counts and gallery to the same sorted results. A directory
    /// boundary prevents sibling folders such as "videos-old" from matching "videos".
    private func rebuildVisibleAssets() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let workspaceSearch = !query.isEmpty && searchScope == .entireWorkspace
        let path = selectedFolderPath ?? ""
        let prefix = path == "/" ? path : path + "/"
        let matches = assets.filter { asset in
            let inScope = workspaceSearch || asset.parentPath == path
                || (recursiveScanning && !path.isEmpty && asset.id.hasPrefix(prefix))
            return inScope && (query.isEmpty || asset.filename.localizedStandardContains(query))
        }.sorted(by: compareAssets)
        matchesByKind = Dictionary(grouping: matches, by: \.kind)
        visibleAssets = mediaFilter.map { matchesByKind[$0] ?? [] } ?? matches

        // Hidden selections must never be renamed, moved or trashed by a later command.
        let visibleIDs = Set(visibleAssets.map(\.id))
        selectedAssetIDs.formIntersection(visibleIDs)
        if let selectionAnchorID, !visibleIDs.contains(selectionAnchorID) { self.selectionAnchorID = nil }
        if let viewingAssetID, !visibleIDs.contains(viewingAssetID) { self.viewingAssetID = nil }
    }

    /// Compares the chosen metadata field with a filename tie-breaker.
    /// - Parameters:
    ///   - left: First file.
    ///   - right: Second file.
    /// - Returns: Whether the first file precedes the second in the current order.
    private func compareAssets(_ left: MediaAsset, _ right: MediaAsset) -> Bool {
        let comparison: ComparisonResult
        switch sortField {
        case .name: comparison = left.filename.localizedStandardCompare(right.filename)
        case .dateCreated: comparison = compare(left.createdAt, right.createdAt)
        case .dateModified: comparison = compare(left.modifiedAt, right.modifiedAt)
        case .fileSize: comparison = compare(left.fileSize, right.fileSize)
        case .fileType: comparison = left.fileType.localizedStandardCompare(right.fileType)
        case .duration: comparison = compare(left.duration ?? 0, right.duration ?? 0)
        case .dimensions:
            comparison = compare(
                (left.pixelWidth ?? 0) * (left.pixelHeight ?? 0),
                (right.pixelWidth ?? 0) * (right.pixelHeight ?? 0)
            )
        }
        var resolved = comparison == .orderedSame
            ? left.filename.localizedStandardCompare(right.filename) : comparison
        if resolved == .orderedSame {
            resolved = left.id.localizedStandardCompare(right.id)
        }
        return sortsAscending ? resolved == .orderedAscending : resolved == .orderedDescending
    }

    /// Compares optional dates with missing metadata placed before known dates.
    /// - Parameters:
    ///   - left: First optional date.
    ///   - right: Second optional date.
    /// - Returns: Standard three-way comparison result.
    private func compare(_ left: Date?, _ right: Date?) -> ComparisonResult {
        compare(left?.timeIntervalSince1970 ?? 0, right?.timeIntervalSince1970 ?? 0)
    }

    /// Compares two comparable metadata values without converting to strings.
    /// - Parameters:
    ///   - left: First value.
    ///   - right: Second value.
    /// - Returns: Standard three-way comparison result.
    private func compare<T: Comparable>(_ left: T, _ right: T) -> ComparisonResult {
        if left < right { return .orderedAscending }
        if left > right { return .orderedDescending }
        return .orderedSame
    }

    /// Builds nested sidebar nodes from the scanner's flat directory list.
    /// - Returns: One expandable tree per authorized workspace root.
    private func buildSidebarTrees() -> [FolderTreeNode] {
        let children = Dictionary(grouping: directories.filter { $0.parentPath != nil }, by: { $0.parentPath! })

        /// Recursively attaches children belonging to the given directory.
        /// - Parameter directory: Parent directory metadata.
        /// - Returns: A tree node whose children are sorted by name.
        func node(for directory: FolderDirectory) -> FolderTreeNode {
            let nested = (children[directory.id] ?? [])
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map { node(for: $0) }
            return FolderTreeNode(directory: directory, children: nested)
        }

        return folders.compactMap { root in
            directories.first(where: { $0.id == root.path }).map { node(for: $0) }
        }
    }

    /// Preserves the current visible ordering for multi-file operations.
    /// - Returns: Only selected files that are still visible after filtering.
    private func selectedAssets() -> [MediaAsset] {
        visibleAssets.filter { selectedAssetIDs.contains($0.id) }
    }

    /// Copies Finder files into Folio or moves assets dragged between workspace folders.
    /// - Parameters:
    ///   - source: Dropped file URL.
    ///   - targetPath: Workspace destination path.
    private func importDroppedFile(_ source: URL, into targetPath: String) async {
        let isInternal = folders.contains {
            source.path == $0.path || source.path.hasPrefix($0.path + "/")
        }
        do {
            _ = try await fileOperations.transfer(
                source,
                to: URL(fileURLWithPath: targetPath),
                mode: isInternal ? .move : .copy
            )
            await refresh(recursive: recursiveScanning)
        } catch {
            show(error, title: "Could Not Import File")
        }
    }
}
