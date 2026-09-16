import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Displays the current image set as a responsive, lazy thumbnail grid.
struct GalleryBrowserView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: preferences.thumbnailSize, maximum: preferences.thumbnailSize + 32), spacing: 16)], spacing: 18) {
                ForEach(workspace.visibleImages) { asset in
                    ImageTile(asset: asset, size: preferences.thumbnailSize)
                }
            }
            .padding(20)
        }
        .overlay {
            if workspace.visibleImages.isEmpty && !workspace.isScanning {
                ContentUnavailableView("No Images", systemImage: "photo", description: Text("This folder or search has no supported images."))
            }
        }
    }
}

/// Shows one thumbnail and optional filename with standard macOS multi-selection.
private struct ImageTile: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences
    let asset: ImageAsset
    let size: Double

    var body: some View {
        VStack(spacing: 7) {
            ImageThumbnail(asset: asset, size: size)
                .frame(width: size, height: size)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            if preferences.showsFilenames {
                Text(asset.filename)
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: size)
            }
        }
        .padding(5)
        .background(workspace.selectedImageIDs.contains(asset.id) ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { workspace.open(asset) }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            workspace.select(asset, extends: flags.contains(.command), ranges: flags.contains(.shift))
        }
        .onDrag { NSItemProvider(object: asset.url as NSURL) }
        .contextMenu { ImageContextMenu(asset: asset) }
        .accessibilityLabel(asset.filename)
    }
}

/// Displays sortable image metadata in compact, lazily created rows.
struct ListBrowserView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(spacing: 0) {
                HStack(spacing: 0) {
                    SortHeader("Filename", field: .name, width: 280)
                    SortHeader("Dimensions", field: .dimensions, width: 120)
                    SortHeader("File Size", field: .fileSize, width: 100)
                    SortHeader("Type", field: .fileType, width: 80)
                    SortHeader("Modified", field: .dateModified, width: 170)
                }
                .background(.bar)
                ForEach(workspace.visibleImages) { asset in
                    HStack(spacing: 0) {
                        HStack(spacing: 9) {
                            ImageThumbnail(asset: asset, size: 36)
                                .frame(width: 36, height: 36)
                            Text(asset.filename).lineLimit(1)
                        }
                        .frame(width: 280, alignment: .leading)
                        Text(asset.dimensionsLabel).frame(width: 120, alignment: .leading)
                        Text(asset.fileSizeLabel).frame(width: 100, alignment: .leading)
                        Text(asset.fileType).frame(width: 80, alignment: .leading)
                        Text(asset.modifiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                            .frame(width: 170, alignment: .leading)
                    }
                    .font(.callout)
                    .frame(height: 48)
                    .padding(.horizontal, 10)
                    .background(workspace.selectedImageIDs.contains(asset.id) ? Color.accentColor.opacity(0.2) : .clear)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { workspace.open(asset) }
                    .onTapGesture {
                        let flags = NSEvent.modifierFlags
                        workspace.select(asset, extends: flags.contains(.command), ranges: flags.contains(.shift))
                    }
                    .onDrag { NSItemProvider(object: asset.url as NSURL) }
                    .contextMenu { ImageContextMenu(asset: asset) }
                    Divider()
                }
            }
            .frame(minWidth: 780, alignment: .leading)
        }
        .overlay {
            if workspace.visibleImages.isEmpty && !workspace.isScanning {
                ContentUnavailableView("No Images", systemImage: "photo", description: Text("This folder or search has no supported images."))
            }
        }
    }
}

/// Makes one list column sortable with a visible direction indicator.
private struct SortHeader: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let title: String
    let field: ImageSortField
    let width: CGFloat

    /// Stores a title, sort field, and fixed list-column width.
    /// - Parameters:
    ///   - title: Visible column label.
    ///   - field: Metadata sort key.
    ///   - width: Column width in points.
    init(_ title: String, field: ImageSortField, width: CGFloat) {
        self.title = title
        self.field = field
        self.width = width
    }

    var body: some View {
        Button {
            if workspace.sortField == field { workspace.sortsAscending.toggle() }
            else { workspace.sortField = field; workspace.sortsAscending = true }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if workspace.sortField == field {
                    Image(systemName: workspace.sortsAscending ? "chevron.up" : "chevron.down")
                }
                Spacer()
            }
            .font(.caption.weight(.semibold))
            .frame(width: width, alignment: .leading)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }
}

/// Presents folder levels, direct images, and selection details side by side.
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
                    SearchResultsColumn()
                    Divider()
                }
                ImagePreviewColumn()
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Shows filename search matches in column mode, including workspace-wide matches.
private struct SearchResultsColumn: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(workspace.visibleImages) { asset in
                    HStack(spacing: 8) {
                        ImageThumbnail(asset: asset, size: 28)
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(asset.filename).lineLimit(1)
                            if workspace.searchScope == .entireWorkspace {
                                Text(asset.parentPath).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(5)
                    .background(workspace.selectedImageIDs.contains(asset.id) ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { workspace.open(asset) }
                    .onTapGesture {
                        let flags = NSEvent.modifierFlags
                        workspace.select(asset, extends: flags.contains(.command), ranges: flags.contains(.shift))
                    }
                    .onDrag { NSItemProvider(object: asset.url as NSURL) }
                    .contextMenu { ImageContextMenu(asset: asset) }
                }
            }
            .padding(8)
        }
        .frame(width: 290)
    }
}

/// Lists one directory's child folders and images for Finder-style navigation.
private struct FolderColumn: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let path: String

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(workspace.childDirectories(of: path)) { directory in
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
                ForEach(workspace.images(in: path)) { asset in
                    HStack(spacing: 8) {
                        ImageThumbnail(asset: asset, size: 28)
                            .frame(width: 28, height: 28)
                        Text(asset.filename).lineLimit(1)
                        Spacer()
                    }
                    .padding(5)
                    .background(workspace.selectedImageIDs.contains(asset.id) ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { workspace.open(asset) }
                    .onTapGesture {
                        let flags = NSEvent.modifierFlags
                        workspace.select(asset, extends: flags.contains(.command), ranges: flags.contains(.shift))
                    }
                    .onDrag { NSItemProvider(object: asset.url as NSURL) }
                    .contextMenu { ImageContextMenu(asset: asset) }
                }
            }
            .padding(8)
        }
        .frame(width: 240)
    }
}

/// Shows a larger Quick Look preview and basic metadata for the selected image.
private struct ImagePreviewColumn: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset = workspace.selectedAsset {
                ImageThumbnail(asset: asset, size: 280)
                    .frame(maxWidth: .infinity)
                    .frame(height: 280)
                Text(asset.filename).font(.headline).lineLimit(2)
                Divider()
                LabeledContent("Dimensions", value: asset.dimensionsLabel)
                LabeledContent("File Size", value: asset.fileSizeLabel)
                LabeledContent("Type", value: asset.fileType)
                LabeledContent("Created", value: asset.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                LabeledContent("Modified", value: asset.modifiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                Button("Open Image") { workspace.open(asset) }
                Spacer()
            } else {
                ContentUnavailableView("Select an Image", systemImage: "photo", description: Text("Choose an image to see its details."))
            }
        }
        .padding(20)
        .frame(width: 330)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Requests Quick Look thumbnails without loading full-size pixels into gallery cells.
struct ImageThumbnail: View {
    let asset: ImageAsset
    let size: Double
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: min(size * 0.25, 38)))
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: "\(asset.id)|\(asset.modifiedAt?.timeIntervalSince1970 ?? 0)|\(size)") {
            image = await ThumbnailService.shared.thumbnail(for: asset, pointSize: size)
        }
    }
}

/// Provides consistent file actions for thumbnails, list rows, and columns.
struct ImageContextMenu: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences
    let asset: ImageAsset

    var body: some View {
        Button("Open") { workspace.open(asset) }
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

    /// Keeps existing multi-selection when the clicked image is already selected.
    private func prepareSelection() {
        if !workspace.selectedImageIDs.contains(asset.id) { workspace.select(asset) }
    }
}
