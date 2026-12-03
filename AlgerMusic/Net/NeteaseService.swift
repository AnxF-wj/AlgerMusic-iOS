import Foundation

enum Weapi {
    static let modulus = "00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7"
    static let exponent = "010001"

    static let headers: [String: String] = [
        "Referer": "https://music.163.com/",
        "Origin": "https://music.163.com",
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
        "Cookie": "os=pc; appver=2.9.7; channel=netease; __remember_me=true",
        "Content-Type": "application/x-www-form-urlencoded"
    ]

    static func encrypt(_ params: [String: Any]) -> [String: String] {
        let jsonData = (try? JSONSerialization.data(withJSONObject: params)) ?? Data("{}".utf8)
        let key = CryptoBox.randomKeyString(16)
        let iv = Data("0102030405060708".utf8)
        let cipher = CryptoBox.aes(jsonData, key: Data(key.utf8), iv: iv, encrypt: true, ecb: false) ?? Data()
        let paramsB64 = cipher.base64EncodedString()
        let reversedKey = Data(Array(key.utf8).reversed())
        let encSecKey = CryptoBox.rsaEncryptPKCS1(reversedKey, modulusHex: modulus, exponentHex: exponent)?.hexString ?? ""
        return ["params": paramsB64, "encSecKey": encSecKey]
    }

    static func post(path: String, params: [String: Any]) async throws -> [String: Any]? {
        let fields = encrypt(params)
        let resp = try await HTTPClient.shared.postForm("https://music.163.com\(path)?csrf_token=",
                                                        fields: fields,
                                                        headers: headers)
        return resp.jsonObject
    }
}

struct NeteaseService {
    var apiBase: String = ""

    private var custom: Bool {
        !apiBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var base: String {
        var b = apiBase.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    private static let officialHeaders: [String: String] = [
        "Referer": "https://music.163.com",
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1",
        "Cookie": "appver=2.0.2; os=pc; channel=netease"
    ]

    private func enc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#[]")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - 搜索

    func search(keyword: String, limit: Int = 30, offset: Int = 0) async throws -> [Song] {
        let kw = enc(keyword)
        if custom {
            let u = "\(base)/search?keywords=\(kw)&type=1&limit=\(limit)&offset=\(offset)"
            let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
            let arr = resp.jsonObject?.dig("result.songs")?.array ?? []
            return arr.compactMap { Self.mapSong($0.dict) }
        }
        let u = "https://music.163.com/api/search/get?s=\(kw)&type=1&limit=\(limit)&offset=\(offset)"
        let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
        let arr = resp.jsonObject?.dig("result.songs")?.array ?? []
        let songs = arr.compactMap { Self.mapSong($0.dict) }
        return await enrich(songs)
    }

    /// 官方接口搜索结果缺少封面，用详情接口补齐
    private func enrich(_ songs: [Song]) async -> [Song] {
        guard !songs.isEmpty else { return songs }
        let ids = songs.prefix(50).map { $0.songId }
        let idList = "%5B" + ids.joined(separator: "%2C") + "%5D"
        let u = "https://music.163.com/api/song/detail?ids=\(idList)"
        guard let resp = try? await HTTPClient.shared.get(u, headers: Self.officialHeaders),
              let arr = resp.jsonObject?["songs"]?.array else { return songs }
        var info: [String: (pic: String?, album: String, duration: Double)] = [:]
        for item in arr {
            guard let d = item.dict, let sid = d["id"].int else { continue }
            let albumDict = d["album"].dict ?? d["al"].dict
            info["\(sid)"] = (albumDict?["picUrl"].string, albumDict?["name"].string ?? "", (d["duration"].double ?? 0) / 1000)
        }
        return songs.map { song in
            var s = song
            if let extra = info[song.songId] {
                if s.picURL == nil || s.picURL?.isEmpty == true { s.picURL = extra.pic }
                if s.album.isEmpty { s.album = extra.album }
                if s.duration <= 0 { s.duration = extra.duration }
            }
            return s
        }
    }

    static func mapSong(_ d: [String: Any]?) -> Song? {
        guard let d, let sid = d["id"].int, let name = d["name"].string else { return nil }
        let artistArr = d["ar"].array ?? d["artists"].array ?? []
        let artist = artistArr.compactMap { ($0.dict)?["name"].string }.joined(separator: " / ")
        let albumDict = d["al"].dict ?? d["album"].dict
        let album = albumDict?["name"].string ?? ""
        let pic = albumDict?["picUrl"].string ?? d["picUrl"].string
        let durationMs = d["dt"].double ?? d["duration"].double ?? 0
        return Song(songId: "\(sid)",
                    name: name,
                    artist: artist.isEmpty ? "未知歌手" : artist,
                    album: album,
                    picURL: pic,
                    duration: durationMs > 0 ? durationMs / 1000 : 0,
                    source: .netease)
    }

    // MARK: - 推荐 / 榜单

    func recommendPlaylists(limit: Int = 12) async throws -> [OnlinePlaylist] {
        let path = custom ? "\(base)/personalized?limit=\(limit)"
                          : "https://music.163.com/api/personalized/playlist?limit=\(limit)"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let arr = resp.jsonObject?["result"]?.array ?? []
        return arr.compactMap { item in
            guard let d = item.dict, let sid = d["id"].int else { return nil }
            return OnlinePlaylist(id: "\(sid)",
                                  name: d["name"].string ?? "未命名歌单",
                                  coverURL: d["picUrl"].string ?? d["coverImgUrl"].string,
                                  trackCount: d["trackCount"].int ?? 0,
                                  playCount: d["playCount"].int ?? 0)
        }
    }

    func toplists() async throws -> [OnlinePlaylist] {
        let path = custom ? "\(base)/toplist" : "https://music.163.com/api/toplist"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let arr = resp.jsonObject?["list"]?.array ?? []
        return arr.compactMap { item in
            guard let d = item.dict, let sid = d["id"].int, let name = d["name"].string else { return nil }
            return OnlinePlaylist(id: "\(sid)",
                                  name: name,
                                  coverURL: d["coverImgUrl"].string ?? d["coverImageUrl"].string,
                                  trackCount: d["trackCount"].int ?? 0,
                                  playCount: d["playCount"].int ?? 0)
        }
    }

    func newSongs(limit: Int = 12) async throws -> [Song] {
        let path = custom ? "\(base)/personalized/newsong?limit=\(limit)"
                          : "https://music.163.com/api/personalized/newsong?limit=\(limit)"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let arr = resp.jsonObject?["result"]?.array ?? []
        return arr.compactMap { item in
            guard let d = item.dict else { return nil }
            if let s = d["song"].dict, let song = Self.mapSong(s) {
                var copy = song
                if copy.picURL == nil { copy.picURL = d["picUrl"].string }
                return copy
            }
            return Self.mapSong(d)
        }
    }

    // MARK: - 歌单详情

    func playlistDetail(id: String, limit: Int = 300) async throws -> (info: OnlinePlaylist, songs: [Song]) {
        if custom {
            let u = "\(base)/playlist/detail?id=\(id)"
            let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
            let p = resp.jsonObject?["playlist"]?.dict
            let info = OnlinePlaylist(id: id,
                                      name: p?["name"].string ?? "歌单",
                                      coverURL: p?["coverImgUrl"].string,
                                      trackCount: p?["trackCount"].int ?? 0,
                                      playCount: p?["playCount"].int ?? 0)
            var songs = (p?["tracks"]?.array ?? []).compactMap { Self.mapSong($0.dict) }
            if songs.count < min(info.trackCount, limit) {
                let u2 = "\(base)/playlist/track/all?id=\(id)&limit=\(limit)&offset=\(songs.count)"
                if let resp2 = try? await HTTPClient.shared.get(u2, headers: Self.officialHeaders),
                   let arr = resp2.jsonObject?["songs"]?.array, !arr.isEmpty {
                    let more = arr.compactMap { Self.mapSong($0.dict) }
                    var seen = Set(songs.map { $0.id })
                    for s in more where !seen.contains(s.id) {
                        songs.append(s)
                        seen.insert(s.id)
                    }
                }
            }
            return (info, songs)
        }

        let u = "https://music.163.com/api/v6/playlist/detail?id=\(id)&n=\(limit)"
        let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
        let p = resp.jsonObject?["playlist"]?.dict
        let info = OnlinePlaylist(id: id,
                                  name: p?["name"].string ?? "歌单",
                                  coverURL: p?["coverImgUrl"].string,
                                  trackCount: p?["trackCount"].int ?? 0,
                                  playCount: p?["playCount"].int ?? 0)
        let songs = (p?["tracks"]?.array ?? []).compactMap { Self.mapSong($0.dict) }
        return (info, songs.map { s -> Song in
            var m = s
            if m.picURL == nil { m.picURL = info.coverURL }
            return m
        })
    }

    // MARK: - 歌词

    func lyric(id: String) async throws -> (String, String?) {
        let path = custom ? "\(base)/lyric?id=\(id)"
                          : "https://music.163.com/api/song/lyric?id=\(id)&lv=-1&kv=-1&tv=-1"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let lrc = resp.jsonObject?.dig("lrc.lyric")?.string ?? ""
        let tr = resp.jsonObject?.dig("tlyric.lyric")?.string
        return (lrc, (tr?.isEmpty ?? true) ? nil : tr)
    }

    // MARK: - 播放地址

    func songURL(id: String, quality: AudioQuality) async throws -> URL? {
        if custom {
            let u = "\(base)/song/url/v1?id=\(id)&level=\(quality.rawValue)"
            let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
            if let urlStr = Self.firstURL(resp.jsonObject), let u2 = URL(string: urlStr) { return u2 }
            let u2 = "\(base)/song/url?id=\(id)&br=\(Self.br(quality))"
            let resp2 = try await HTTPClient.shared.get(u2, headers: Self.officialHeaders)
            if let s = Self.firstURL(resp2.jsonObject), let u3 = URL(string: s) { return u3 }
            return nil
        }

        let json = try await Weapi.post(path: "/weapi/song/enhance/player/url/v1",
                                        params: [
                                            "ids": "[\(id)]",
                                            "level": quality.rawValue,
                                            "encodeType": "aac",
                                            "csrf_token": ""
                                        ])
        if let urlStr = Self.firstURL(json), !urlStr.isEmpty, let u = URL(string: urlStr) { return u }
        return nil
    }

    private static func br(_ q: AudioQuality) -> Int {
        switch q {
        case .standard: return 128000
        case .higher: return 192000
        case .exhigh: return 320000
        case .lossless: return 999000
        }
    }

    private static func firstURL(_ json: [String: Any]?) -> String? {
        guard let arr = json?["data"]?.array, let first = arr.first?.dict else { return nil }
        if let u = first["url"].string, !u.isEmpty { return u }
        return nil
    }
}
