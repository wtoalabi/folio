import AVKit
import Combine
import SwiftUI

/// Plays the selected movie in the gallery and keeps navigation available if decoding fails.
struct GalleryVideoPlayer: View {
    let url: URL
    let step: (Int) -> Void
    let close: () -> Void
    @State private var failed = false

    var body: some View {
        InlinePlayer(url: url, step: step, close: close, failed: $failed)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: url) { failed = false }
            .overlay {
                if failed {
                    ContentUnavailableView {
                        Label("Could Not Play Video", systemImage: "video.slash")
                    } description: {
                        Text("The file may be damaged or use a format this Mac can't play.")
                    } actions: {
                        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
                            Button("Open in Default App") { NSWorkspace.shared.open(url) }
                        }
                    }
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
    }
}

/// Hosts AVKit's native playback controls while reserving the gallery shortcuts for Folio.
private struct InlinePlayer: NSViewRepresentable {
    let url: URL
    let step: (Int) -> Void
    let close: () -> Void
    @Binding var failed: Bool

    /// Retains the window's keyboard monitor and the active item's failure subscription.
    @MainActor
    final class Coordinator {
        var source: InlinePlayer?
        var keyMonitor: Any?
        var failures: AnyCancellable?
    }

    /// Gives each mounted player its own keyboard and playback observation lifetime.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Intercepts bare gallery keys before AVKit can seek, without affecting other windows,
    /// text editing or sheets. Arrow keys can include the numeric-pad and function flags.
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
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
                guard event.charactersIgnoringModifiers == " ", let player = view?.player else { return event }
                if !event.isARepeat { source.togglePlayback(player) }
            }
            return nil
        }
        return view
    }

    /// Starts playback once per URL, preserving pause and seek position across SwiftUI redraws.
    /// A late failure from a previous selection must never replace the current movie.
    func updateNSView(_ view: AVPlayerView, context: Context) {
        let coordinator = context.coordinator
        let previousURL = coordinator.source?.url
        coordinator.source = self
        guard previousURL != url else { return }
        view.player?.pause()
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        view.player = player
        let interrupted = NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        coordinator.failures = item.publisher(for: \.status)
            .filter { $0 == .failed }
            .map { _ in () }
            .merge(with: interrupted.map { _ in () })
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak view, weak item] in
                guard let item, view?.player?.currentItem === item else { return }
                view?.player?.pause()
                view?.player = nil
                failed = true
            }
        player.play()
    }

    /// Uses Space to pause, resume or replay a movie whose playhead has reached the end.
    private func togglePlayback(_ player: AVPlayer) {
        guard player.timeControlStatus == .paused else {
            player.pause()
            return
        }
        if let duration = player.currentItem?.duration, duration.isNumeric, player.currentTime() >= duration {
            player.seek(to: .zero)
        }
        player.play()
    }

    /// Ends audio and releases the file, failure observer and keyboard monitor on gallery exit.
    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        if let monitor = coordinator.keyMonitor { NSEvent.removeMonitor(monitor) }
        coordinator.failures = nil
        view.player?.pause()
        view.player?.replaceCurrentItem(with: nil)
        view.player = nil
    }
}
