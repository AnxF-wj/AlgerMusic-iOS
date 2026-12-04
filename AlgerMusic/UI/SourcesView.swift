import SwiftUI
import UniformTypeIdentifiers

struct SourcesView: View {
    @EnvironmentObject private var sources: SourceManager

    @State private var showPaste = false
    @State private var showURL = false
    @State private var showFile = false
    @State private var toast: String?
    @State private var busyId: String?
    @State private var updatingId: String?

    var body: some View {
        ZStack {
            Theme.pageGradient.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    intro

                    if sources.sources.isEmpty {
                        emptyCard
                    } else {
                        ForEach(sources.sources) { source in
                            sourceCard(source)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }

            if let t = toast {
                VStack {
                    Spacer()
                    Text(t)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                        .padding(.bottom, 40)
                }
                .transition(.opacity)
            }
        }
        .navigationTitle("JS 音源")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showPaste = true } label: { Label("粘贴脚本代码", systemImage: "doc.on.clipboard") }
                    Button { showURL = true } label: { Label("从链接导入", systemImage: "link") }
                    Button { showFile = true } label: { Label("从文件导入", systemImage: "folder") }
                    if sources.sources.contains(where: { $0.isRemote }) {
                        Divider()
                        Button { runUpdateAll() } label: { Label("更新全部在线音源", systemImage: "arrow.triangle.2.circlepath") }
                            .disabled(updatingId != nil)
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showPaste) {
            PasteSourceSheet()
        }
        .sheet(isPresented: $showURL) {
            URLSourceSheet()
        }
        .fileImporter(isPresented: $showFile,
                      allowedContentTypes: [UTType(filenameExtension: "js") ?? .plainText, .plainText, .text],
                      allowsMultipleSelection: false) { result in
            handleFile(result)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .foregroundColor(Theme.accent)
                Text("兼容 lx-music 音源协议").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.text)
            }
            Text("支持导入 .js 脚本：可从剪贴板粘贴代码、填写在线链接或选择本地文件。脚本在独立的 JavaScriptCore 沙箱中运行，已实现 lx.on / lx.send / lx.request / utils.crypto(AES/RSA/MD5) / utils.buffer / utils.zlib。")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.faint)
                .lineSpacing(3.5)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.card.opacity(0.7))
        )
    }

    private var emptyCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(Theme.faint)
            Text("还没有导入音源")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.sub)
            Text("没有音源时，播放会尝试使用内置接口；导入音源后可解析更多歌曲与高音质。")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.faint)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("粘贴代码") { showPaste = true }
                    .buttonStyle(CompactButtonStyle())
                Button("在线链接") { showURL = true }
                    .buttonStyle(CompactButtonStyle())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.card.opacity(0.55))
        )
    }

    private func sourceCard(_ source: LXSource) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Theme.accentGradient.opacity(0.9))
                        .frame(width: 40, height: 40)
                    Image(systemName: "curlybraces")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !source.author.isEmpty {
                            Text(source.author)
                        }
                        if !source.version.isEmpty {
                            Text("v\(source.version)")
                        }
                        if !source.supportedSources.isEmpty {
                            Text(source.supportedSources.joined(separator: "/"))
                        }
                        if source.isRemote {
                            Text("在线")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(Theme.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Theme.accent.opacity(0.16)))
                        }
                    }
                    .font(.system(size: 10.5))
                    .foregroundColor(Theme.faint)
                    .lineLimit(1)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { source.enabled },
                    set: { v in sources.setEnabled(source.id, enabled: v) }
                ))
                .labelsHidden()
                .tint(Theme.accent)
            }

            if source.isRemote, !source.updatedText.isEmpty {
                Text("更新于 \(source.updatedText)")
                    .font(.system(size: 10.5))
                    .foregroundColor(Theme.faint.opacity(0.9))
            }

            if !source.desc.isEmpty {
                Text(source.desc)
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.faint)
                    .lineLimit(2)
            }

            HStack(spacing: 14) {
                Button {
                    runTest(source)
                } label: {
                    HStack(spacing: 4) {
                        if busyId == source.id {
                            ProgressView().tint(Theme.faint).scaleEffect(0.6).frame(width: 12, height: 12)
                        } else {
                            Image(systemName: "waveform.path.ecg").font(.system(size: 10, weight: .semibold))
                        }
                        Text("测试").font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(Theme.sub)
                }
                .buttonStyle(.plain)

                if source.isRemote {
                    Button {
                        runUpdate(source)
                    } label: {
                        HStack(spacing: 4) {
                            if updatingId == source.id {
                                ProgressView().tint(Theme.faint).scaleEffect(0.6).frame(width: 12, height: 12)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10, weight: .semibold))
                            }
                            Text("更新").font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(updatingId != nil)
                }

                Button {
                    UIPasteboard.general.string = source.script
                    showToast("脚本已复制")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc").font(.system(size: 10, weight: .semibold))
                        Text("复制代码").font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(Theme.sub)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    sources.remove(source.id)
                    showToast("已删除")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash").font(.system(size: 10, weight: .semibold))
                        Text("删除").font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(Color(hex: 0xFF6B6B))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.card.opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(source.enabled ? Theme.accent.opacity(0.28) : Color.white.opacity(0.05), lineWidth: 1)
        )
    }

    private func runUpdate(_ source: LXSource) {
        guard updatingId == nil else { return }
        updatingId = source.id
        Task { @MainActor in
            do {
                let r = try await sources.update(source.id)
                updatingId = nil
                let v = r.source.version.isEmpty ? "" : "（v\(r.source.version)）"
                showToast(r.changed ? "已更新\(v)" : "已是最新版本\(v)")
            } catch {
                updatingId = nil
                showToast(error.localizedDescription)
            }
        }
    }

    private func runUpdateAll() {
        guard updatingId == nil else { return }
        updatingId = "__all__"
        Task { @MainActor in
            let r = await sources.updateAll()
            updatingId = nil
            if r.failed == 0 {
                showToast(r.updated == 0 ? "全部已是最新" : "已更新 \(r.updated) 个音源")
            } else {
                showToast("更新完成：\(r.updated) 个成功，\(r.failed) 个失败")
            }
        }
    }

    private func runTest(_ source: LXSource) {
        busyId = source.id
        Task { @MainActor in
            let msg = await sources.test(source)
            busyId = nil
            showToast(msg)
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toast = nil }
        }
    }

    private func handleFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let text = try sources.importFromFile(url: url)
                let name = url.deletingPathExtension().lastPathComponent
                Task { @MainActor in
                    do {
                        let src = try await sources.importScript(text, preferredName: name)
                        showToast("已导入：\(src.name)")
                    } catch {
                        showToast(error.localizedDescription)
                    }
                }
            } catch {
                showToast(error.localizedDescription)
            }
        case .failure(let error):
            showToast(error.localizedDescription)
        }
    }
}

struct CompactButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.16 : 0.1)))
    }
}

// MARK: - 粘贴导入

struct PasteSourceSheet: View {
    @EnvironmentObject private var sources: SourceManager
    @Environment(\.dismiss) private var dismiss

    @State private var code = ""
    @State private var name = ""
    @State private var error: String?
    @State private var working = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: 12) {
                    TextField("音源名称（可留空自动识别）", text: $name)
                        .font(.system(size: 14))
                        .foregroundColor(Theme.text)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))

                    ZStack(alignment: .topLeading) {
                        if code.isEmpty {
                            Text("在此粘贴 lx-music 音源脚本（JS 代码）…")
                                .font(.system(size: 12.5))
                                .foregroundColor(Theme.faint)
                                .padding(14)
                        }
                        TextEditor(text: $code)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(Theme.text)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .focused($focused)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))

                    if let e = error {
                        Text(e)
                            .font(.system(size: 11.5))
                            .foregroundColor(Color(hex: 0xFF8080))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        let clip = UIPasteboard.general.string ?? ""
                        if code.isEmpty && !clip.isEmpty { code = clip }
                    } label: {
                        Text("从剪贴板填充").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CompactButtonStyle())

                    Button {
                        submit()
                    } label: {
                        HStack {
                            if working { ProgressView().tint(.white).scaleEffect(0.8) }
                            Text(working ? "校验中…" : "导入")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(enabled: !code.isEmpty && !working))
                    .disabled(code.isEmpty || working)
                }
                .padding(16)
            }
            .navigationTitle("粘贴导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        working = true
        error = nil
        Task { @MainActor in
            do {
                _ = try await sources.importScript(code, preferredName: name)
                working = false
                dismiss()
            } catch {
                working = false
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - 链接导入

struct URLSourceSheet: View {
    @EnvironmentObject private var sources: SourceManager
    @Environment(\.dismiss) private var dismiss

    @State private var url = ""
    @State private var error: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 14) {
                    Text("填入音源脚本的直链地址（.js 文件或 raw 链接）")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.faint)

                    TextField("https://example.com/source.js", text: $url)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.text)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))

                    if working {
                        HStack(spacing: 8) {
                            ProgressView().tint(Theme.accent).scaleEffect(0.8)
                            Text("正在下载并校验脚本…").font(.system(size: 12)).foregroundColor(Theme.faint)
                        }
                    }

                    if let e = error {
                        Text(e)
                            .font(.system(size: 11.5))
                            .foregroundColor(Color(hex: 0xFF8080))
                    }

                    Button {
                        submit()
                    } label: {
                        Text(working ? "导入中…" : "导入")
                    }
                    .buttonStyle(PrimaryButtonStyle(enabled: !url.isEmpty && !working))
                    .disabled(url.isEmpty || working)

                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("链接导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(300)])
    }

    private func submit() {
        working = true
        error = nil
        Task { @MainActor in
            do {
                _ = try await sources.importFromURL(url)
                working = false
                dismiss()
            } catch {
                working = false
                self.error = error.localizedDescription
            }
        }
    }
}
