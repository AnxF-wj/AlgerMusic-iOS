import SwiftUI

// MARK: - 歌曲行

struct SongRow: View {
    let song: Song
    var index: Int? = nil
    var showCover: Bool = true
    var onTap: () -> Void

    @EnvironmentObject private var player: Player
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if let idx = index {
                    Text("\(idx + 1)")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.faint)
                        .frame(width: 24)
                }
                if showCover {
                    CoverImage(url: song.picURL, size: 46, radius: 10)
                        .overlay(alignment: .bottomTrailing) {
                            if player.current?.id == song.id && player.isPlaying {
                                Image(systemName: "waveform")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(3)
                                    .background(Theme.accent)
                                    .clipShape(Circle())
                                    .offset(x: 3, y: 3)
                            }
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(player.current?.id == song.id ? Theme.accent : Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(song.artist)
                            .lineLimit(1)
                        if !song.album.isEmpty {
                            Text("·")
                            Text(song.album).lineLimit(1)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundColor(Theme.faint)
                }
                Spacer(minLength: 6)
                Text(song.durationText)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundColor(Theme.faint)
                Menu {
                    Button {
                        store.toggleFavorite(song)
                    } label: {
                        Label(store.isFavorite(song) ? "取消收藏" : "收藏", systemImage: "heart")
                    }
                    Button {
                        player.appendToQueue(song)
                    } label: {
                        Label("添加到播放队列", systemImage: "text.append")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15))
                        .foregroundColor(Theme.faint)
                        .frame(width: 28, height: 32)
                        .contentShape(Rectangle())
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 歌单卡片

struct PlaylistCard: View {
    let playlist: OnlinePlaylist
    var width: CGFloat = 128

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
                CoverImage(url: playlist.coverURL, size: width, radius: 14)
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill").font(.system(size: 8, weight: .bold))
                            Text(playlist.playCountText).font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.45))
                        .clipShape(Capsule())
                        .padding(6)
                    }
                Text(playlist.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
        }
    }
}

// MARK: - 迷你播放条

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: Player
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        if let song = player.current {
            HStack(spacing: 10) {
                CoverImage(url: song.picURL, size: 40, radius: 9)
                    .rotationEffect(.degrees(player.isPlaying ? 360 : 0))
                    .animation(player.isPlaying ? .linear(duration: 12).repeatForever(autoreverses: false) : .default, value: player.isPlaying)

                VStack(alignment: .leading, spacing: 2) {
                    Text(song.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                        .offset(x: 0)
                    Text(song.artist)
                        .font(.system(size: 11))
                        .foregroundColor(Theme.faint)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)

                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 15))
                        .foregroundColor(Theme.text)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.card.opacity(0.72))
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    let ratio = player.duration > 0 ? min(1, max(0, player.progress / player.duration)) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.06))
                        Capsule().fill(Theme.accentGradient)
                            .frame(width: max(0, geo.size.width * ratio))
                    }
                    .frame(height: 2.5)
                    .padding(.horizontal, 12)
                }
                .frame(height: 3)
                .offset(y: 1.5)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .padding(.top, 2)
            .contentShape(Rectangle())
            .onTapGesture { player.showPlayer = true }
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onEnded { value in
                        if value.translation.width < -50 { player.next() }
                        else if value.translation.width > 50 { player.previous() }
                    }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - 加入歌单

struct AddToPlaylistSheet: View {
    let song: Song
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                List {
                    Section {
                        ForEach(store.playlists) { p in
                            Button {
                                store.add(song, toPlaylist: p.id)
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: "music.note.list")
                                        .foregroundColor(Theme.accent)
                                    Text(p.name).foregroundColor(Theme.text)
                                    Spacer()
                                    Text("\(p.songs.count) 首").font(.system(size: 12)).foregroundColor(Theme.faint)
                                }
                            }
                        }
                    } header: {
                        Text("我的歌单")
                    }

                    Section {
                        Button {
                            showNew = true
                        } label: {
                            Label("新建歌单", systemImage: "plus.circle.fill")
                                .foregroundColor(Theme.accent)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("添加到歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .alert("新建歌单", isPresented: $showNew) {
                TextField("歌单名称", text: $newName)
                Button("创建") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    let p = store.createPlaylist(name: name)
                    store.add(song, toPlaylist: p.id)
                    newName = ""
                    dismiss()
                }
                Button("取消", role: .cancel) { newName = "" }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 通用容器

struct DarkListBackground: View {
    var body: some View {
        Theme.pageGradient.ignoresSafeArea()
    }
}
