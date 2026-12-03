import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var sources: SourceManager

    @State private var showAPI = false
    @State private var apiDraft = ""

    private var enabledCount: Int { sources.sources.filter { $0.enabled }.count }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profileCard

                card(title: "数据源", icon: "server.rack") {
                    Button {
                        apiDraft = store.settings.apiBase
                        showAPI = true
                    } label: {
                        row(title: "API 服务器", value: store.settings.apiBase.isEmpty ? "官方接口（默认）" : "自定义")
                    }
                    .buttonStyle(.plain)
                    Divider().background(Theme.line)
                    NavigationLink {
                        SourcesView()
                    } label: {
                        row(title: "JS 音源管理", value: enabledCount > 0 ? "已启用 \(enabledCount) 个" : "未导入")
                    }
                    .buttonStyle(.plain)
                    Divider().background(Theme.line)
                    HStack {
                        Text("优先使用 JS 音源解析").font(.system(size: 14)).foregroundColor(Theme.text)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.settings.preferJSSource },
                            set: { v in store.updateSettings { $0.preferJSSource = v } }
                        ))
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                    .padding(.vertical, 4)
                }

                card(title: "播放", icon: "play.circle") {
                    HStack {
                        Text("音质").font(.system(size: 14)).foregroundColor(Theme.text)
                        Spacer()
                        Menu {
                            ForEach(AudioQuality.allCases, id: \.self) { q in
                                Button(q.label) {
                                    store.updateSettings { $0.quality = q }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(store.settings.quality.label)
                                    .font(.system(size: 13))
                                    .foregroundColor(Theme.sub)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(Theme.faint)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    Divider().background(Theme.line)
                    HStack {
                        Text("自动播放下一首").font(.system(size: 14)).foregroundColor(Theme.text)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.settings.autoPlayNext },
                            set: { v in store.updateSettings { $0.autoPlayNext = v } }
                        ))
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                    .padding(.vertical, 4)
                    Divider().background(Theme.line)
                    HStack {
                        Text("显示歌词翻译").font(.system(size: 14)).foregroundColor(Theme.text)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.settings.showTranslation },
                            set: { v in store.updateSettings { $0.showTranslation = v } }
                        ))
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                    .padding(.vertical, 4)
                }

                card(title: "数据", icon: "internaldrive") {
                    Button {
                        store.clearHistory()
                    } label: {
                        row(title: "清空播放历史", value: "\(store.history.count) 条")
                    }
                    .buttonStyle(.plain)
                    Divider().background(Theme.line)
                    Button {
                        store.favorites.removeAll()
                        store.saveNow()
                    } label: {
                        row(title: "清空收藏", value: "\(store.favorites.count) 首")
                    }
                    .buttonStyle(.plain)
                }

                card(title: "关于", icon: "info.circle") {
                    HStack {
                        Text("版本").font(.system(size: 14)).foregroundColor(Theme.text)
                        Spacer()
                        Text("1.0.0").font(.system(size: 13)).foregroundColor(Theme.sub)
                    }
                    .padding(.vertical, 4)
                    Divider().background(Theme.line)
                    Link(destination: URL(string: "https://github.com/algerkong/AlgerMusicPlayer")!) {
                        row(title: "原项目", value: "AlgerMusicPlayer")
                    }
                    Divider().background(Theme.line)
                    Text("本应用为 AlgerMusicPlayer 的 iOS 原生移植版本，支持导入 lx-music 格式的 JS 音源脚本。仅供学习交流，请支持正版音乐。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Theme.faint)
                        .lineSpacing(3)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Theme.pageGradient.ignoresSafeArea())
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showAPI) {
            apiSheet
        }
    }

    private var profileCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.accentGradient)
                    .frame(width: 62, height: 62)
                Image(systemName: "music.note")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Alger Music").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.text)
                Text("iOS 原生版 · 支持 JS 音源").font(.system(size: 12)).foregroundColor(Theme.faint)
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.card.opacity(0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private func card<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.accent)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.faint)
            }
            VStack(spacing: 0) {
                content()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.card.opacity(0.7))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private func row(title: String, value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 14)).foregroundColor(Theme.text)
            Spacer()
            Text(value).font(.system(size: 13)).foregroundColor(Theme.sub).lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.faint)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private var apiSheet: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 14) {
                    Text("留空则使用网易云官方接口。若官方接口受限，可填入自建的 NeteaseCloudMusicApi 地址，例如 http://192.168.1.10:3000")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.faint)
                        .lineSpacing(3)
                    TextField("https://your-api.example.com", text: $apiDraft)
                        .font(.system(size: 14))
                        .foregroundColor(Theme.text)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                    Button {
                        store.updateSettings { $0.apiBase = apiDraft.trimmingCharacters(in: .whitespacesAndNewlines) }
                        showAPI = false
                    } label: {
                        Text("保存").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("API 服务器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAPI = false }
                }
            }
        }
        .presentationDetents([.height(280)])
    }
}
