import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var player: Player

    @State private var segment = 0
    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $segment) {
                Text("我喜欢").tag(0)
                Text("歌单").tag(1)
                Text("历史").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch segment {
                    case 0: favoritesSection
                    case 1: playlistsSection
                    default: historySection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationTitle("音乐库")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if segment == 1 {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        newName = ""
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .alert("新建歌单", isPresented: $showCreate) {
            TextField("歌单名称", text: $newName)
            Button("创建") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.createPlaylist(name: name) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.favorites.isEmpty {
                EmptyStateView(icon: "heart", title: "还没有喜欢的歌曲", message: "在播放页点击爱心即可收藏")
            } else {
                HStack {
                    Text("共 \(store.favorites.count) 首").font(.system(size: 12)).foregroundColor(Theme.faint)
                    Spacer()
                    Button {
                        player.playAll(store.favorites)
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Theme.accentGradient))
                    }
                }
                ForEach(Array(store.favorites.enumerated()), id: \.element.id) { idx, song in
                    SongRow(song: song, index: idx, showCover: true) {
                        player.play(song, queue: store.favorites)
                    }
                }
            }
        }
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                newName = ""
                showCreate = true
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                            .frame(width: 52, height: 52)
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(Theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("新建歌单").font(.system(size: 14.5, weight: .semibold)).foregroundColor(Theme.text)
                        Text("把喜欢的歌收集起来").font(.system(size: 11.5)).foregroundColor(Theme.faint)
                    }
                    Spacer()
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card.opacity(0.6)))
            }
            .buttonStyle(.plain)

            if store.playlists.isEmpty {
                EmptyStateView(icon: "music.note.list", title: "还没有自建歌单")
            } else {
                ForEach(store.playlists) { p in
                    NavigationLink {
                        UserPlaylistView(playlist: p)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.accentGradient.opacity(0.85))
                                    .frame(width: 52, height: 52)
                                Image(systemName: "music.note.list")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.name).font(.system(size: 14.5, weight: .semibold)).foregroundColor(Theme.text)
                                Text("\(p.songs.count) 首").font(.system(size: 11.5)).foregroundColor(Theme.faint)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.faint)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card.opacity(0.6)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.history.isEmpty {
                EmptyStateView(icon: "clock", title: "暂无播放记录")
            } else {
                HStack {
                    Text("最近 \(store.history.count) 首").font(.system(size: 12)).foregroundColor(Theme.faint)
                    Spacer()
                    Button("清空") { store.clearHistory() }
                        .font(.system(size: 12))
                        .foregroundColor(Theme.faint)
                }
                ForEach(Array(store.history.enumerated()), id: \.element.id) { idx, song in
                    SongRow(song: song, index: idx, showCover: true) {
                        player.play(song, queue: store.history)
                    }
                }
            }
        }
    }
}
