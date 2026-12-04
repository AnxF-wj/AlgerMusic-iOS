import SwiftUI

struct PlayerView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var addTarget: Song?
    @State private var isDragging = false
    @State private var dragValue: Double = 0

    private var song: Song? { player.current }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 6)
                if showLyrics {
                    lyricsPanel
                } else {
                    coverPanel
                }
                Spacer(minLength: 6)
                titleBlock
                progressBlock
                controlBlock
                bottomBar
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 6)
        }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(item: $addTarget) { AddToPlaylistSheet(song: $0) }
    }

    // MARK: - 背景

    private var background: some View {
        ZStack {
            Theme.bgDeep.ignoresSafeArea()
            if let pic = song?.picURL, let url = URL(string: pic), !pic.isEmpty {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
                .blur(radius: 70, opaque: true)
                .opacity(0.5)
                .ignoresSafeArea()
            }
            LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0.82)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    // MARK: - 顶部

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            Spacer()
            VStack(spacing: 2) {
                Text("正在播放")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.faint)
                Text(song?.source.label ?? "Alger Music")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.sub)
            }
            Spacer()
            Menu {
                if let s = song {
                    Button {
                        store.toggleFavorite(s)
                    } label: {
                        Label(store.isFavorite(s) ? "取消收藏" : "收藏", systemImage: "heart")
                    }
                    Button {
                        addTarget = s
                    } label: {
                        Label("加入歌单", systemImage: "plus.rectangle.on.rectangle")
                    }
                }
                Divider()
                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button(String(format: "%gx", rate)) { player.setRate(Float(rate)) }
                    }
                } label: {
                    Label("播放速度", systemImage: "speedometer")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
        }
        .padding(.top, 8)
    }

    // MARK: - 封面

    private var coverPanel: some View {
        VStack {
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.35))
                    .frame(width: coverSize + 26, height: coverSize + 26)
                    .blur(radius: 18)
                CoverImage(url: song?.picURL, size: coverSize, radius: 26)
                    .shadow(color: .black.opacity(0.45), radius: 26, y: 14)
                    .scaleEffect(player.isPlaying ? 1.0 : 0.9)
                    .animation(.spring(response: 0.55, dampingFraction: 0.72), value: player.isPlaying)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private var coverSize: CGFloat {
        let w = UIScreen.main.bounds.width
        return min(w - 110, 300)
    }

    // MARK: - 歌词

    private var lyricsPanel: some View {
        ZStack {
            if player.lyric.lines.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 30, weight: .light))
                        .foregroundColor(Theme.faint)
                    Text(player.isBuffering ? "加载中…" : "暂无歌词")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.faint)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 20) {
                            ForEach(Array(player.lyric.lines.enumerated()), id: \.element.id) { idx, line in
                                VStack(spacing: 4) {
                                    Text(line.text)
                                        .font(.system(size: idx == player.lyricIndex ? 17 : 15,
                                                      weight: idx == player.lyricIndex ? .semibold : .regular))
                                        .foregroundColor(idx == player.lyricIndex ? Theme.text : Theme.text.opacity(0.42))
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                    if store.settings.showTranslation,
                                       let tr = translatedText(for: line),
                                       !tr.isEmpty {
                                        Text(tr)
                                            .font(.system(size: 12))
                                            .foregroundColor(idx == player.lyricIndex ? Theme.accent.opacity(0.9) : Theme.faint)
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                .id(idx)
                                .onTapGesture {
                                    player.seek(to: line.time)
                                }
                            }
                        }
                        .padding(.vertical, 140)
                    }
                    .onChange(of: player.lyricIndex) { newValue in
                        guard newValue >= 0, newValue < player.lyric.lines.count else { return }
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func translatedText(for line: LyricLine) -> String? {
        if let exact = player.lyric.translation[line.time] { return exact }
        for (t, text) in player.lyric.translation where abs(t - line.time) < 0.15 {
            return text
        }
        return nil
    }

    // MARK: - 标题

    private var titleBlock: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                VStack(spacing: 5) {
                    Text(song?.name ?? "未在播放")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    Text(song?.artist ?? "")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.sub)
                        .lineLimit(1)
                }
                Button {
                    if let s = song { store.toggleFavorite(s) }
                } label: {
                    Image(systemName: song.map { store.isFavorite($0) } == true ? "heart.fill" : "heart")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(song.map { store.isFavorite($0) } == true ? Theme.accent2 : Theme.faint)
                        .frame(width: 38, height: 38)
                }
                .disabled(song == nil)
            }

            if let err = player.errorText, !err.isEmpty {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: 0xFF8080))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .padding(.top, 18)
    }

    // MARK: - 进度

    private var progressBlock: some View {
        VStack(spacing: 2) {
            Slider(value: Binding(
                get: { isDragging ? dragValue : player.progress },
                set: { dragValue = $0 }
            ), in: 0...sliderUpperBound, onEditingChanged: { editing in
                if editing {
                    isDragging = true
                    dragValue = player.progress
                } else {
                    isDragging = false
                    player.seek(to: dragValue)
                }
            })
            .tint(Theme.accent)

            HStack {
                Text(timeText(isDragging ? dragValue : player.progress))
                Spacer()
                Text(timeText(player.duration))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(Theme.faint)
            .padding(.horizontal, 4)
        }
        .padding(.top, 10)
    }

    /// duration 可能为 0 或非法，ClosedRange 上界必须是有限正数，否则会直接崩溃
    private var sliderUpperBound: Double {
        let d = player.duration
        guard d.isFinite, d > 1 else { return 1 }
        return d
    }

    private func timeText(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let total = Int(t)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - 控制

    private var controlBlock: some View {
        HStack(spacing: 32) {
            Button {
                player.cycleMode()
            } label: {
                Image(systemName: player.mode.icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Theme.sub)
                    .frame(width: 36, height: 36)
            }

            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .frame(width: 52, height: 52)
            }

            Button {
                player.toggle()
            } label: {
                ZStack {
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 74, height: 74)
                        .shadow(color: Theme.accent.opacity(0.45), radius: 18, y: 6)
                    if player.isBuffering {
                        ProgressView().tint(.white).scaleEffect(1.1)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(.white)
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
            }

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .frame(width: 52, height: 52)
            }

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Theme.sub)
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: - 底部

    private var bottomBar: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { showLyrics.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showLyrics ? "photo" : "text.quote")
                        .font(.system(size: 13, weight: .medium))
                    Text(showLyrics ? "封面" : "歌词")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(Theme.sub)
            }

            Spacer()

            if let s = song, !s.album.isEmpty {
                Text(s.album)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.faint)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
            }

            Spacer()

            Button {
                showQueue = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 13, weight: .medium))
                    Text("\(player.queue.count)")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(Theme.sub)
            }
        }
        .padding(.bottom, 8)
    }

    // MARK: - 队列

    private var queueSheet: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(player.queue.enumerated()), id: \.element.id) { idx, s in
                            Button {
                                player.play(s, queue: player.queue)
                                showQueue = false
                            } label: {
                                HStack(spacing: 10) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 12, design: .rounded))
                                        .foregroundColor(s.id == player.current?.id ? Theme.accent : Theme.faint)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.name)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundColor(s.id == player.current?.id ? Theme.accent : Theme.text)
                                            .lineLimit(1)
                                        Text(s.artist)
                                            .font(.system(size: 11))
                                            .foregroundColor(Theme.faint)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if s.id == player.current?.id {
                                        Image(systemName: "waveform")
                                            .font(.system(size: 11))
                                            .foregroundColor(Theme.accent)
                                    }
                                }
                                .padding(.vertical, 9)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showQueue = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
