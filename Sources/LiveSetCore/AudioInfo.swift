import AVFoundation
import Foundation

/// What the `.als` needs to know about an audio file. Only the header is read, never the audio.
public struct AudioInfo: Sendable, Hashable {
    public let frames: Int64
    public let sampleRate: Double
    public let fileSize: Int64
    /// Modification time, seconds since 1970, as Live stores it in `LastModDate`.
    public let modificationDate: Int64

    public var seconds: Double { Double(frames) / sampleRate }

    public static func read(_ url: URL) throws -> AudioInfo {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch {
            throw BuildError.audio("cannot read \(url.path): \(error.localizedDescription)")
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let date = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        guard file.length > 0, file.fileFormat.sampleRate > 0 else {
            throw BuildError.audio("\(url.path) has no audio frames")
        }
        return AudioInfo(frames: file.length, sampleRate: file.fileFormat.sampleRate,
                         fileSize: size, modificationDate: Int64(date))
    }
}
