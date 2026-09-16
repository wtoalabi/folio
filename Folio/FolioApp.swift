import SwiftUI

/// Creates Folio's single macOS workspace window and owns the long-lived application services.
@main
struct FolioApp: App {
    @StateObject private var preferences = FolioPreferences()
    @StateObject private var workspace = WorkspaceModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(preferences)
                .environmentObject(workspace)
                .frame(minWidth: 900, minHeight: 580)
                .task {
                    await workspace.restoreFolders(recursive: preferences.recursiveScanning)
                }
        }
        .commands {
            FolioCommands(workspace: workspace, preferences: preferences)
        }

        Window("Image Gallery", id: "image-gallery") {
            ImageViewerView()
                .environmentObject(preferences)
                .environmentObject(workspace)
                .frame(minWidth: 720, minHeight: 520)
        }
        .defaultSize(width: 1_050, height: 780)
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView()
                .environmentObject(preferences)
                .environmentObject(workspace)
        }
    }
}
