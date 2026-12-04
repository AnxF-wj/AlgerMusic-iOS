import SwiftUI

@main
struct AlgerMusicApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var sources = SourceManager()
    @StateObject private var player = Player()
    @StateObject private var library = MusicLibrary()

    private let resolver = PlaybackResolver()

    init() {
        #if DEBUG
        Diag.install()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(sources)
                .environmentObject(player)
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .onAppear(perform: wire)
        }
    }

    private func wire() {
        resolver.store = store
        resolver.sources = sources
        player.resolver = resolver
        player.store = store
        player.mode = store.settings.playMode
    }
}

struct RootView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var sources: SourceManager
    @EnvironmentObject private var library: MusicLibrary
    @State private var tab: Int = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeView().withMiniPlayer()
            }
            .tabItem { Label("发现", systemImage: "sparkles") }
            .tag(0)

            NavigationStack {
                SearchView().withMiniPlayer()
            }
            .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            .tag(1)

            NavigationStack {
                LibraryView().withMiniPlayer()
            }
            .tabItem { Label("音乐库", systemImage: "music.note.list") }
            .tag(2)

            NavigationStack {
                SettingsView().withMiniPlayer()
            }
            .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
            .tag(3)
        }
        .tint(Theme.accent)
        .fullScreenCover(isPresented: $player.showPlayer) {
            PlayerView()
                .environmentObject(store)
                .environmentObject(sources)
                .environmentObject(library)
                .environmentObject(player)
        }
    }
}

extension View {
    func withMiniPlayer() -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerBar()
        }
        .background(Theme.bg)
    }
}
