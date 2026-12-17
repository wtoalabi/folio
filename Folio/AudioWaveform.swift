import SwiftUI

/// Gives each recording a recognizable waveform, file format and a consistent folder tint.
/// Compact rows use an audio symbol instead of decoding a waveform too small to read.
struct AudioTileArtwork: View {
    let asset: MediaAsset
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: min(size / 8, 9))
                .fill(LinearGradient(
                    colors: [tint, tint.opacity(0.35)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: min(size / 8, 9)))
            if size >= 56 {
                AudioWaveform(asset: asset)
                    .frame(width: size * 0.84, height: size * 0.4)
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .overlay(alignment: .topLeading) {
            if size >= 96 {
                Text(asset.fileType)
                    .font(.system(size: min(13, size * 0.09), weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(size * 0.07)
            }
        }
        .accessibilityHidden(true)
    }

    /// Groups clips from the same directory visually, using stable colors across launches.
    private var tint: Color {
        let palette = [0.60, 0.49, 0.66, 0.56, 0.73, 0.53]
        let index = asset.parentPath.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xffff }
        return Color(hue: palette[index % palette.count], saturation: 0.68, brightness: 0.62)
    }
}

/// Draws the recording's amplitude over time at the current size. Tiles and the open
/// player share the same samples, so resizing or changing playback position needs no I/O.
struct AudioWaveform: View {
    let asset: MediaAsset
    @State private var peaks: [Float] = []

    var body: some View {
        Group {
            if peaks.isEmpty {
                Image(systemName: "waveform")
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            } else {
                Canvas { context, size in
                    let count = min(peaks.count, max(1, Int(size.width / 3.5)))
                    let step = size.width / CGFloat(count)
                    let width = max(1, step * 0.64)
                    var bars = Path()
                    for index in 0..<count {
                        let lower = index * peaks.count / count
                        let upper = (index + 1) * peaks.count / count
                        let peak = CGFloat(peaks[lower..<upper].max() ?? 0)
                        let height = max(2, size.height * sqrt(peak))
                        let bar = CGRect(
                            x: (CGFloat(index) + 0.5) * step - width / 2,
                            y: (size.height - height) / 2,
                            width: width,
                            height: height
                        )
                        bars.addRoundedRect(in: bar, cornerSize: CGSize(width: width / 2, height: width / 2))
                    }
                    context.fill(bars, with: .foreground)
                }
            }
        }
        .task(id: asset) {
            peaks = []
            let samples = await AudioWaveformService.shared.peaks(for: asset)
            guard !Task.isCancelled else { return }
            peaks = samples
        }
    }
}
