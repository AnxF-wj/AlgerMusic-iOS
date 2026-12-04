import Foundation
import UIKit
import AVFoundation
import MediaPlayer

struct PlaybackResolution {
    var url: URL
    var headers: [String: String] = [:]
    var lyric: String? = nil
    var lyricTranslation: String? = nil
    var pic: String? = nil
}

@MainActor
protocol PlaybackResolving: AnyObject {
    func resolve(song: Song, quality: AudioQuality) async -> PlaybackResolution?
    func fetchLyric(song: Song) async -> (String, String?)?
}

@MainActor
final class Player: ObservableObject {
    @Published private(set) var current: Song?
    @Published private(set) var queue: [Song] = []
    @Published private(set) var index: Int = -1
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var lyric = LyricResult()
    @Published private(set) var lyricIndex: Int = -1
    @Published var mode: PlayMode = .loop
    @Published var playRate: Float = 1.0
    @Published var errorText: String?
    @Published var showPlayer: Bool = false

    weak var resolver: PlaybackResolving?
    weak var store: AppStore?

    private let av = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var artworkTask: URLSessionDataTask?
    private var statusObs: NSKeyValueObservation?
    private var lastArtworkKey: String = ""

    init() {
        configureAudioSession()
        setupRemoteCommands()
        addPeriodicObserver()
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                            object: nil,
                                                            queue: .main) { [weak self] note in
            guard let self else { return }
            if let item = note.object as? AVPlayerItem, item === self.av.currentItem {
                self.handleTrackEnd()
            }
        }
        interruptObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                                  object: nil,
                                                                  queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                self.isPlaying = false
            } else if type == .ended {
                if let optRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                   AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
                    self.resume()
                }
            }
        }
    }

    // MARK: - 音频会话

    private func configureAudioSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
        try? s.setActive(true)
    }

    private func addPeriodicObserver() {
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = av.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            Task { @MainActor in
                self.tick(seconds.isFinite ? seconds : 0)
            }
        }
    }

    private func tick(_ t: Double) {
        if t >= 0 { progress = t }
        if let d = av.currentItem?.duration.seconds, d.isFinite, d > 0 {
            duration = d
        } else if duration <= 0 {
            duration = current?.duration ?? 0
        }
        if !lyric.lines.isEmpty {
            let idx = LyricsParser.currentIndex(lines: lyric.lines, time: progress)
            if idx != lyricIndex { lyricIndex = idx }
        }
        if av.timeControlStatus == .playing {
            if isBuffering { isBuffering = false }
            if !isPlaying { isPlaying = true }
        }
    }

    // MARK: - 播放控制

    func play(_ song: Song, queue newQueue: [Song]? = nil) {
        var q = newQueue ?? queue
        if !q.contains(where: { $0.id == song.id }) {
            q.insert(song, at: 0)
        }
        queue = q
        index = q.firstIndex(where: { $0.id == song.id }) ?? 0
        startCurrent(showUI: true)
    }

    func playAll(_ songs: [Song], startAt: Int = 0) {
        guard !songs.isEmpty else { return }
        queue = songs
        index = max(0, min(startAt, songs.count - 1))
        startCurrent(showUI: true)
    }

    func appendToQueue(_ song: Song) {
        queue.append(song)
    }

    private func startCurrent(showUI: Bool = false) {
        guard index >= 0, index < queue.count else { return }
        let song = queue[index]
        current = song
        isBuffering = true
        progress = 0
        duration = song.duration
        lyric = LyricResult()
        lyricIndex = -1
        errorText = nil
        #if DEBUG
        Diag.mark("PLAY.START", "\(song.name) / \(song.songId)")
        #endif
        if showUI { showPlayer = true }
        loadTask?.cancel()

        let quality = store?.settings.quality ?? .exhigh
        loadTask = Task { [weak self] in
            guard let self else { return }
            let res = await self.resolver?.resolve(song: song, quality: quality)
            if Task.isCancelled { return }
            guard let res else {
                self.isBuffering = false
                self.isPlaying = false
                self.errorText = "未能获取播放地址，请在「设置 → 音源管理」中导入可用的 JS 音源"
                #if DEBUG
                Diag.mark("PLAY.NO_URL", song.name)
                #endif
                return
            }
            #if DEBUG
            Diag.mark("PLAY.RESOLVED", res.url.absoluteString)
            #endif
            self.attach(res, song: song)
        }
    }

    private func attach(_ res: PlaybackResolution, song: Song) {
        #if DEBUG
        Diag.mark("PLAY.ATTACH", res.url.absoluteString)
        #endif
        let asset = AVURLAsset(url: res.url, options: ["AVURLAssetHTTPHeaderFieldsKey": res.headers])
        let item = AVPlayerItem(asset: asset)
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard it.status == .failed else { return }
            let msg = it.error?.localizedDescription ?? "未知错误"
            Task { @MainActor in self?.handleItemFailure(message: msg) }
        }
        av.replaceCurrentItem(with: item)
        av.defaultRate = playRate
        av.play()
        isPlaying = true
        isBuffering = false

        if let l = res.lyric, !l.isEmpty {
            lyric = LyricsParser.parse(l, translation: res.lyricTranslation)
            lyricIndex = -1
        } else {
            loadLyric(song: song)
        }

        store?.addHistory(song)
        updateNowPlaying()
        loadArtwork(for: song)
    }

    /// 音频加载失败时给出明确提示，避免一直转圈
    private func handleItemFailure(message: String) {
        #if DEBUG
        Diag.mark("PLAY.ITEM_FAILED", message)
        #endif
        isBuffering = false
        isPlaying = false
        errorText = "播放失败：\(message)"
        if store?.settings.autoPlayNext == true, queue.count > 1 {
            next(auto: true)
        }
    }

    private func loadLyric(song: Song) {
        Task { [weak self] in
            guard let self else { return }
            guard let (lrc, tr) = await self.resolver?.fetchLyric(song: song) else { return }
            if self.current?.id != song.id { return }
            if lrc.isEmpty { return }
            self.lyric = LyricsParser.parse(lrc, translation: tr)
            self.lyricIndex = -1
        }
    }

    func toggle() {
        if current == nil {
            if let first = queue.first { play(first) } else { showPlayer = true }
            return
        }
        if isPlaying {
            av.pause()
            isPlaying = false
        } else {
            resume()
        }
        updateNowPlaying()
    }

    func resume() {
        guard current != nil else { return }
        av.defaultRate = playRate
        if av.currentItem == nil, current != nil {
            startCurrent()
            return
        }
        av.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        av.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        if mode == .single && auto {
            seek(to: 0)
            av.play()
            isPlaying = true
            return
        }
        if mode == .shuffle && queue.count > 1 {
            var newIndex = index
            while newIndex == index { newIndex = Int.random(in: 0..<queue.count) }
            index = newIndex
        } else {
            index = (index + 1) % queue.count
        }
        startCurrent()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if progress > 4 {
            seek(to: 0)
            return
        }
        index = (index - 1 + queue.count) % queue.count
        startCurrent()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        progress = clamped
        av.seek(to: CMTime(seconds: clamped, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    func cycleMode() {
        mode = mode.next
        store?.updateSettings { $0.playMode = mode }
    }

    func setRate(_ rate: Float) {
        playRate = rate
        av.defaultRate = rate
        if isPlaying { av.rate = rate }
    }

    func handleTrackEnd() {
        if mode == .single {
            seek(to: 0)
            av.play()
            isPlaying = true
            return
        }
        if store?.settings.autoPlayNext == false { isPlaying = false; return }
        next(auto: true)
    }

    func removeFromQueue(at offsets: IndexSet) {
        let currentId = current?.id
        for i in offsets.sorted(by: >) where i < queue.count {
            queue.remove(at: i)
        }
        if let cid = currentId, let newIndex = queue.firstIndex(where: { $0.id == cid }) {
            index = newIndex
        } else if queue.isEmpty {
            current = nil
            index = -1
            av.pause()
            av.replaceCurrentItem(with: nil)
            isPlaying = false
            isBuffering = false
            progress = 0
            duration = 0
            lyric = LyricResult()
            lyricIndex = -1
            updateNowPlaying()
        } else {
            // 当前歌曲被移除：切到相邻歌曲，保持播放状态一致
            index = min(max(index, 0), queue.count - 1)
            startCurrent()
        }
    }

    // MARK: - 锁屏

    private func updateNowPlaying() {
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.name,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress.isFinite ? max(0, progress) : 0,
            MPMediaItemPropertyPlaybackDuration: duration.isFinite ? max(0, duration) : 0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let existing = MPNowPlayingInfoCenter.default().nowPlayingInfo,
           let art = existing[MPMediaItemPropertyArtwork] {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(for song: Song) {
        guard let pic = song.picURL, let url = URL(string: pic), lastArtworkKey != song.id else { return }
        lastArtworkKey = song.id
        artworkTask?.cancel()
        artworkTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                guard let self, self.current?.id == song.id else { return }
                let sz = image.size
                guard sz.width > 1, sz.height > 1 else { return }
                let art = MPMediaItemArtwork(boundsSize: sz) { _ in image }
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = art
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
        artworkTask?.resume()
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }
            return .success
        }
    }
}
