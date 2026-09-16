import CoreServices
import Foundation

/// Watches workspace roots through FSEvents and coalesces changes in the model.
final class FileSystemWatcher {
    private let queue = DispatchQueue(label: "app.folio.fsevents")
    private var stream: FSEventStreamRef?
    private var onChange: (() -> Void)?

    /// Replaces the watched root set after a folder is added, removed, or restored.
    /// - Parameters:
    ///   - paths: Authorized root paths.
    ///   - onChange: Called on the watcher queue when any child path changes.
    func start(paths: [String], onChange: @escaping () -> Void) {
        stop()
        guard !paths.isEmpty else { return }
        self.onChange = onChange
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<FileSystemWatcher>.fromOpaque(info).takeUnretainedValue().onChange?()
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
        )
        guard let created = FSEventStreamCreate(
            nil,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.35,
            flags
        ) else { return }
        stream = created
        FSEventStreamSetDispatchQueue(created, queue)
        if !FSEventStreamStart(created) {
            stop()
        }
    }

    /// Stops callbacks and releases the Core Services stream before replacing it.
    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        onChange = nil
    }

    /// Releases the stream if the workspace model is destroyed.
    deinit {
        stop()
    }
}
