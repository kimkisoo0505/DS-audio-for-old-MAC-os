import AVFoundation
import Cocoa
import MediaPlayer

protocol AudioPlayerDelegate: AnyObject {
    func playerDidChangeTrack(_ song: SongItem?)
    func playerDidChangePlayState(_ isPlaying: Bool)
    func playerDidUpdateProgress(current: Double, duration: Double)
    func playerDidUpdateQueue()
    func playerDidFail(error: String)
}

final class AudioPlayerManager: NSObject {
    static let shared = AudioPlayerManager()

    weak var delegate: AudioPlayerDelegate?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    private(set) var queue: [SongItem] = []
    private(set) var currentIndex: Int = -1
    private(set) var isPlaying: Bool = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var currentArtwork: NSImage?

    var isShuffled: Bool = false {
        didSet { delegate?.playerDidUpdateQueue() }
    }

    var repeatMode: RepeatMode = .off {
        didSet { delegate?.playerDidUpdateQueue() }
    }

    var volume: Float = 0.85 {
        didSet { player?.volume = volume }
    }

    var currentSong: SongItem? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    private override init() {
        super.init()
        setupRemoteCommands()
    }

    // MARK: - Playback Controls

    func play(songs: [SongItem], startIndex: Int = 0) {
        guard !songs.isEmpty else { return }
        queue = songs
        currentIndex = max(0, min(startIndex, songs.count - 1))
        delegate?.playerDidUpdateQueue()
        loadAndPlayCurrent()
    }

    func appendToQueue(_ songs: [SongItem]) {
        guard !songs.isEmpty else { return }
        let wasEmpty = queue.isEmpty
        queue.append(contentsOf: songs)
        delegate?.playerDidUpdateQueue()
        if wasEmpty {
            currentIndex = 0
            loadAndPlayCurrent()
        }
    }

    func playNext(_ song: SongItem) {
        if queue.isEmpty {
            play(songs: [song], startIndex: 0)
            return
        }
        let insertIndex = min(currentIndex + 1, queue.count)
        queue.insert(song, at: insertIndex)
        delegate?.playerDidUpdateQueue()
    }

    func playAt(index: Int) {
        guard index >= 0, index < queue.count else { return }
        currentIndex = index
        loadAndPlayCurrent()
    }

    func removeFromQueue(at index: Int) {
        guard index >= 0, index < queue.count else { return }
        queue.remove(at: index)
        if index < currentIndex {
            currentIndex -= 1
        } else if index == currentIndex {
            if queue.isEmpty {
                stop()
            } else {
                currentIndex = min(currentIndex, queue.count - 1)
                loadAndPlayCurrent()
            }
        }
        delegate?.playerDidUpdateQueue()
    }

    func clearQueue() {
        stop()
        queue.removeAll()
        currentIndex = -1
        delegate?.playerDidUpdateQueue()
        delegate?.playerDidChangeTrack(nil)
    }

    func togglePlayPause() {
        guard let player = player else {
            if currentSong != nil { loadAndPlayCurrent() }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
        delegate?.playerDidChangePlayState(isPlaying)
    }

    func next() {
        guard !queue.isEmpty else { return }
        if repeatMode == .one {
            seek(to: 0)
            player?.play()
            isPlaying = true
            delegate?.playerDidChangePlayState(true)
            return
        }
        if isShuffled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == currentIndex {
                nextIdx = (currentIndex + 1) % queue.count
            }
            currentIndex = nextIdx
            loadAndPlayCurrent()
            return
        }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            loadAndPlayCurrent()
        } else if repeatMode == .all {
            currentIndex = 0
            loadAndPlayCurrent()
        } else {
            player?.pause()
            isPlaying = false
            seek(to: 0)
            delegate?.playerDidChangePlayState(false)
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
            loadAndPlayCurrent()
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            loadAndPlayCurrent()
        } else {
            seek(to: 0)
        }
    }

    func seek(to seconds: Double) {
        let cmTime = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player?.seek(to: cmTime) { [weak self] _ in
            self?.currentTime = seconds
            self?.updateNowPlayingInfo()
        }
    }

    func stop() {
        cleanupObservers()
        player?.pause()
        player = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        currentArtwork = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        delegate?.playerDidChangePlayState(false)
        delegate?.playerDidUpdateProgress(current: 0, duration: 0)
    }

    // MARK: - Internal Playback

    private func loadAndPlayCurrent() {
        guard let song = currentSong,
              let remoteURL = SynologyAPI.shared.streamURL(for: song) else {
            delegate?.playerDidFail(error: "재생 URL을 생성할 수 없습니다.")
            return
        }

        let playURL: URL
        if SynologyAPI.shared.trustSelfSigned,
           remoteURL.scheme?.lowercased() == "https",
           let proxied = LocalStreamProxy.shared.proxiedURL(for: remoteURL) {
            playURL = proxied
        } else {
            playURL = remoteURL
        }

        cleanupObservers()
        currentTime = 0
        duration = Double(song.duration)
        currentArtwork = nil

        let item = AVPlayerItem(url: playURL)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.volume = volume
        self.player = newPlayer

        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                if item.status == .failed {
                    let nsErr = item.error as NSError?
                    let detail = nsErr.map { "\($0.localizedDescription) (\($0.domain) \($0.code))" } ?? "스트리밍 재생에 실패했습니다."
                    self?.isPlaying = false
                    self?.delegate?.playerDidChangePlayState(false)
                    self?.delegate?.playerDidFail(error: detail)
                } else if item.status == .readyToPlay {
                    let itemDur = item.duration.seconds
                    if itemDur.isFinite && itemDur > 0 {
                        self?.duration = itemDur
                    }
                    self?.updateNowPlayingInfo()
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let cur = time.seconds
            if cur.isFinite {
                self.currentTime = cur
                if let d = self.player?.currentItem?.duration.seconds, d.isFinite && d > 0 {
                    self.duration = d
                }
                self.delegate?.playerDidUpdateProgress(current: self.currentTime, duration: self.duration)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.next()
        }

        newPlayer.play()
        isPlaying = true
        delegate?.playerDidChangeTrack(song)
        delegate?.playerDidChangePlayState(true)
        delegate?.playerDidUpdateProgress(current: 0, duration: duration)
        updateNowPlayingInfo()

        // Load artwork for NowPlayingInfoCenter
        let coverURL = SynologyAPI.shared.songCoverURL(songId: song.id)
        SynologyAPI.shared.loadImage(url: coverURL) { [weak self] img in
            self?.currentArtwork = img
            self?.updateNowPlayingInfo()
        }
    }

    private func cleanupObservers() {
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }
        statusObserver?.invalidate()
        statusObserver = nil
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
    }

    // MARK: - macOS Media Keys & Now Playing

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if !self.isPlaying { self.togglePlayPause() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if self.isPlaying { self.togglePlayPause() }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: posEvent.positionTime)
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artworkImage = currentArtwork {
            let artwork = MPMediaItemArtwork(boundsSize: artworkImage.size) { _ in artworkImage }
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
