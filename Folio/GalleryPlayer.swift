import AVKit
import Combine
import SwiftUI

/// Plays one selected clip in the gallery. Video uses AVKit's controls, while audio
/// keeps a waveform and transport controls visible throughout playback.
struct GalleryPlayer: View {
    let asset: MediaAsset
    let canStep: Bool
    let step: (Int) -> Void
    let close: () -> Void
    @StateObject private var playback = GalleryPlayback()

    var body: some View {
        ZStack {
            PlayerSurface(playback: playback, showsVideo: asset.kind == .video, step: step, close: close)
            if playback.failed {
                ContentUnavailableView {
                    Label(asset.kind == .audio ? "Could Not Play Audio" : "Could Not Play Video",
                          systemImage: asset.kind == .audio ? "speaker.slash" : "video.slash")
                } description: {
                    Text("The file may be damaged or use a format this Mac can't play.")
                } actions: {
                    if NSWorkspace.shared.urlForApplication(toOpen: asset.url) != nil {
                        Button("Open in Default App") { NSWorkspace.shared.open(asset.url) }
                    }
                }
                .background(Color(nsColor: .windowBackgroundColor))
            } else if asset.kind == .audio {
                AudioControls(asset: asset, playback: playback, canStep: canStep, step: step)
                    .id(asset.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: asset.url, initial: true) { _, url in
            playback.play(url)
        }
        .onDisappear { playback.stop() }
    }
}

/// Owns the player's lifetime independently of the sort controls, filmstrip and file metadata.
/// Replacing a clip stops the previous one without changing the user's playback volume.
@MainActor
final class GalleryPlayback: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var failed = false
    private var failures: AnyCancellable?

    /// Starts the selected file and reports both load and mid-stream decoding failures.
    /// - Parameter url: Authorized local media URL. Late notifications for earlier clips are ignored.
    func play(_ url: URL) {
        failed = false
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        let interrupted = NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        failures = item.publisher(for: \.status)
            .filter { $0 == .failed }
            .map { _ in () }
            .merge(with: interrupted.map { _ in () })
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] in
                guard let self, let item, player.currentItem === item else { return }
                player.pause()
                failed = true
            }
        player.play()
    }

    /// Pauses or resumes from both the on-screen control and Space. Rewinds a finished
    /// recording first so a second listen requires only a single click.
    func togglePlayback() {
        guard !failed else { return }
        guard player.timeControlStatus == .paused else {
            player.pause()
            return
        }
        if let duration = player.currentItem?.duration, duration.isNumeric, player.currentTime() >= duration {
            player.seek(to: .zero)
        }
        player.play()
    }

    /// Ends playback and releases the current file and observers when the gallery closes.
    func stop() {
        failures = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

/// Attaches gallery shortcuts to the host window. Only movies need a video rendering
/// surface, so audio uses a plain, transparent view beneath its SwiftUI controls.
private struct PlayerSurface: NSViewRepresentable {
    let playback: GalleryPlayback
    let showsVideo: Bool
    let step: (Int) -> Void
    let close: () -> Void

    /// Retains the window's keyboard monitor and the latest actions for the open gallery.
    @MainActor
    final class Coordinator {
        var source: PlayerSurface?
        var keyMonitor: Any?
    }

    /// Gives each mounted player its own keyboard observation lifetime.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Intercepts bare gallery keys before AVKit can seek, without affecting other windows,
    /// text editing or sheets. Arrow keys can include the numeric-pad and function flags.
    func makeNSView(context: Context) -> NSView {
        let view: NSView
        if showsVideo {
            let video = AVPlayerView()
            video.controlsStyle = .inline
            video.player = playback.player
            view = video
        } else {
            view = NSView()
        }
        context.coordinator.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak view, weak coordinator = context.coordinator] event in
            guard let window = view?.window, window.isKeyWindow, event.window === window,
                  window.attachedSheet == nil, !(window.firstResponder is NSTextView),
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                  let source = coordinator?.source else { return event }
            switch event.specialKey {
            case .leftArrow: source.step(-1)
            case .rightArrow: source.step(1)
            case _ where event.charactersIgnoringModifiers == "\u{1b}": source.close()
            default:
                guard event.charactersIgnoringModifiers == " " else { return event }
                if !event.isARepeat { source.playback.togglePlayback() }
            }
            return nil
        }
        return view
    }

    /// Refreshes callbacks without restarting playback when other gallery settings change.
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.source = self
    }

    /// Removes the scoped keyboard monitor and detaches any native video surface.
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.keyMonitor { NSEvent.removeMonitor(monitor) }
        (view as? AVPlayerView)?.player = nil
        coordinator.source = nil
    }
}
