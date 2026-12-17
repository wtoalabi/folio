import Accelerate
import AVFoundation

/// Serializes waveform reads off the main actor so scrolling through a folder never
/// creates a separate decoder for every visible audio file at the same time.
actor AudioWaveformService {
    static let shared = AudioWaveformService()

    /// Retains only the normalized samples in the memory-sensitive thumbnail cache.
    private final class Waveform {
        let peaks: [Float]

        /// Wraps the finished envelope for NSCache without boxing each sample separately.
        /// - Parameter peaks: Absolute amplitudes in chronological order, scaled to 0...1.
        init(_ peaks: [Float]) {
            self.peaks = peaks
        }
    }

    private let cache = NSCache<NSString, Waveform>()

    /// Limits the number of file versions retained between tile and player requests.
    private init() {
        cache.countLimit = 384
    }

    /// Reuses one envelope across display sizes until the indexed file changes.
    /// - Parameter asset: Local recording with its standardized path, size and modification date.
    /// - Returns: Up to 216 peaks, or an empty array for cancellation or unreadable audio.
    func peaks(for asset: MediaAsset) -> [Float] {
        guard !Task.isCancelled else { return [] }
        let key = "\(asset.id)|\(asset.modifiedAt?.timeIntervalSince1970 ?? 0)|\(asset.fileSize ?? -1)" as NSString
        if let cached = cache.object(forKey: key) { return cached.peaks }
        guard let peaks = try? readPeaks(from: asset.url), !peaks.isEmpty, !Task.isCancelled else { return [] }
        cache.setObject(Waveform(peaks), forKey: key)
        return peaks
    }

    /// Divides the timeline into equal intervals and keeps the loudest absolute sample
    /// from any channel, so opposite-polarity stereo samples cannot cancel each other.
    /// Long recordings use a short read at each interval's center to cap decoding work.
    /// - Parameter url: Audio file under an active workspace security scope.
    /// - Returns: Peaks normalized to the loudest interval. Silence stays at zero.
    /// - Throws: File opening, decoding or cancellation errors.
    private func readPeaks(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let length = file.length
        guard length > 0, length <= Int64.max / 216, format.channelCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096) else { return [] }

        let count = min(length, 216)
        let sparse = Double(length) > format.sampleRate * 120 || length > 12_000_000
        var peaks: [Float] = []
        peaks.reserveCapacity(Int(count))
        for index in 0..<count {
            try Task.checkCancellation()
            let start = length * index / count
            let end = length * (index + 1) / count
            let span = end - start
            let sampleCount = sparse ? min(span, 2_048) : span
            if sampleCount < span { file.framePosition = start + (span - sampleCount) / 2 }

            var peak: Float = 0
            var remaining = sampleCount
            while remaining > 0 {
                try Task.checkCancellation()
                let frames = min(remaining, AVAudioFramePosition(buffer.frameCapacity))
                try file.read(into: buffer, frameCount: AVAudioFrameCount(frames))
                guard buffer.frameLength > 0 else { break }
                guard let channels = buffer.floatChannelData else { return [] }
                for channel in 0..<Int(format.channelCount) {
                    var magnitude: Float = 0
                    vDSP_maxmgv(channels[channel], 1, &magnitude, vDSP_Length(buffer.frameLength))
                    if magnitude.isFinite { peak = max(peak, magnitude) }
                }
                remaining -= AVAudioFramePosition(buffer.frameLength)
            }
            // A compressed stream can run out before its estimated length. Keep even
            // a partial final interval, but never pad the waveform with invented silence.
            if remaining < sampleCount { peaks.append(peak) }
            if remaining > 0 { break }
        }
        guard let maximum = peaks.max(), maximum > 0 else { return peaks }
        return peaks.map { $0 / maximum }
    }
}
