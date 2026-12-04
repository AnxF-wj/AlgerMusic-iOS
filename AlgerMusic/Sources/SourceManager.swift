import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SourceManager: ObservableObject {
    @Published private(set) var sources: [LXSource] = []
    @Published var lastError: String?
    @Published var importing = false

    private var engines: [String: LXScriptEngine] = [:]
    private let stateURL: URL
    private let dirURL: URL

    private struct Persisted: Codable {
        var sources: [LXSource]
    }

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dirURL = docs.appendingPathComponent("Sources", isDirectory: true)
        stateURL = docs.appendingPathComponent("sources.json")
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        load()
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let p = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        sources = p.sources
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Persisted(sources: sources))
            try data.write(to: stateURL, options: .atomic)
        } catch {
            print("save sources failed: \(error)")
        }
    }

    // MARK: - 增删改

    func setEnabled(_ id: String, enabled: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[idx].enabled = enabled
        if !enabled { engines[id]?.stop(); engines[id] = nil }
        save()
    }

    func remove(_ id: String) {
        engines[id]?.stop()
        engines[id] = nil
        sources.removeAll { $0.id == id }
        save()
    }

    func rename(_ id: String, name: String) {
        guard let idx = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[idx].name = name
        save()
    }

    // MARK: - 导入

    /// 校验脚本是否包含 lx 协议特征
    static func looksLikeLXScript(_ text: String) -> Bool {
        let t = text
        return t.contains("lx.EVENT_NAMES") || t.contains("globalThis.lx") || t.contains("EVENT_NAMES")
            || t.contains("lx.on(") || t.contains("lx.send(") || t.contains("utils.crypto")
    }

    static func parseMeta(_ script: String) -> (name: String?, author: String?, desc: String?, version: String?) {
        var name: String?
        var author: String?
        var desc: String?
        var version: String?
        let head = script.components(separatedBy: .newlines).prefix(40).joined(separator: "\n")
        let patterns: [(String, (String) -> Void)] = [
            ("@name\\s+(.+)", { name = $0 }),
            ("@author\\s+(.+)", { author = $0 }),
            ("@description\\s+(.+)", { desc = $0 }),
            ("@version\\s+(.+)", { version = $0 })
        ]
        for (pattern, assign) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let ns = head as NSString
                if let m = regex.firstMatch(in: head, options: [], range: NSRange(location: 0, length: ns.length)),
                   m.numberOfRanges > 1 {
                    let value = ns.substring(with: m.range(at: 1))
                        .replacingOccurrences(of: "*/", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !value.isEmpty { assign(value) }
                }
            }
        }
        return (name, author, desc, version)
    }

    @discardableResult
    func importScript(_ raw: String, preferredName: String? = nil, remoteURL: String? = nil) async throws -> LXSource {
        let text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 20 else { throw SourceError.empty }
        guard Self.looksLikeLXScript(text) else { throw SourceError.notLXScript }

        let meta = Self.parseMeta(text)
        let displayName = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? preferredName! : (meta.name ?? "自定义音源")

        // 通过实际运行校验脚本可用性
        let engine = LXScriptEngine(script: text, name: displayName)
        let error = await engine.start()
        if let error {
            throw SourceError.runtime(error)
        }
        let keys = Array(engine.meta.sources.keys).sorted()
        engine.stop()

        if let existing = sources.firstIndex(where: { $0.name == displayName && $0.script == text }) {
            sources[existing].addedAt = Date().timeIntervalSince1970
            if let remoteURL { sources[existing].remoteURL = remoteURL }
            save()
            return sources[existing]
        }

        let source = LXSource(name: displayName,
                              author: meta.author ?? "",
                              version: meta.version ?? "",
                              desc: meta.desc ?? (keys.isEmpty ? "" : "支持：" + keys.joined(separator: "/")),
                              script: text,
                              enabled: true,
                              supportedSources: keys,
                              remoteURL: remoteURL,
                              updatedAt: Date().timeIntervalSince1970)
        sources.insert(source, at: 0)
        save()
        try? text.write(to: dirURL.appendingPathComponent("\(source.id).js"), atomically: true, encoding: .utf8)
        return source
    }

    @discardableResult
    func importFromURL(_ urlString: String) async throws -> LXSource {
        var s = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { throw SourceError.invalidURL }
        if !s.lowercased().hasPrefix("http") && !s.lowercased().hasPrefix("https") {
            s = "https://" + s
        }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw SourceError.invalidURL
        }
        importing = true
        defer { importing = false }
        let resp = try await HTTPClient.shared.get(s, headers: [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15"
        ], timeout: 30)
        guard resp.status == 200 else { throw SourceError.http(resp.status) }
        let text = resp.text
        guard !text.isEmpty else { throw SourceError.empty }
        var suggested: String? = nil
        if let host = url.host {
            suggested = host.replacingOccurrences(of: "www.", with: "")
        }
        let meta = Self.parseMeta(text)
        return try await importScript(text, preferredName: meta.name ?? suggested, remoteURL: s)
    }

    @discardableResult
    func importFromFile(url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else { throw SourceError.encoding }
        return text
    }

    // MARK: - 更新（在线链接导入的音源）

    /// 从来源链接重新拉取脚本并热替换，失败时保留旧脚本不动
    func update(_ id: String) async throws -> (source: LXSource, changed: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == id }) else { throw SourceError.empty }
        let old = sources[idx]
        guard let remote = old.remoteURL, !remote.isEmpty else { throw SourceError.noRemote }

        importing = true
        defer { importing = false }

        var urlString = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !urlString.lowercased().hasPrefix("http") { urlString = "https://" + urlString }
        guard let url = URL(string: urlString) else { throw SourceError.invalidURL }

        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        // 绕过中间缓存，确保拿到最新脚本
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw SourceError.http(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SourceError.empty
        }
        let clean = text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.looksLikeLXScript(clean) else { throw SourceError.notLXScript }

        // 新脚本必须能在沙箱里跑起来才替换
        let probe = LXScriptEngine(script: clean, name: old.name)
        if let err = await probe.start() {
            probe.stop()
            throw SourceError.runtime(err)
        }
        let keys = Array(probe.meta.sources.keys).sorted()
        probe.stop()

        let changed = clean != old.script
        let meta = Self.parseMeta(clean)
        sources[idx].script = clean
        sources[idx].version = meta.version ?? old.version
        sources[idx].author = meta.author ?? old.author
        sources[idx].desc = meta.desc ?? old.desc
        sources[idx].supportedSources = keys
        sources[idx].updatedAt = Date().timeIntervalSince1970
        engines[idx]?.stop()
        engines[id] = nil
        save()
        try? clean.write(to: dirURL.appendingPathComponent("\(id).js"), atomically: true, encoding: .utf8)
        return (sources[idx], changed)
    }

    /// 批量更新所有在线音源
    func updateAll() async -> (updated: Int, failed: Int) {
        var ok = 0
        var bad = 0
        for src in sources where src.isRemote {
            do {
                let r = try await update(src.id)
                if r.changed { ok += 1 }
            } catch {
                bad += 1
            }
        }
        return (ok, bad)
    }

    // MARK: - 引擎

    func engine(for source: LXSource) async -> LXScriptEngine? {
        if let cached = engines[source.id], cached.started { return cached }
        let engine = LXScriptEngine(script: source.script, name: source.name)
        let error = await engine.start()
        if let error {
            lastError = "\(source.name)：\(error)"
            return nil
        }
        engines[source.id] = engine
        if !engine.meta.sources.isEmpty,
           let idx = sources.firstIndex(where: { $0.id == source.id }) {
            let keys = Array(engine.meta.sources.keys).sorted()
            if Set(keys) != Set(sources[idx].supportedSources) {
                sources[idx].supportedSources = keys
                save()
            }
        }
        return engine
    }

    private func buildMusicInfo(song: Song) -> [String: Any] {
        let info: [String: Any] = [
            "songmid": song.songId,
            "songId": song.songId,
            "id": song.songId,
            "hash": song.songId,
            "copyrightId": song.songId,
            "strMediaMid": song.songId,
            "albumId": "",
            "albumMid": "",
            "name": song.name,
            "singer": song.artist,
            "albumName": song.album,
            "interval": song.duration,
            "source": song.source.lxKey,
            "img": song.picURL ?? ""
        ]
        return info
    }

    // MARK: - 解析

    func resolve(song: Song, quality: AudioQuality) async -> PlaybackResolution? {
        let enabled = sources.filter { $0.enabled }
        guard !enabled.isEmpty else { return nil }

        for src in enabled {
            let supported = src.supportedSources
            if !supported.isEmpty && !supported.contains(song.source.lxKey) { continue }
            guard let engine = await engine(for: src) else { continue }
            guard engine.meta.sources.isEmpty || engine.meta.sources.keys.contains(song.source.lxKey) else { continue }

            let wanted = Self.pickQuality(quality.lxKey, available: engine.meta.qualities[song.source.lxKey] ?? [])
            let info: [String: Any] = ["type": wanted, "musicInfo": buildMusicInfo(song: song)]
            let result = await engine.invoke(action: "musicUrl", source: song.source.lxKey, info: info)
            guard case .success(let value) = result else { continue }
            guard let urlString = Self.extractURL(from: value), let url = Self.makeURL(urlString) else { continue }
            var headers: [String: String] = [:]
            if let dict = value as? [String: Any], let h = dict["headers"] as? [String: Any] {
                for (k, v) in h { if let s = v as? String { headers[k] = s } }
            }
            if headers.isEmpty {
                headers = ["User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"]
            }
            return PlaybackResolution(url: url, headers: headers)
        }
        return nil
    }

    func fetchLyric(song: Song, translation: Bool = true) async -> (String, String?)? {
        let enabled = sources.filter { $0.enabled }
        for src in enabled {
            let supported = src.supportedSources
            if !supported.isEmpty && !supported.contains(song.source.lxKey) { continue }
            guard let engine = await engine(for: src) else { continue }
            let info: [String: Any] = ["type": translation ? "translation" : "lyric", "musicInfo": buildMusicInfo(song: song)]
            let result = await engine.invoke(action: "lyric", source: song.source.lxKey, info: info)
            guard case .success(let value) = result, let dict = value as? [String: Any] else { continue }
            let lyric = dict["lyric"] as? String ?? ""
            let tr = dict["tlyric"] as? String ?? dict["translation"] as? String
            if !lyric.isEmpty {
                return (lyric, (tr?.isEmpty ?? true) ? nil : tr)
            }
        }
        return nil
    }

    /// 音源返回的地址可能含空格/中文，宽容处理
    static func makeURL(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = URL(string: t), u.scheme != nil { return u }
        if let enc = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let u = URL(string: enc), u.scheme != nil { return u }
        return nil
    }

    /// 按音源声明的音质列表，挑一个最接近用户期望且真实可用的档位
    static func pickQuality(_ wanted: String, available: [String]) -> String {
        guard !available.isEmpty else { return wanted }
        if available.contains(wanted) { return wanted }
        let order = ["128k", "192k", "320k", "flac", "flac24bit", "hires", "atmos", "master"]
        let wantedRank = order.firstIndex(of: wanted) ?? 2
        let candidates = available.compactMap { q -> (String, Int)? in
            guard let r = order.firstIndex(of: q) else { return nil }
            return (q, r)
        }.sorted { $0.1 < $1.1 }
        if let lower = candidates.last(where: { $0.1 <= wantedRank }) { return lower.0 }
        if let lowest = candidates.first { return lowest.0 }
        return wanted
    }

    static func extractURL(from value: Any) -> String? {        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t.hasPrefix("http://") || t.hasPrefix("https://")) ? t : nil
        }
        if let d = value as? [String: Any] {
            for key in ["url", "musicUrl", "src", "link"] {
                if let s = d[key] as? String, s.hasPrefix("http") { return s }
            }
            if let data = d["data"] as? [String: Any] {
                for key in ["url", "musicUrl", "src"] {
                    if let s = data[key] as? String, s.hasPrefix("http") { return s }
                }
            }
        }
        return nil
    }

    func test(_ source: LXSource) async -> String {
        let engine = LXScriptEngine(script: source.script, name: source.name)
        let error = await engine.start()
        if let error {
            engine.stop()
            return "❌ " + error
        }
        let keys = engine.meta.sources.keys.sorted()
        engine.stop()
        if keys.isEmpty {
            return "✅ 脚本可加载（未声明音源列表）"
        }
        let names = keys.map { "\($0)" }.joined(separator: "、")
        return "✅ 加载成功，可用音源：\(names)"
    }
}

enum SourceError: LocalizedError {
    case empty
    case notLXScript
    case invalidURL
    case encoding
    case http(Int)
    case runtime(String)
    case noRemote

    var errorDescription: String? {
        switch self {
        case .empty: return "内容为空，请检查脚本"
        case .notLXScript: return "不是有效的 lx 音源脚本（缺少 lx.EVENT_NAMES 等特征）"
        case .invalidURL: return "链接格式不正确"
        case .encoding: return "文件不是 UTF-8 文本"
        case .http(let code): return "下载失败（HTTP \(code)）"
        case .runtime(let msg): return "脚本运行失败：\(msg)"
        case .noRemote: return "该音源不是通过链接导入，无法在线更新"
        }
    }
}
