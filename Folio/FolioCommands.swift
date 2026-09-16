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
            Button("Previous Image") { workspace.stepImage(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(workspace.viewingImageID == nil)
            Button("Next Image") { workspace.stepImage(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(workspace.viewingImageID == nil)
        }

        CommandMenu("Image") {
            Button("Quick Look") { workspace.quickLookSelected() }
                .disabled(workspace.selectedImageIDs.isEmpty)
            Button("Rename…") { workspace.requestRename() }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(workspace.selectedImageIDs.count != 1)
            Button("Duplicate") { Task { await workspace.duplicateSelected() } }
                .disabled(workspace.selectedImageIDs.isEmpty)
            Button("Copy To…") { Task { await workspace.promptToTransferSelected(mode: .copy) } }
                .disabled(workspace.selectedImageIDs.isEmpty)
            Button("Move To…") { Task { await workspace.promptToTransferSelected(mode: .move) } }
                .disabled(workspace.selectedImageIDs.isEmpty)
            Button("Move to Trash") { workspace.requestTrash(confirms: preferences.confirmsTrash) }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(workspace.selectedImageIDs.isEmpty)
            Divider()
            Button("Reveal in Finder") { workspace.revealSelectedInFinder() }
                .disabled(workspace.selectedImageIDs.isEmpty)
            Button("Copy File Path") { workspace.copySelectedPath() }
                .disabled(workspace.selectedImageIDs.isEmpty)
        }

        CommandGroup(after: .toolbar) {
            Button("Gallery") { workspace.viewMode = .gallery }
            Button("List") { workspace.viewMode = .list }
            Button("Columns") { workspace.viewMode = .columns }
            Divider()
            Button("Fit / Actual Size") { workspace.toggleViewerFit() }
                .keyboardShortcut(" ", modifiers: [])
                .disabled(workspace.viewingImageID == nil)
            Button("Zoom In") { workspace.zoomViewerIn() }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(workspace.viewingImageID == nil)
            Button("Zoom Out") { workspace.zoomViewerOut() }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(workspace.viewingImageID == nil)
        }

        CommandMenu("Search") {
            Button("Search Images") { workspace.focusSearch() }
                .keyboardShortcut("f", modifiers: .command)
        }
    }
}
