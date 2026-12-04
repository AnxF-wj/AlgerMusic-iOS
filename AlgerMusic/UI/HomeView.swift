import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: Player

    @State private var recentKeyword: String = ""

    private let hotWords = ["周杰伦", "林俊杰", "告五人", "Taylor Swift", "薛之谦", "华语流行", "纯音乐", "陈奕迅"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                hotSection

                if library.recommendPlaylists.isEmpty && library.isLoading {
                    loadingView
                } else {
                    if !library.recommendPlaylists.isEmpty {
                        recommendSection
                    }
                    if !library.toplists.isEmpty {
                        toplistSection
                    }
                    if !library.newSongs.isEmpty {
                        newSongSection
                    }
                    if let err = library.errorText, library.recommendPlaylists.isEmpty {
                        errorView(err)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationBarHidden(true)
        .refreshable {
            await library.refresh(apiBase: store.settings.apiBase, force: true)
        }
        .task {
            await library.refresh(apiBase: store.settings.apiBase)
            #if DEBUG
            await smokeAutoplayIfNeeded()
            #endif
        }
    }

    #if DEBUG
    /// CI 冒烟测试用：带 -alger-autoplay 启动时自动播一首，验证播放链路不崩
    @MainActor
    private func smokeAutoplayIfNeeded() async {
        guard ProcessInfo.processInfo.arguments.contains("-alger-autoplay") else { return }
        #if DEBUG
        Diag.mark("SMOKE.WAIT", "newSongs=\(library.newSongs.count)")
        #endif
        for _ in 0..<30 {
            if let s = library.newSongs.first {
                Diag.mark("SMOKE.PLAY_TAP", s.name)
                player.play(s, queue: library.newSongs)
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        Diag.mark("SMOKE.NO_SONG")
    }
    #endif

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.faint)
                    Text("发现音乐")
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundColor(Theme.text)
                }
                Spacer()
                ZStack {
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 40, height: 40)
                    Image(systemName: "music.note")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .padding(.top, 8)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour < 6 { return "夜深了，听点安静的" }
        if hour < 12 { return "早上好" }
        if hour < 18 { return "下午好" }
        return "晚上好"
    }

    private var hotSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("热门搜索")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.text)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(hotWords, id: \.self) { word in
                        NavigationLink {
                            SearchResultView(keyword: word)
                        } label: {
                            Text(word)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(Theme.text.opacity(0.9))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(Color.white.opacity(0.07))
                                )
                                .overlay(Capsule().stroke(Color.white.opacity(0.06), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }

    // MARK: - 推荐歌单

    private var recommendSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "推荐歌单", subtitle: "根据你的口味挑选")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(library.recommendPlaylists) { p in
                        NavigationLink {
                            PlaylistDetailView(playlistId: p.id, fallbackName: p.name, fallbackCover: p.coverURL)
                        } label: {
                            PlaylistCard(playlist: p, width: 124)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - 排行榜

    private var toplistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "排行榜", subtitle: "实时更新的热门榜单")
            VStack(spacing: 10) {
                ForEach(library.toplists.prefix(6)) { p in
                    NavigationLink {
                        PlaylistDetailView(playlistId: p.id, fallbackName: p.name, fallbackCover: p.coverURL)
                    } label: {
                        HStack(spacing: 12) {
                            CoverImage(url: p.coverURL, size: 56, radius: 12)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(p.name)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundColor(Theme.text)
                                Text("\(p.trackCount) 首 · \(p.playCountText) 次播放")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Theme.faint)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Theme.faint)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Theme.card.opacity(0.75))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.05), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 新歌

    private var newSongSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "新歌速递", subtitle: "抢先听新上线作品")
            VStack(spacing: 0) {
                ForEach(library.newSongs.prefix(8)) { song in
                    SongRow(song: song) {
                        player.play(song, queue: library.newSongs)
                    }
                }
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView().tint(Theme.accent)
            Text("正在加载").font(.system(size: 12)).foregroundColor(Theme.faint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(Theme.faint)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundColor(Theme.sub)
                .multilineTextAlignment(.center)
            Button("重试") {
                Task { await library.refresh(apiBase: store.settings.apiBase, force: true) }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Theme.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }
}
