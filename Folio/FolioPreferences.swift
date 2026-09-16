import Foundation

/// Persists the user's browsing defaults and exposes changes to SwiftUI.
@MainActor
final class FolioPreferences: ObservableObject {
    @Published var defaultViewMode: FolioViewMode {
        didSet { defaults.set(defaultViewMode.rawValue, forKey: Keys.viewMode) }
    }
    @Published var thumbnailSize: Double {
        didSet { defaults.set(thumbnailSize, forKey: Keys.thumbnailSize) }
    }
    @Published var recursiveScanning: Bool {
        didSet { defaults.set(recursiveScanning, forKey: Keys.recursiveScanning) }
    }
    @Published var showsFilenames: Bool {
        didSet { defaults.set(showsFilenames, forKey: Keys.showsFilenames) }
    }
    @Published var remembersLastFolder: Bool {
        didSet { defaults.set(remembersLastFolder, forKey: Keys.remembersLastFolder) }
    }
    @Published var confirmsTrash: Bool {
        didSet { defaults.set(confirmsTrash, forKey: Keys.confirmsTrash) }
    }

    private let defaults: UserDefaults

    /// Reads saved values and supplies usable defaults on the first launch.
    /// - Parameter defaults: Preference store, injectable for previews or manual diagnostics.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaultViewMode = FolioViewMode(rawValue: defaults.string(forKey: Keys.viewMode) ?? "") ?? .gallery
        thumbnailSize = defaults.object(forKey: Keys.thumbnailSize) as? Double ?? 170
        recursiveScanning = defaults.object(forKey: Keys.recursiveScanning) as? Bool ?? true
        showsFilenames = defaults.object(forKey: Keys.showsFilenames) as? Bool ?? true
        remembersLastFolder = defaults.object(forKey: Keys.remembersLastFolder) as? Bool ?? true
        confirmsTrash = defaults.object(forKey: Keys.confirmsTrash) as? Bool ?? true
    }

    /// Defines stable UserDefaults keys so future versions can read existing preferences.
    private enum Keys {
        static let viewMode = "folio.defaultViewMode"
        static let thumbnailSize = "folio.thumbnailSize"
        static let recursiveScanning = "folio.recursiveScanning"
        static let showsFilenames = "folio.showsFilenames"
        static let remembersLastFolder = "folio.remembersLastFolder"
        static let confirmsTrash = "folio.confirmsTrash"
    }
}
