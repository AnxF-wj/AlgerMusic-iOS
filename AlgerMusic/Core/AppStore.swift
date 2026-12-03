import Foundation
import SwiftUI

final class AppStore: ObservableObject {
    @Published var favorites: [Song] = []
    @Published var playlists: [UserPlaylist] = []
    @Published var history: [Song] = []
    @Published var settings: AppSettings = AppSettings()

    private let fileURL: URL
    private var saveWork: DispatchWorkItem?

    private struct Persisted: Codable {
        var favorites: [Song]
        var playlists: [UserPlaylist]
        var history: [Song]
        var settings: AppSettings
    }

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = dir.appendingPathComponent("alger-state.json")
        load()
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        if let p = try? decoder.decode(Persisted.self, from: data) {
            favorites = p.favorites
            playlists = p.playlists
            history = p.history
            settings = p.settings
        }
    }

    func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func saveNow() {
        let p = Persisted(favorites: favorites, playlists: playlists, history: history, settings: settings)
        do {
            let data = try JSONEncoder().encode(p)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("save failed: \(error)")
        }
    }

    // MARK: - 收藏

    func isFavorite(_ song: Song) -> Bool {
        favorites.contains { $0.id == song.id }
    }

    func toggleFavorite(_ song: Song) {
        if let idx = favorites.firstIndex(where: { $0.id == song.id }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(song, at: 0)
        }
        scheduleSave()
    }

    // MARK: - 历史

    func addHistory(_ song: Song) {
        history.removeAll { $0.id == song.id }
        history.insert(song, at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        scheduleSave()
    }

    func clearHistory() {
        history.removeAll()
        scheduleSave()
    }

    // MARK: - 歌单

    @discardableResult
    func createPlaylist(name: String) -> UserPlaylist {
        let p = UserPlaylist(name: name)
        playlists.insert(p, at: 0)
        scheduleSave()
        return p
    }

    func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        scheduleSave()
    }

    func renamePlaylist(id: String, name: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = name
        scheduleSave()
    }

    func add(_ song: Song, toPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        if playlists[idx].songs.contains(where: { $0.id == song.id }) { return }
        playlists[idx].songs.append(song)
        scheduleSave()
    }

    func remove(_ song: Song, fromPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].songs.removeAll { $0.id == song.id }
        scheduleSave()
    }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        scheduleSave()
    }
}
