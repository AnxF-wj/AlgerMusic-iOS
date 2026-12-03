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

    static let officialHeaders: [String: String] = [
        "Referer": "https://music.163.com",
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1",
        "Cookie": "appver=2.0.2; os=pc; channel=netease"
    ]

    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"

    private func enc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#[]")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - 歌曲映射

    static func mapSong(_ value: Any?) -> Song? {
        guard let d = jDict(value),
              let sid = jInt(d["id"]),
              let name = jStr(d["name"]) else { return nil }

        let artistArr = jArr(d["ar"]).isEmpty ? jArr(d["artists"]) : jArr(d["ar"])
        let artist = artistArr.compactMap { jStr(jDict($0)?["name"]) }.joined(separator: " / ")

        let albumDict = jDict(d["al"]) ?? jDict(d["album"])
        let album = jStr(albumDict?["name"]) ?? ""
        let pic = jStr(albumDict?["picUrl"]) ?? jStr(d["picUrl"])
        let durationMs = jDouble(d["dt"]) ?? jDouble(d["duration"]) ?? 0

        return Song(songId: "\(sid)",
                    name: name,
                    artist: artist.isEmpty ? "未知歌手" : artist,
                    album: album,
                    picURL: pic,
                    duration: durationMs > 0 ? durationMs / 1000 : 0,
                    source: .netease)
    }

    // MARK: - 搜索

    func search(keyword: String, limit: Int = 30, offset: Int = 0) async throws -> [Song] {
        let kw = enc(keyword)
        if custom {
            let u = "\(base)/search?keywords=\(kw)&type=1&limit=\(limit)&offset=\(offset)"
            let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
            let result = jDict(jDict(resp.jsonObject)?["result"])
            let arr = jArr(result?["songs"])
            return arr.compactMap { Self.mapSong($0) }
        }
        let u = "https://music.163.com/api/search/get?s=\(kw)&type=1&limit=\(limit)&offset=\(offset)"
        let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
        let result = jDict(jDict(resp.jsonObject)?["result"])
        let arr = jArr(result?["songs"])
        let songs = arr.compactMap { Self.mapSong($0) }
        return await enrich(songs)
    }

    /// 官方接口搜索结果缺少封面，用详情接口补齐
    private func enrich(_ songs: [Song]) async -> [Song] {
        guard !songs.isEmpty else { return songs }
        let ids = songs.prefix(50).map { $0.songId }
        let idList = "%5B" + ids.joined(separator: "%2C") + "%5D"
        let u = "https://music.163.com/api/song/detail?ids=\(idList)"
        guard let resp = try? await HTTPClient.shared.get(u, headers: Self.officialHeaders),
              let root = resp.jsonObject,
              let arr = jArrOpt(root["songs"]) else { return songs }

        var info: [String: (pic: String?, album: String, duration: Double)] = [:]
        for item in arr {
            guard let d = jDict(item), let sid = jInt(d["id"]) else { continue }
            let albumDict = jDict(d["album"]) ?? jDict(d["al"])
            info["\(sid)"] = (jStr(albumDict?["picUrl"]),
                              jStr(albumDict?["name"]) ?? "",
                              (jDouble(d["duration"]) ?? 0) / 1000)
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

    // MARK: - 推荐 / 榜单

    func recommendPlaylists(limit: Int = 12) async throws -> [OnlinePlaylist] {
        let path = custom ? "\(base)/personalized?limit=\(limit)"
                          : "https://music.163.com/api/personalized/playlist?limit=\(limit)"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let arr = jArr(jDict(resp.jsonObject)?["result"])
        return arr.compactMap { item in
            guard let d = jDict(item), let sid = jInt(d["id"]) else { return nil }
            return OnlinePlaylist(id: "\(sid)",
                                  name: jStr(d["name"]) ?? "未命名歌单",
                                  coverURL: jStr(d["picUrl"]) ?? jStr(d["coverImgUrl"]),
                                  trackCount: jInt(d["trackCount"]) ?? 0,
                                  playCount: jInt(d["playCount"]) ?? 0)
        }
    }

    func toplists() async throws -> [OnlinePlaylist] {
        let path = custom ? "\(base)/toplist" : "https://music.163.com/api/toplist"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let arr = jArr(jDict(resp.jsonObject)?["list"])
        return arr.compactMap { item in
            guard let d = jDict(item), let sid = jInt(d["id"]), let name = jStr(d["name"]) else { return nil }
            return OnlinePlaylist(id: "\(sid)",
                                  name: name,
                                  coverURL: jStr(d["coverImgUrl"]) ?? jStr(d["coverImageUrl"]),
                                  trackCount: jInt(d["trackCount"]) ?? 0,
                                  playCount: jInt(d["playCount"]) ?? 0)
        }
    }

    func newSongs(limit: Int = 12) async throws -> [Song] {
        let path = custom ? "\(base)/personalized/newsong?limit=\(limit)"
                          : "https://music.163.com/api/personalized/newsong?limit=\(limit)"
        let resp = try await HTTPClient.shared.get(path, headers: Self.officialHeaders)
        let arr = jArr(jDict(resp.jsonObject)?["result"])
        return arr.compactMap { item in
            guard let d = jDict(item) else { return nil }
            if let inner = d["song"], let song = Self.mapSong(inner) {
                var copy = song
                if copy.picURL == nil { copy.picURL = jStr(d["picUrl"]) }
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
            let p = jDict(jDict(resp.jsonObject)?["playlist"])
            let info = OnlinePlaylist(id: id,
                                      name: jStr(p?["name"]) ?? "歌单",
                                      coverURL: jStr(p?["coverImgUrl"]),
                                      trackCount: jInt(p?["trackCount"]) ?? 0,
                                      playCount: jInt(p?["playCount"]) ?? 0)
            var songs = jArr(p?["tracks"]).compactMap { Self.mapSong($0) }
            if songs.count < min(info.trackCount, limit) {
                let u2 = "\(base)/playlist/track/all?id=\(id)&limit=\(limit)&offset=\(songs.count)"
                if let resp2 = try? await HTTPClient.shared.get(u2, headers: Self.officialHeaders),
                   let root2 = resp2.jsonObject,
                   let arr = jArrOpt(root2["songs"]), !arr.isEmpty {
                    let more = arr.compactMap { Self.mapSong($0) }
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
        let p = jDict(jDict(resp.jsonObject)?["playlist"])
        let info = OnlinePlaylist(id: id,
                                  name: jStr(p?["name"]) ?? "歌单",
                                  coverURL: jStr(p?["coverImgUrl"]),
                                  trackCount: jInt(p?["trackCount"]) ?? 0,
                                  playCount: jInt(p?["playCount"]) ?? 0)
        let songs = jArr(p?["tracks"]).compactMap { Self.mapSong($0) }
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
        guard let root = resp.jsonObject else { return ("", nil) }
        let lrc = jStr(root.dig("lrc.lyric")) ?? ""
        let tr = jStr(root.dig("tlyric.lyric"))
        return (lrc, (tr?.isEmpty ?? true) ? nil : tr)
    }

    // MARK: - 播放地址

    func songURL(id: String, quality: AudioQuality) async throws -> URL? {
        if custom {
            let u = "\(base)/song/url/v1?id=\(id)&level=\(quality.rawValue)"
            let resp = try await HTTPClient.shared.get(u, headers: Self.officialHeaders)
            if let s = Self.firstURL(resp.jsonObject), let real = URL(string: s) { return real }
            let u2 = "\(base)/song/url?id=\(id)&br=\(Self.br(quality))"
            let resp2 = try await HTTPClient.shared.get(u2, headers: Self.officialHeaders)
            if let s = Self.firstURL(resp2.jsonObject), let real = URL(string: s) { return real }
            return nil
        }

        let json = try await Weapi.post(path: "/weapi/song/enhance/player/url/v1",
                                        params: [
                                            "ids": "[\(id)]",
                                            "level": quality.rawValue,
                                            "encodeType": "aac",
                                            "csrf_token": ""
                                        ])
        if let s = Self.firstURL(json), !s.isEmpty, let real = URL(string: s) { return real }
        return nil
    }

    /// 官方外链播放地址（免费/无版权限制曲目可直接获取，付费曲会返回极短占位文件）
    func outerURL(id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        var comps = URLComponents(string: "https://music.163.com/song/media/outer/url")
        comps?.queryItems = [URLQueryItem(name: "id", value: "\(id).mp3")]
        return comps?.url
    }

    /// 探测地址是否为真实可播放的音频流
    func probePlayable(_ url: URL) async -> URL? {
        var req = URLRequest(url: url)
        req.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        req.setValue(Self.ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.timeoutInterval = 12
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return nil }
            guard (200...299).contains(http.statusCode) else { return nil }
            let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let okType = mime.contains("audio") || mime.contains("mpeg") || mime.contains("octet-stream")
            guard okType else { return nil }
            // 付费曲会返回几百字节的错误占位文件
            guard data.count > 1024 else { return nil }
            return http.url ?? url
        } catch {
            return nil
        }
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
        guard let root = json else { return nil }
        let arr = jArr(root["data"])
        guard let first = arr.first else { return nil }
        let u = jStr(jDict(first)?["url"])
        if let u, !u.isEmpty { return u }
        return nil
    }
}
