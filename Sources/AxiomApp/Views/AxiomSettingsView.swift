#if os(macOS)
import AppKit
import SwiftUI
import AxiomVersion
import AxiomMath

struct AxiomSettingsView: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("showBilingualTerms") private var showBilingualTerms = true
    @AppStorage("localAIEnabled") private var localAIEnabled = false
    @AppStorage("localAIEndpoint") private var endpoint = "http://127.0.0.1:1234/v1"
    @AppStorage("localAIModel") private var model = ""
    @AppStorage("updateChannel") private var updateChannel = ReleaseVersion.current.channel.rawValue
    @State private var checkingUpdate = false
    @State private var updateStatus = ""
    @State private var updateURL: URL?

    var body: some View {
        TabView {
            Form {
                Picker("外观", selection: $appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                Toggle("学习模式显示中英文术语", isOn: $showBilingualTerms)
                Text("角度、精度和坐标范围保存在每份数学文档中，可在检查器调整。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("通用", systemImage: "gearshape") }

            Form {
                Toggle("启用本机 AI 解释", isOn: $localAIEnabled)
                TextField("服务地址", text: $endpoint)
                    .textContentType(.URL)
                    .disabled(!localAIEnabled)
                TextField("模型名称（留空使用已加载模型）", text: $model)
                    .disabled(!localAIEnabled)
                if localAIEnabled, (try? LocalExplanationService.baseURL(endpoint)) == nil {
                    Label("请输入有效的本机回环地址，例如 http://127.0.0.1:1234/v1。", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text("兼容 LM Studio 等本机服务。在学习模式点击“解释计算结果”后，Axiom 才会发送该公式、结果与计算说明。请使用可信的本机服务。关闭功能不影响计算。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("本机 AI", systemImage: "desktopcomputer") }

            Form {
                LabeledContent("版本", value: ReleaseVersion.current.displayName)
                LabeledContent("构建", value: ReleaseVersion.current.buildNumber)
                Picker("更新渠道", selection: $updateChannel) {
                    Text("Beta 与正式版").tag("beta")
                    Text("仅正式版").tag("stable")
                }
                Link("在 GitHub 查看发行版", destination: URL(string: "https://github.com/airanluo-dot/Axiom/releases")!)
                HStack {
                    Button("检查更新") {
                        checkingUpdate = true
                        updateURL = nil
                        Task {
                            do {
                                if let release = try await UpdateChecker.check(channel: UpdateChannel(rawValue: updateChannel) ?? ReleaseVersion.current.channel) {
                                    updateStatus = "发现更新：\(release.tag)"
                                    updateURL = release.url
                                } else { updateStatus = "当前渠道没有更新版本。" }
                            } catch { updateStatus = "检查失败：\(error.localizedDescription)" }
                            checkingUpdate = false
                        }
                    }.disabled(checkingUpdate)
                    if checkingUpdate { ProgressView().controlSize(.small) }
                    if let updateURL { Link("查看更新", destination: updateURL) }
                }
                if !updateStatus.isEmpty { Text(updateStatus).font(.callout).textSelection(.enabled) }
                Text("版本按语义化版本顺序比较。切换渠道不会降级已安装版本。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("版本", systemImage: "arrow.down.circle") }
        }
        .padding(12)
        .frame(width: 560, height: 350)
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
    }
}

struct AboutAxiomView: View {
    @AppStorage("appearance") private var appearance = "system"
    @State private var showsNotices = false
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("Axiom · 公理").font(.largeTitle.weight(.semibold))
            Text(ReleaseVersion.current.displayName).font(.headline)
            Text("原生数学工作区").font(.title3).foregroundStyle(.secondary)
            Text("离线计算 · 开放文档 · Agent 自动化")
                .foregroundStyle(.secondary)
            LabeledContent("构建", value: ReleaseVersion.current.buildNumber)
                .font(.caption).fixedSize()
            Link("项目与文档", destination: URL(string: "https://github.com/airanluo-dot/Axiom")!)
            Button("第三方许可") { showsNotices = true }
        }
        .padding(36)
        .frame(width: 420)
        .sheet(isPresented: $showsNotices) {
            VStack(alignment: .leading, spacing: 12) {
                Text("第三方许可").font(.title2)
                ScrollView { Text(AxiomThirdPartyNotices.text).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                HStack { Spacer(); Button("完成") { showsNotices = false }.keyboardShortcut(.defaultAction) }
            }.padding(24).frame(width: 680, height: 480)
        }
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
    }
}
#endif
