import Foundation

@MainActor
final class MusicLibrary: ObservableObject {
    @Published var recommendPlaylists: [OnlinePlaylist] = []
    @Published var toplists: [OnlinePlaylist] = []
    @Published var newSongs: [Song] = []
    @Published var isLoading = false
    @Published var errorText: String?
    @Published var lastRefresh: Double = 0

    func refresh(apiBase: String, force: Bool = false) async {
        if isLoading { return }
        if !force && !recommendPlaylists.isEmpty && Date().timeIntervalSince1970 - lastRefresh < 600 {
            return
        }
        isLoading = true
        errorText = nil
        let svc = NeteaseService(apiBase: apiBase)

        let r = try? await svc.recommendPlaylists(limit: 12)
        let t = try? await svc.toplists()
        let n = try? await svc.newSongs(limit: 10)

        if let r { recommendPlaylists = r }
        if let t {
            toplists = Array(t.prefix(12))
        }
        if let n { newSongs = n }

        if recommendPlaylists.isEmpty && toplists.isEmpty && newSongs.isEmpty {
            errorText = "数据加载失败，请检查网络或在设置中配置 API 服务器"
        }
        lastRefresh = Date().timeIntervalSince1970
        isLoading = false
    }

    func search(keyword: String, apiBase: String) async -> [Song] {
        let svc = NeteaseService(apiBase: apiBase)
        do {
            return try await svc.search(keyword: keyword, limit: 50)
        } catch {
            errorText = error.localizedDescription
            return []
        }
    }

    func playlist(id: String, apiBase: String) async -> (OnlinePlaylist, [Song])? {
        let svc = NeteaseService(apiBase: apiBase)
        do {
            return try await svc.playlistDetail(id: id, limit: 400)
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }
}

@MainActor
final class PlaybackResolver: PlaybackResolving {
    weak var store: AppStore?
    weak var sources: SourceManager?

    func resolve(song: Song, quality: AudioQuality) async -> PlaybackResolution? {
        let preferJS = store?.settings.preferJSSource ?? true

        if preferJS {
            if let r = await sources?.resolve(song: song, quality: quality) {
                return r
            }
        }

        let svc = NeteaseService(apiBase: store?.settings.apiBase ?? "")
        // 官方接口的 weapi 已被封，重复试多个音质只是白费时间；自建 API 才逐档降级
        let custom = !(store?.settings.apiBase ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var qualities: [AudioQuality] = [quality]
        if custom {
            qualities += [.exhigh, .higher, .standard].filter { $0 != quality }
        }
        for q in qualities {
            do {
                if let url = try await svc.songURL(id: song.songId, quality: q) {
                    if await svc.probePlayable(url) != nil {
                        return PlaybackResolution(url: url)
                    }
                }
            } catch {
                continue
            }
        }

        // 外链兜底：免费曲目可直接播放
        if let outer = svc.outerURL(id: song.songId),
           let real = await svc.probePlayable(outer) {
            return PlaybackResolution(url: real)
        }

        if !preferJS {
            if let r = await sources?.resolve(song: song, quality: quality) {
                return r
            }
        }
        return nil
    }

    func fetchLyric(song: Song) async -> (String, String?)? {
        if let r = await sources?.fetchLyric(song: song), !r.0.isEmpty {
            return r
        }
        let svc = NeteaseService(apiBase: store?.settings.apiBase ?? "")
        do {
            let res = try await svc.lyric(id: song.songId)
            if !res.0.isEmpty { return res }
        } catch {
            return nil
        }
        return nil
    }
}
