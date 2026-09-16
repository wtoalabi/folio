import SwiftUI

/// Exposes persistent browsing and file-safety preferences in the native Settings scene.
struct SettingsView: View {
    @EnvironmentObject private var preferences: FolioPreferences

    var body: some View {
        Form {
            Picker("Default View", selection: $preferences.defaultViewMode) {
                ForEach(FolioViewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            HStack {
                Text("Thumbnail Size")
                Slider(value: $preferences.thumbnailSize, in: 100...300, step: 10)
                Text("\(Int(preferences.thumbnailSize)) pt")
            }
            Toggle("Scan subfolders recursively", isOn: $preferences.recursiveScanning)
            Toggle("Show filenames below thumbnails", isOn: $preferences.showsFilenames)
            Toggle("Remember last opened folder", isOn: $preferences.remembersLastFolder)
            Toggle("Confirm before moving images to Trash", isOn: $preferences.confirmsTrash)
        }
        .formStyle(.grouped)
        .frame(width: 450)
    }
}
