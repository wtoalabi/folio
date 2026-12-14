import AppKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Lays out Folio's folder sidebar, browser toolbar, content, and status footer.
struct ContentView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: FolioPreferences
    @FocusState private var searchHasFocus: Bool
    @State private var proposedFilename = ""

    var body: some View {
        NavigationSplitView {
            List {
                Section("Workspace") {
                    ForEach(workspace.folders) { folder in
                        if let tree = workspace.sidebarTrees.first(where: { $0.id == folder.path }) {
                            SidebarFolderRow(node: tree, root: folder)
                        } else {
                            Label(folder.name, systemImage: "folder.badge.questionmark")
                                .foregroundStyle(.secondary)
                                .contextMenu {
                                    Button("Restore Permission…") {
                                        Task { await workspace.promptToReauthorize(folder) }
                                    }
                                    Button("Remove from Workspace") {
                                        Task { await workspace.removeFolder(folder) }
                                    }
                                }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 320)
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await workspace.promptToAddFolders() }
                } label: {
                    Label("Add Folder", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(12)
            }
        } detail: {
            VStack(spacing: 0) {
                browser
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
                        guard let path = workspace.selectedFolderPath else { return false }
                        return workspace.acceptDrop(providers, into: path)
                    }
                Divider()
                footer
            }
            .toolbar {
                if workspace.viewingAssetID == nil {
                    ToolbarItemGroup {
                        Button { workspace.goBack() } label: { Image(systemName: "chevron.left") }
                            .disabled(!workspace.canGoBack)
                            .help("Back")
                        Button { workspace.goForward() } label: { Image(systemName: "chevron.right") }
                            .disabled(!workspace.canGoForward)
                            .help("Forward")
                        Button {
                            Task { await workspace.promptToAddFolders() }
                        } label: { Image(systemName: "folder.badge.plus") }
                        .help("Add Folder")
                    }
                    ToolbarItemGroup {
                        Picker("View", selection: $workspace.viewMode) {
                            ForEach(FolioViewMode.allCases) { mode in
                                Image(systemName: mode.symbol).tag(mode).help(mode.title)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 150)

                        Menu {
                            ForEach(MediaSortField.allCases) { field in
                                Button(field.title) {
                                    if workspace.sortField == field {
                                        workspace.sortsAscending.toggle()
                                    } else {
                                        workspace.sortField = field
                                        workspace.sortsAscending = true
                                    }
                                }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }
                        .help("Sort Media")
                    }
                    ToolbarItemGroup {
                        if workspace.viewMode == .gallery {
                            Slider(value: $preferences.thumbnailSize, in: 100...300)
                                .frame(width: 110)
                                .help("Thumbnail Size")
                        }
                        TextField("Search", text: $workspace.searchText)
                            .textFieldStyle(.roundedBorder)
                            .focused($searchHasFocus)
                            .frame(width: 190)
                        Picker("Scope", selection: $workspace.searchScope) {
                            ForEach(SearchScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)
                    }
                }
            }
        }
        .navigationTitle(workspace.currentFolder?.name ?? "Folio")
        .alert(item: $workspace.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK")))
        }
        .alert("Rename File", isPresented: $workspace.asksToRename) {
            TextField("Filename", text: $proposedFilename)
            Button("Rename") {
                Task { await workspace.renameSelected(to: proposedFilename) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose a new filename. Folio keeps the current extension if you omit one.")
        }
        .confirmationDialog("Move selected files to Trash?", isPresented: $workspace.asksToTrash) {
            Button("Move to Trash", role: .destructive) {
                Task { await workspace.trashSelected() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can restore the files from the macOS Trash.")
        }
        .quickLookPreview($workspace.quickLookURL)
        .onAppear {
            workspace.viewMode = preferences.defaultViewMode
        }
        .onChange(of: preferences.defaultViewMode) { _, newValue in
            workspace.viewMode = newValue
        }
        .onChange(of: preferences.recursiveScanning) { _, newValue in
            Task { await workspace.applyPreferences(recursive: newValue, remember: preferences.remembersLastFolder) }
        }
        .onChange(of: preferences.remembersLastFolder) { _, newValue in
            Task { await workspace.applyPreferences(recursive: preferences.recursiveScanning, remember: newValue) }
        }
        .onChange(of: workspace.asksToRename) { _, presented in
            if presented { proposedFilename = workspace.selectedAsset?.filename ?? "" }
        }
        .onChange(of: workspace.searchFocusRequest) { _, _ in
            searchHasFocus = true
        }
    }

    @ViewBuilder
    private var browser: some View {
        if workspace.viewingAssetID != nil {
            MediaViewerView()
        } else if workspace.folders.isEmpty {
            ContentUnavailableView {
                Label("No Folders Yet", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("Add a folder of images or videos to start browsing in Folio.")
            } actions: {
                Button("Add Folder…") { Task { await workspace.promptToAddFolders() } }
            }
        } else if workspace.currentFolder == nil {
            ContentUnavailableView("Folder Unavailable", systemImage: "folder.badge.questionmark", description: Text("Restore folder permission from the sidebar."))
        } else {
            VStack(spacing: 0) {
                HStack {
                    Picker("Media", selection: $workspace.mediaFilter) {
                        Text("All").tag(MediaKind?.none)
                        Text("Videos (\(workspace.videoCount))").tag(MediaKind?.some(.video))
                        Text("Images (\(workspace.imageCount))").tag(MediaKind?.some(.image))
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Spacer()
                    Toggle("Include Subfolders", isOn: $preferences.recursiveScanning)
                        .toggleStyle(.checkbox)
                        .help("Scan subfolders in all workspace folders")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
                ScrollViewReader { proxy in
                    Group {
                        switch workspace.viewMode {
                        case .gallery: GalleryBrowserView()
                        case .list: ListBrowserView()
                        case .columns: ColumnBrowserView()
                        }
                    }
                    .onAppear {
                        if workspace.selectedCount == 1, let id = workspace.selectedAssetIDs.first {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if workspace.isScanning { ProgressView().controlSize(.small) }
            Text(workspace.statusText)
            Spacer()
            Text(workspace.currentFolder?.url.path ?? "")
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .frame(height: 28)
    }
}

/// Renders one expandable folder row and accepts media drops into that directory.
private struct SidebarFolderRow: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let node: FolderTreeNode
    let root: WorkspaceFolder?

    var body: some View {
        Group {
            if node.children.isEmpty {
                label
            } else {
                DisclosureGroup {
                    ForEach(node.children) { child in
                        SidebarFolderRow(node: child, root: nil)
                    }
                } label: {
                    label
                }
            }
        }
        .contextMenu {
            Button("Open") { workspace.navigate(to: node.id) }
            if let root {
                Button("Restore Permission…") {
                    Task { await workspace.promptToReauthorize(root) }
                }
                Button("Remove from Workspace") {
                    Task { await workspace.removeFolder(root) }
                }
            }
        }
    }

    private var label: some View {
        Button {
            workspace.navigate(to: node.id)
        } label: {
            Label(node.directory.name, systemImage: "folder")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .foregroundStyle(workspace.selectedFolderPath == node.id ? Color.accentColor : Color.primary)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: nil) { providers in
            workspace.acceptDrop(providers, into: node.id)
        }
    }
}
