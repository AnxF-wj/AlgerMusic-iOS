import Foundation

// MARK: - 音源标识

enum MusicSourceKey: String, Codable, CaseIterable {
    case netease = "netease"
    case kuwo = "kuwo"
    case kugou = "kugou"
    case tencent = "tencent"
    case migu = "migu"

    var lxKey: String {
        switch self {
        case .netease: return "wy"
        case .kuwo: return "kw"
        case .kugou: return "kg"
        case .tencent: return "tx"
        case .migu: return "mg"
        }
    }

    var label: String {
        switch self {
        case .netease: return "网易云"
        case .kuwo: return "酷我"
        case .kugou: return "酷狗"
        case .tencent: return "QQ 音乐"
        case .migu: return "咪咕"
        }
    }

    var color: String {
        switch self {
        case .netease: return "E8453C"
        case .kuwo: return "2E9BF0"
        case .kugou: return "2FA7F7"
        case .tencent: return "31C27C"
        case .migu: return "FF6A00"
        }
    }

    static func fromLX(_ key: String) -> MusicSourceKey? {
        switch key.lowercased() {
        case "wy", "netease": return .netease
        case "kw", "kuwo": return .kuwo
        case "kg", "kugou": return .kugou
        case "tx", "tencent": return .tencent
        case "mg", "migu": return .migu
        default: return nil
        }
    }
}

// MARK: - 歌曲

struct Song: Identifiable, Codable, Hashable {
    var id: String
    var songId: String
    var name: String
    var artist: String
    var album: String
    var picURL: String?
    var duration: Double
    var source: MusicSourceKey

    init(songId: String,
         name: String,
         artist: String,
         album: String = "",
         picURL: String? = nil,
         duration: Double = 0,
         source: MusicSourceKey = .netease) {
        self.songId = songId
        self.name = name
        self.artist = artist
        self.album = album
        self.picURL = picURL
        self.duration = duration
        self.source = source
        self.id = "\(source.rawValue)-\(songId)"
    }

    enum CodingKeys: String, CodingKey {
        case id, songId, name, artist, album, picURL, duration, source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        songId = try c.decode(String.self, forKey: .songId)
        name = try c.decode(String.self, forKey: .name)
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? "未知歌手"
        album = try c.decodeIfPresent(String.self, forKey: .album) ?? ""
        picURL = try c.decodeIfPresent(String.self, forKey: .picURL)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        source = try c.decodeIfPresent(MusicSourceKey.self, forKey: .source) ?? .netease
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "\(source.rawValue)-\(songId)"
    }

    var durationText: String {
        guard duration > 0 else { return "--:--" }
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - 歌单

struct UserPlaylist: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var songs: [Song]
    var createdAt: Double

    init(id: String = UUID().uuidString, name: String, songs: [Song] = [], createdAt: Double = Date().timeIntervalSince1970) {
        self.id = id
        self.name = name
        self.songs = songs
        self.createdAt = createdAt
    }
}

struct OnlinePlaylist: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var coverURL: String?
    var trackCount: Int
    var playCount: Int

    var playCountText: String {
        if playCount >= 100_000_000 { return String(format: "%.1f亿", Double(playCount) / 100_000_000) }
        if playCount >= 10_000 { return String(format: "%.1f万", Double(playCount) / 10_000) }
        return "\(playCount)"
    }
}

// MARK: - 音源脚本

struct LXSource: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var author: String
    var version: String
    var desc: String
    var script: String
    var enabled: Bool
    var addedAt: Double
    var supportedSources: [String]
    /// 通过在线链接导入时记录来源，用于「更新」重新拉取
    var remoteURL: String?
    /// 最近一次更新（或导入）的时间戳
    var updatedAt: Double?

    init(id: String = UUID().uuidString,
         name: String,
         author: String = "",
         version: String = "",
         desc: String = "",
         script: String,
         enabled: Bool = true,
         addedAt: Double = Date().timeIntervalSince1970,
         supportedSources: [String] = [],
         remoteURL: String? = nil,
         updatedAt: Double? = nil) {
        self.id = id
        self.name = name
        self.author = author
        self.version = version
        self.desc = desc
        self.script = script
        self.enabled = enabled
        self.addedAt = addedAt
        self.supportedSources = supportedSources
        self.remoteURL = remoteURL
        self.updatedAt = updatedAt
    }

    var isRemote: Bool { !(remoteURL ?? "").isEmpty }

    var updatedText: String {
        let t = updatedAt ?? addedAt
        guard t > 0 else { return "" }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }
}

// MARK: - 歌词

struct LyricLine: Identifiable, Hashable {
    let id = UUID()
    var time: Double
    var text: String
}

struct LyricResult {
    var lines: [LyricLine] = []
    var translation: [Double: String] = [:]
    var raw: String = ""
    var isEmpty: Bool { lines.isEmpty }
}

// MARK: - 播放模式

enum PlayMode: String, Codable, CaseIterable {
    case loop
    case single
    case shuffle

    var label: String {
        switch self {
        case .loop: return "列表循环"
        case .single: return "单曲循环"
        case .shuffle: return "随机播放"
        }
    }

    var icon: String {
        switch self {
        case .loop: return "repeat"
        case .single: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    var next: PlayMode {
        switch self {
        case .loop: return .single
        case .single: return .shuffle
        case .shuffle: return .loop
        }
    }
}

// MARK: - 音质

enum AudioQuality: String, Codable, CaseIterable {
    case standard
    case higher
    case exhigh
    case lossless

    var label: String {
        switch self {
        case .standard: return "标准 128K"
        case .higher: return "较高 192K"
        case .exhigh: return "极高 320K"
        case .lossless: return "无损 FLAC"
        }
    }

    var lxKey: String {
        switch self {
        case .standard: return "128k"
        case .higher: return "192k"
        case .exhigh: return "320k"
        case .lossless: return "flac"
        }
    }
}

// MARK: - 设置

struct AppSettings: Codable {
    var apiBase: String = ""
    var quality: AudioQuality = .exhigh
    var playMode: PlayMode = .loop
    var preferJSSource: Bool = true
    var showTranslation: Bool = true
    var autoPlayNext: Bool = true
    var lastVolume: Double = 0.9

    init() {}

    enum CodingKeys: String, CodingKey {
        case apiBase, quality, playMode, preferJSSource, showTranslation, autoPlayNext, lastVolume
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiBase = try c.decodeIfPresent(String.self, forKey: .apiBase) ?? ""
        quality = try c.decodeIfPresent(AudioQuality.self, forKey: .quality) ?? .exhigh
        playMode = try c.decodeIfPresent(PlayMode.self, forKey: .playMode) ?? .loop
        preferJSSource = try c.decodeIfPresent(Bool.self, forKey: .preferJSSource) ?? true
        showTranslation = try c.decodeIfPresent(Bool.self, forKey: .showTranslation) ?? true
        autoPlayNext = try c.decodeIfPresent(Bool.self, forKey: .autoPlayNext) ?? true
        lastVolume = try c.decodeIfPresent(Double.self, forKey: .lastVolume) ?? 0.9
    }
}

// MARK: - 通用

struct HotKeyword: Identifiable {
    var id: String { word }
    var word: String
}
