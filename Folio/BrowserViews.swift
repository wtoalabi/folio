import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Exposes the active sort field and direction in both the browser and the open gallery.
/// Changing the field picks its default order. The second menu allows an explicit override.
struct MediaSortControls: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        let field = workspace.mediaSort.field
        HStack(spacing: 6) {
            Picker("Sort by", selection: Binding(
                get: { workspace.mediaSort.field },
                set: { workspace.mediaSort = MediaSort(field: $0) }
            )) {
                ForEach(MediaSortField.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            Picker("Sort order", selection: $workspace.mediaSort.ascending) {
                Text(field.orderTitle(ascending: true)).tag(true)
                Text(field.orderTitle(ascending: false)).tag(false)
            }
            .labelsHidden()
        }
        .pickerStyle(.menu)
        .controlSize(.small)
        .fixedSize()
    }
}

/// Displays the current media set as a responsive, lazy thumbnail grid.
struct GalleryBrowserView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: preferences.thumbnailSize, maximum: preferences.thumbnailSize + 32), spacing: 16)], spacing: 18) {
                ForEach(workspace.visibleAssets) { asset in
                    MediaTile(asset: asset, size: preferences.thumbnailSize)
                }
            }
            .padding(20)
        }
        .overlay {
            if workspace.visibleAssets.isEmpty && !workspace.isScanning {
                ContentUnavailableView("No Matching Media", systemImage: "photo.on.rectangle.angled", description: Text("Try another folder, search or media filter."))
            }
        }
    }
}

/// Shows one thumbnail and optional filename with standard macOS multi-selection.
private struct MediaTile: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences
    let asset: MediaAsset
    let size: Double

    var body: some View {
        VStack(spacing: 7) {
            MediaThumbnail(asset: asset, size: size)
                .frame(width: size, height: size)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            if preferences.showsFilenames {
                MediaName(asset: asset, centered: true)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .frame(width: size)
                if let sortDetail {
                    Text(sortDetail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(width: size)
                }
            }
        }
        .padding(5)
        .background(workspace.selectedAssetIDs.contains(asset.id) ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .modifier(MediaInteraction(asset: asset))
        .accessibilityLabel(asset.filename)
    }

    /// Surfaces the metadata used to order the grid without repeating the filename,
    /// folder, file extension or playback duration already shown on each tile.
    private var sortDetail: String? {
        switch workspace.mediaSort.field {
        case .dateModified: return asset.modifiedLabel
        case .dateCreated: return asset.createdLabel
        case .fileSize: return asset.fileSizeLabel
        case .dimensions: return asset.kind == .audio ? nil : asset.dimensionsLabel
        case .duration, .name, .folder, .fileType: return nil
        }
    }
}

/// Displays sortable media metadata in compact, lazily created rows.
struct ListBrowserView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        let showsDuration = workspace.mediaFilter != .image && (workspace.videoCount > 0 || workspace.audioCount > 0)
        let showsDimensions = workspace.mediaFilter != .audio
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(workspace.visibleAssets) { asset in
                        HStack(spacing: 0) {
                            HStack(spacing: 9) {
                                MediaThumbnail(asset: asset, size: 36)
                                MediaName(asset: asset)
                            }
                            .frame(width: 280, alignment: .leading)
                            Text(asset.modifiedLabel).frame(width: 195, alignment: .leading)
                            Text(asset.fileSizeLabel).frame(width: 100, alignment: .leading)
                            Text(asset.createdLabel).frame(width: 195, alignment: .leading)
                            if showsDuration {
                                Text(asset.durationLabel ?? "—").monospacedDigit().frame(width: 85, alignment: .leading)
                            }
                            if showsDimensions {
                                Text(asset.dimensionsLabel).frame(width: 120, alignment: .leading)
                            }
                            Text(asset.fileType).frame(width: 80, alignment: .leading)
                        }
                        .font(.callout)
                        .frame(height: 48)
                        .padding(.horizontal, 10)
                        .background(workspace.selectedAssetIDs.contains(asset.id) ? Color.accentColor.opacity(0.2) : .clear)
                        .modifier(MediaInteraction(asset: asset))
                        Divider()
                    }
                } header: {
                    HStack(spacing: 0) {
                        SortHeader("Filename", field: .name, width: 280)
                        SortHeader("Date Modified", field: .dateModified, width: 195)
                        SortHeader("File Size", field: .fileSize, width: 100)
                        SortHeader("Date Created", field: .dateCreated, width: 195)
                        if showsDuration {
                            SortHeader("Duration", field: .duration, width: 85)
                        }
                        if showsDimensions {
                            SortHeader("Dimensions", field: .dimensions, width: 120)
                        }
                        SortHeader("Type", field: .fileType, width: 80)
                    }
                    .padding(.horizontal, 10)
                    .background(.bar)
                }
            }
        }
        .overlay {
            if workspace.visibleAssets.isEmpty && !workspace.isScanning {
                ContentUnavailableView("No Matching Media", systemImage: "photo.on.rectangle.angled", description: Text("Try another folder, search or media filter."))
            }
        }
    }
}

/// Makes one list column sortable with a visible direction indicator.
private struct SortHeader: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let title: String
    let field: MediaSortField
    let width: CGFloat

    /// Stores a title, sort field, and fixed list-column width.
    /// - Parameters:
    ///   - title: Visible column label.
    ///   - field: Metadata sort key.
    ///   - width: Column width in points.
    init(_ title: String, field: MediaSortField, width: CGFloat) {
        self.title = title
        self.field = field
        self.width = width
    }

    var body: some View {
        Button {
            if workspace.mediaSort.field == field {
                workspace.mediaSort.ascending.toggle()
            } else {
                workspace.mediaSort = MediaSort(field: field)
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if workspace.mediaSort.field == field {
                    Image(systemName: workspace.mediaSort.ascending ? "chevron.up" : "chevron.down")
                }
                Spacer()
            }
            .font(.caption.weight(.semibold))
            .frame(width: width, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Presents folder levels, media files, and selection details side by side.
struct ColumnBrowserView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                if workspace.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ForEach(workspace.columnPaths(), id: \.self) { path in
                        FolderColumn(path: path)
                        Divider()
                    }
                } else {
                    FolderColumn(path: nil)
                    Divider()
                }
                MediaPreviewColumn()
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Lists one directory's child folders and media for Finder-style navigation.
private struct FolderColumn: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let path: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(path.map(workspace.childDirectories(of:)) ?? []) { directory in
                    Button {
                        workspace.navigate(to: directory.id)
                    } label: {
                        HStack {
                            Label(directory.name, systemImage: "folder")
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding(7)
                        .background(workspace.selectedFolderPath == directory.id ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
                        workspace.acceptDrop(providers, into: directory.id)
                    }
                }
                ForEach(path.map(workspace.columnAssets(in:)) ?? workspace.visibleAssets) { asset in
                    HStack(spacing: 8) {
                        MediaThumbnail(asset: asset, size: 28)
                            .frame(width: 28, height: 28)
                        MediaName(asset: asset)
                        Spacer()
                    }
                    .padding(5)
                    .background(workspace.selectedAssetIDs.contains(asset.id) ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .modifier(MediaInteraction(asset: asset))
                }
            }
            .padding(8)
        }
        .frame(width: path == nil ? 290 : 240)
    }
}

/// Shows a larger Quick Look preview and basic metadata for the selected file.
private struct MediaPreviewColumn: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset = workspace.selectedAsset {
                MediaThumbnail(asset: asset, size: 280)
                    .frame(maxWidth: .infinity)
                    .frame(height: 280)
                Text(asset.filename).font(.headline).lineLimit(2)
                Divider()
                if let duration = asset.durationLabel {
                    LabeledContent("Duration", value: duration)
                }
                if asset.kind != .audio {
                    LabeledContent("Dimensions", value: asset.dimensionsLabel)
                }
                LabeledContent("File Size", value: asset.fileSizeLabel)
                LabeledContent("Type", value: asset.fileType)
                LabeledContent("Created", value: asset.createdLabel)
                LabeledContent("Modified", value: asset.modifiedLabel)
                Button(asset.kind.openTitle) { workspace.open(asset) }
                Spacer()
            } else {
                ContentUnavailableView("Select a File", systemImage: "photo.on.rectangle.angled", description: Text("Choose a file to see its details."))
            }
        }
        .padding(20)
        .frame(width: 330)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Renders audio clips as waveforms and uses Quick Look for image and video thumbnails.
struct MediaThumbnail: View {
    let asset: MediaAsset
    let size: Double
    @State private var image: NSImage?

    var body: some View {
        Group {
            if asset.kind == .audio {
                AudioTileArtwork(asset: asset, size: size)
            } else if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: asset.kind == .video ? "film" : "photo")
                    .font(.system(size: min(size * 0.25, 38)))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if asset.kind.usesPlayer && (asset.kind != .audio || size >= 56) {
                HStack(spacing: 4) {
                    Image(systemName: "play.fill")
                    if size >= 80, let duration = asset.durationLabel {
                        Text(duration).monospacedDigit()
                    }
                }
                .font(.system(size: size < 56 ? 8 : 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.vertical, size < 56 ? 2 : 4)
                .padding(.horizontal, size < 56 ? 3 : 6)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                .padding(size < 56 ? 1 : 5)
            }
        }
        .task(id: "\(asset.id)|\(asset.modifiedAt?.timeIntervalSince1970 ?? 0)|\(size)") {
            guard asset.kind != .audio else { return }
            let thumbnail = await ThumbnailService.shared.thumbnail(for: asset, pointSize: size)
            guard !Task.isCancelled else { return }
            image = thumbnail
        }
    }
}

/// Shows the relative source directory under nested results to distinguish repeated filenames.
private struct MediaName: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let asset: MediaAsset
    var centered = false

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 2) {
            Text(asset.filename).lineLimit(centered ? 2 : 1)
            if let folder = workspace.selectedFolderPath, asset.parentPath != folder {
                let prefix = folder == "/" ? folder : folder + "/"
                let path = asset.parentPath
                Text(path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

/// Shares file activation, modified selection and drag actions across all browser layouts.
private struct MediaInteraction: ViewModifier {
    @EnvironmentObject private var workspace: WorkspaceModel
    let asset: MediaAsset

    /// Plays a clip on a plain click, keeping image double-clicks and macOS range selection intact.
    /// - Parameter content: A grid tile, table row or column row for the indexed file.
    /// - Returns: The row with consistent pointer, drag, context menu and accessibility actions.
    func body(content: Content) -> some View {
        Group {
            if asset.kind.usesPlayer {
                content.contentShape(Rectangle()).onTapGesture(perform: activate)
            } else {
                content.contentShape(Rectangle())
                    .onTapGesture(count: 2) { workspace.open(asset) }
                    .onTapGesture(perform: activate)
            }
        }
        .onDrag { NSItemProvider(object: asset.url as NSURL) }
        .contextMenu { MediaContextMenu(asset: asset) }
        .help(asset.url.path)
        .accessibilityAction { workspace.open(asset) }
    }

    /// Treats Command and Shift as selection gestures, avoiding accidental playback during file operations.
    private func activate() {
        let flags = NSEvent.modifierFlags
        if asset.kind.usesPlayer && flags.intersection([.command, .shift]).isEmpty {
            workspace.open(asset)
        } else {
            workspace.select(asset, extends: flags.contains(.command), ranges: flags.contains(.shift))
        }
    }
}

/// Provides consistent file actions for thumbnails, list rows, and columns.
struct MediaContextMenu: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences
    let asset: MediaAsset

    var body: some View {
        Button(asset.kind.openTitle) { workspace.open(asset) }
        Button("Quick Look") { prepareSelection(); workspace.quickLookSelected() }
        Menu("Open With") {
            ForEach(workspace.applications(for: asset).prefix(12), id: \.path) { application in
                Button(application.deletingPathExtension().lastPathComponent) {
                    workspace.open(asset, with: application)
                }
            }
            Button("Default App") { workspace.openExternally(asset) }
        }
        Divider()
        Button("Rename…") { prepareSelection(); workspace.requestRename() }
        Button("Duplicate") { prepareSelection(); Task { await workspace.duplicateSelected() } }
        Button("Copy To…") { prepareSelection(); Task { await workspace.promptToTransferSelected(mode: .copy) } }
        Button("Move To…") { prepareSelection(); Task { await workspace.promptToTransferSelected(mode: .move) } }
        Button("Move to Trash", role: .destructive) {
            prepareSelection()
            workspace.requestTrash(confirms: preferences.confirmsTrash)
        }
        Divider()
        Button("Reveal in Finder") { prepareSelection(); workspace.revealSelectedInFinder() }
        Button("Copy File Path") { prepareSelection(); workspace.copySelectedPath() }
    }

    /// Keeps existing multi-selection when the clicked file is already selected.
    private func prepareSelection() {
        if !workspace.selectedAssetIDs.contains(asset.id) { workspace.select(asset) }
    }
}
