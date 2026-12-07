// mREVIEW — forme d'onde d'un média audio : crêtes calculées hors du fil principal, gardées par fichier.
import AVFoundation

enum Waveform {
    static let bins = 900
    private static let cache = NSCache<NSString, NSArray>()

    static func cached(_ path: String) -> [Float]? { cache.object(forKey: path as NSString) as? [Float] }

    static func peaks(path: String) async -> [Float] {
        if let c = cached(path) { return c }
        let out = await Task.detached(priority: .userInitiated) { () -> [Float] in
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                  let duration = try? await asset.load(.duration).seconds, duration > 0,
                  let reader = try? AVAssetReader(asset: asset) else { return [] }
            let rate = 8000.0
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            reader.add(output)
            guard reader.startReading() else { return [] }
            let perBin = max(1, Int(duration * rate) / bins)
            var peaks: [Float] = [], current: Float = 0, count = 0
            while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
                var data = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
                _ = data.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
                for v in data {
                    current = max(current, abs(v)); count += 1
                    if count == perBin { peaks.append(current); current = 0; count = 0 }
                }
            }
            if count > 0 { peaks.append(current) }
            let top = max(peaks.max() ?? 1, 0.001)
            return peaks.map { $0 / top }
        }.value
        if !out.isEmpty { cache.setObject(out as NSArray, forKey: path as NSString) }
        return out
    }
}
