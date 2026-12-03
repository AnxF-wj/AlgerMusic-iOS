import SwiftUI

struct PlaylistDetailView: View {
    let playlistId: String
    var fallbackName: String = "歌单"
    var fallbackCover: String? = nil

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: Player

    @State private var info: OnlinePlaylist?
    @State private var songs: [Song] = []
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if loading {
                    ProgressView().tint(Theme.accent).padding(.vertical, 50)
                } else if songs.isEmpty {
                    EmptyStateView(icon: "music.note", title: "歌单暂无歌曲", message: errorText)
                } else {
                    songList
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var header: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                CoverImage(url: info?.coverURL ?? fallbackCover, size: 130, radius: 16)
                    .shadow(color: Theme.accent.opacity(0.25), radius: 20, y: 8)
                VStack(alignment: .leading, spacing: 8) {
                    Text(info?.name ?? fallbackName)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(Theme.text)
                        .lineLimit(3)
                    Text("\(info?.trackCount ?? songs.count) 首 · \(info?.playCountText ?? "0") 次播放")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.faint)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        Button {
                            guard !songs.isEmpty else { return }
                            player.playAll(songs)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                                Text("播放全部").font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Theme.accentGradient))
                        }
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    private var songList: some View {
        VStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                SongRow(song: song, index: idx, showCover: false) {
                    player.play(song, queue: songs)
                }
            }
        }
    }

    private func load() async {
        guard songs.isEmpty else { return }
        loading = true
        let result = await library.playlist(id: playlistId, apiBase: store.settings.apiBase)
        if let r = result {
            info = r.0
            songs = r.1
            errorText = r.1.isEmpty ? "该歌单暂时无法获取歌曲" : nil
            if let cover = r.0.coverURL {
                songs = songs.map { s -> Song in
                    var m = s
                    if m.picURL == nil { m.picURL = cover }
                    return m
                }
            }
        } else {
            errorText = library.errorText
        }
        loading = false
    }
}

// MARK: - 本地歌单详情

struct UserPlaylistView: View {
    let playlist: UserPlaylist
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var player: Player
    @State private var showRename = false
    @State private var draftName = ""
    @Environment(\.dismiss) private var dismiss

    private var current: UserPlaylist? {
        store.playlists.first { $0.id == playlist.id }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Theme.accentGradient)
                            .frame(width: 120, height: 120)
                        Image(systemName: "music.note.list")
                            .font(.system(size: 42, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    Text(playlist.name)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Theme.text)
                    Text("\(current?.songs.count ?? 0) 首")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.faint)
                    if let songs = current?.songs, !songs.isEmpty {
                        Button {
                            player.playAll(songs)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                                Text("播放全部").font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Theme.accentGradient))
                        }
                    }
                }
                .padding(.top, 12)

                if let songs = current?.songs, !songs.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                            SongRow(song: song, index: idx, showCover: false) {
                                player.play(song, queue: songs)
                            }
                            .contextMenu {
                                Button(role: .destructive) {
                                    store.remove(song, fromPlaylist: playlist.id)
                                } label: {
                                    Label("从歌单移除", systemImage: "trash")
                                }
                            }
                        }
                    }
                } else {
                    EmptyStateView(icon: "music.note", title: "歌单还是空的", message: "在歌曲菜单里选择「加入歌单」即可添加")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        draftName = playlist.name
                        showRename = true
                    } label: {
                        Label("重命名", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        store.deletePlaylist(id: playlist.id)
                        dismiss()
                    } label: {
                        Label("删除歌单", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(Theme.text)
                }
            }
        }
        .alert("重命名歌单", isPresented: $showRename) {
            TextField("名称", text: $draftName)
            Button("保存") {
                let name = draftName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.renamePlaylist(id: playlist.id, name: name) }
            }
            Button("取消", role: .cancel) {}
        }
    }
}
