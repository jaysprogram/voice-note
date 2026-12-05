import AVFoundation
import Observation

/// Plays a meeting's mic and system tracks mixed together, for jumping to a transcript line.
@MainActor
@Observable
final class MeetingPlayer {
    private(set) var isPlaying = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var loadedFolder: URL?

    var isLoaded: Bool { player != nil && duration > 0 }

    func load(folder: URL) async {
        // An earlier load of this folder may have been cancelled part-way (the view went away);
        // only skip when it actually finished.
        guard folder != loadedFolder || player == nil else { return }
        unload()
        loadedFolder = folder

        // Both tracks go in one composition; AVPlayer mixes them on playback.
        let composition = AVMutableComposition()
        var longest = CMTime.zero
        for name in [AudioRecorder.micFile, AudioRecorder.systemFile] {
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                  let trackDuration = try? await asset.load(.duration),
                  let compositionTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { continue }
            try? compositionTrack.insertTimeRange(CMTimeRange(start: .zero, duration: trackDuration), of: track, at: .zero)
            longest = max(longest, trackDuration)
        }
        guard longest > .zero, loadedFolder == folder, player == nil else { return }

        let item = AVPlayerItem(asset: composition)
        let player = AVPlayer(playerItem: item)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            self?.currentTime = time.seconds
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            self?.isPlaying = false
        }
        self.player = player
        duration = longest.seconds
    }

    func play(from time: TimeInterval) {
        guard let player else { return }
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = time
        player.play()
        isPlaying = true
    }

    func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if currentTime >= duration - 0.1 { player.seek(to: .zero) }
            player.play()
            isPlaying = true
        }
    }

    func unload() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        player = nil
        timeObserver = nil
        endObserver = nil
        loadedFolder = nil
        isPlaying = false
        currentTime = 0
        duration = 0
    }
}
