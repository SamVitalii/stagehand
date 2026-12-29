import AVFoundation
import Foundation

/// Plays one stem at a time, starting 30% in because many stems are silent at the start.
@MainActor
final class AudioPreview: ObservableObject {
    @Published private(set) var playing: URL?
    private var player: AVAudioPlayer?

    func toggle(_ url: URL) {
        if playing == url { stop(); return }
        stop()
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.currentTime = p.duration * 0.3
            p.play()
            player = p
            playing = url
        } catch {
            playing = nil
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }
}
