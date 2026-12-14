import SwiftUI

/// Adds native macOS menu actions and the requested keyboard shortcuts.
struct FolioCommands: Commands {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var preferences: FolioPreferences

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Folder…") {
                Task { await workspace.promptToAddFolders() }
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandMenu("Go") {
            Button("Back") { workspace.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!workspace.canGoBack)
            Button("Forward") { workspace.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!workspace.canGoForward)
            Divider()
            Button("Previous Item") { workspace.stepGallery(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(workspace.viewingAssetID == nil)
            Button("Next Item") { workspace.stepGallery(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(workspace.viewingAssetID == nil)
        }

        CommandMenu("Media") {
            Button("Quick Look") { workspace.quickLookSelected() }
                .disabled(workspace.selectedAssetIDs.isEmpty)
            Button("Rename…") { workspace.requestRename() }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(workspace.selectedAssetIDs.count != 1)
            Button("Duplicate") { Task { await workspace.duplicateSelected() } }
                .disabled(workspace.selectedAssetIDs.isEmpty)
            Button("Copy To…") { Task { await workspace.promptToTransferSelected(mode: .copy) } }
                .disabled(workspace.selectedAssetIDs.isEmpty)
            Button("Move To…") { Task { await workspace.promptToTransferSelected(mode: .move) } }
                .disabled(workspace.selectedAssetIDs.isEmpty)
            Button("Move to Trash") { workspace.requestTrash(confirms: preferences.confirmsTrash) }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(workspace.selectedAssetIDs.isEmpty)
            Divider()
            Button("Reveal in Finder") { workspace.revealSelectedInFinder() }
                .disabled(workspace.selectedAssetIDs.isEmpty)
            Button("Copy File Path") { workspace.copySelectedPath() }
                .disabled(workspace.selectedAssetIDs.isEmpty)
        }

        CommandGroup(after: .toolbar) {
            Button("Gallery") { workspace.viewMode = .gallery }
            Button("List") { workspace.viewMode = .list }
            Button("Columns") { workspace.viewMode = .columns }
            Divider()
            Button("Fit / Actual Size") { workspace.toggleViewerFit() }
                .keyboardShortcut(" ", modifiers: [])
                .disabled(workspace.viewingAsset?.kind != .image)
            Button("Zoom In") { workspace.zoomViewerIn() }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(workspace.viewingAsset?.kind != .image)
            Button("Zoom Out") { workspace.zoomViewerOut() }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(workspace.viewingAsset?.kind != .image)
        }

        CommandMenu("Search") {
            Button("Search Media") { workspace.focusSearch() }
                .keyboardShortcut("f", modifiers: .command)
        }
    }
}
