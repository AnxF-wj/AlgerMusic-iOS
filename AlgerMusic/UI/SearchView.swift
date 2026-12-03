import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: Player

    @State private var keyword: String = ""
    @State private var submitted: String = ""
    @State private var results: [Song] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var addTarget: Song?
    @FocusState private var focused: Bool

    @AppStorage("alger.recentKeywords") private var recentRaw: String = ""

    private let hotWords = ["周杰伦", "夜曲", "林俊杰", "起风了", "陈奕迅", "Lofi", "钢琴曲", "五月天"]

    private var recentKeywords: [String] {
        recentRaw.components(separatedBy: "|").filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if loading {
                        HStack {
                            Spacer()
                            ProgressView().tint(Theme.accent).padding(.top, 40)
                            Spacer()
                        }
                    } else if !submitted.isEmpty && results.isEmpty {
                        EmptyStateView(icon: "magnifyingglass",
                                       title: errorText == nil ? "没有找到相关歌曲" : "搜索失败",
                                       message: errorText ?? "换个关键词试试")
                    } else if submitted.isEmpty {
                        keywordSection
                    } else {
                        resultSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $addTarget) { song in
            AddToPlaylistSheet(song: song)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.faint)
                TextField("搜索歌曲、歌手、专辑", text: $keyword)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.text)
                    .submitLabel(.search)
                    .focused($focused)
                    .onSubmit { submit() }
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                        submitted = ""
                        results = []
                        focused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(Theme.faint)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )

            Button("搜索") { submit() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(keyword.isEmpty ? Theme.faint : Theme.accent)
                .disabled(keyword.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var keywordSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !recentKeywords.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("最近搜索").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.text)
                        Spacer()
                        Button {
                            recentRaw = ""
                        } label: {
                            Text("清空").font(.system(size: 12)).foregroundColor(Theme.faint)
                        }
                    }
                    FlowChips(items: recentKeywords) { word in
                        keyword = word
                        submit()
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("热门搜索").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.text)
                FlowChips(items: hotWords) { word in
                    keyword = word
                    submit()
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("提示").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.text)
                Text("搜索使用网易云数据源；播放时优先使用你导入的 JS 音源解析地址，若解析失败会尝试内置接口。")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.faint)
                    .lineSpacing(3)
            }
        }
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("搜索结果").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.text)
                Text("\(results.count) 首").font(.system(size: 12)).foregroundColor(Theme.faint)
                Spacer()
                Button {
                    if !results.isEmpty { player.playAll(results) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                        Text("播放全部").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.accentGradient))
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(results.enumerated()), id: \.element.id) { idx, song in
                    SongRow(song: song, index: idx, showCover: false) {
                        player.play(song, queue: results)
                    }
                    .contextMenu {
                        Button { addTarget = song } label: { Label("加入歌单", systemImage: "plus.rectangle.on.rectangle") }
                        Button { player.appendToQueue(song) } label: { Label("下一首播放", systemImage: "text.append") }
                    }
                }
            }
        }
    }

    private func submit() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        focused = false
        submitted = kw
        loading = true
        errorText = nil
        saveRecent(kw)
        Task {
            let list = await library.search(keyword: kw, apiBase: store.settings.apiBase)
            await MainActor.run {
                results = list
                loading = false
                if list.isEmpty { errorText = library.errorText }
            }
        }
    }

    private func saveRecent(_ word: String) {
        var list = recentKeywords
        list.removeAll { $0 == word }
        list.insert(word, at: 0)
        recentRaw = list.prefix(10).joined(separator: "|")
    }
}

// MARK: - 搜索结果页（供外部跳转）

struct SearchResultView: View {
    let keyword: String

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: Player

    @State private var results: [Song] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var addTarget: Song?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if loading {
                    HStack {
                        Spacer()
                        ProgressView().tint(Theme.accent).padding(.top, 40)
                        Spacer()
                    }
                } else if results.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "没有找到相关歌曲", message: errorText)
                } else {
                    HStack {
                        Text("\(results.count) 首").font(.system(size: 12)).foregroundColor(Theme.faint)
                        Spacer()
                        Button {
                            player.playAll(results)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                                Text("播放全部").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Theme.accentGradient))
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { idx, song in
                            SongRow(song: song, index: idx, showCover: false) {
                                player.play(song, queue: results)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationTitle(keyword)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $addTarget) { AddToPlaylistSheet(song: $0) }
    }

    private func load() async {
        loading = true
        let list = await library.search(keyword: keyword, apiBase: store.settings.apiBase)
        results = list
        errorText = list.isEmpty ? library.errorText : nil
        loading = false
    }
}

// MARK: - 流式标签

struct FlowChips: View {
    let items: [String]
    var onTap: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 78), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                Button {
                    onTap(item)
                } label: {
                    Text(item)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text.opacity(0.88))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
