import AVFoundation
import SwiftUI

/// Presents a seekable waveform and persistent transport controls for one recording.
/// Time updates stay local to this view so the browser and filmstrip don't redraw every tick.
struct AudioControls: View {
    let asset: MediaAsset
    let playback: GalleryPlayback
    let canStep: Bool
    let step: (Int) -> Void

    @State private var position: TimeInterval = 0
    @State private var duration: TimeInterval = 0
    @State private var preview: TimeInterval?
    @State private var timeObserver: Any?
    @State private var isPlaying = false
    @State private var volume: Float = 1

    var body: some View {
        VStack(spacing: 10) {
            Text(asset.url.deletingPathExtension().lastPathComponent)
                .font(.title2.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(asset.url.deletingLastPathComponent().lastPathComponent)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            timeline
            HStack(spacing: 28) {
                Button { step(-1) } label: { Image(systemName: "backward.end.fill") }
                    .disabled(!canStep)
                    .help("Previous Track (←)")
                Button(action: playback.togglePlayback) {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.accentColor)
                }
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                .help(isPlaying ? "Pause (Space)" : "Play (Space)")
                Button { step(1) } label: { Image(systemName: "forward.end.fill") }
                    .disabled(!canStep)
                    .help("Next Track (→)")
            }
            .font(.title2)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(.secondary)
                    Slider(value: $volume, in: 0...1) { Text("Volume") }
                        .labelsHidden()
                        .frame(width: 90)
                        .onChange(of: volume) { _, level in playback.player.volume = level }
                }
                .controlSize(.small)
            }
        }
        .frame(maxWidth: 650, maxHeight: 310)
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
        .onReceive(playback.player.publisher(for: \.timeControlStatus)) { status in
            isPlaying = status != .paused
        }
        .onAppear {
            let player = playback.player
            volume = player.volume
            duration = asset.duration ?? 0
            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(value: 1, timescale: 20), queue: .main
            ) { [weak player, position = $position, duration = $duration] time in
                if time.isNumeric { position.wrappedValue = max(0, time.seconds) }
                if let length = player?.currentItem?.duration, length.isNumeric, length.seconds > 0 {
                    duration.wrappedValue = length.seconds
                }
            }
        }
        .onDisappear {
            if let timeObserver {
                playback.player.removeTimeObserver(timeObserver)
                self.timeObserver = nil
            }
        }
    }

    /// Highlights elapsed samples and previews the playhead while dragging. Seek only on
    /// release so moving across a compressed recording never queues a seek for every pixel.
    private var timeline: some View {
        let elapsed = preview ?? position
        let fraction = duration > 0 ? min(1, elapsed / duration) : 0
        return VStack(spacing: 4) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                AudioWaveform(asset: asset)
                    .foregroundStyle(LinearGradient(stops: [
                        .init(color: .accentColor, location: fraction),
                        .init(color: .secondary.opacity(0.48), location: fraction)
                    ], startPoint: .leading, endPoint: .trailing))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Color.accentColor)
                            .frame(width: 2)
                            .offset(x: (width - 2) * fraction)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            preview = min(1, max(0, drag.location.x / width)) * duration
                        }
                        .onEnded { drag in
                            seek(to: drag.location.x / width * duration)
                            preview = nil
                        })
            }
            .frame(minHeight: 30, maxHeight: 144)
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue(timeLabel(elapsed))
            .accessibilityAdjustableAction { direction in
                let increment = min(5, duration / 10)
                seek(to: position + (direction == .increment ? increment : -increment))
            }
            HStack {
                Text(timeLabel(elapsed))
                Spacer()
                Text(duration > 0 ? timeLabel(duration) : "—")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    /// Clamps pointer and accessibility input to the current item's actual timeline.
    /// - Parameter seconds: Desired offset from the beginning of this recording.
    private func seek(to seconds: TimeInterval) {
        guard duration > 0 else { return }
        position = min(duration, max(0, seconds))
        playback.player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                             toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Shows tenths of seconds for short takes and hours for long recordings.
    /// - Parameter seconds: Current position or full duration from the player.
    /// - Returns: A localized time for the waveform endpoints and VoiceOver.
    private func timeLabel(_ seconds: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = duration >= 3600
            ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: duration < 10 ? 1 : 0)
        return Duration.seconds(seconds).formatted(.time(pattern: pattern))
    }
}
