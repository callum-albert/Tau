import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable var store: TauStore
    @State private var updater = UpdaterService.shared
    @State private var auth = AuthManager.shared

    @State private var compactionEnabled: Bool = true
    @State private var retryEnabled: Bool = true
    @State private var hideThinkingBlock: Bool = false
    @State private var defaultProjectTrust: String = "ask"
    @State private var defaultThinkingLevel: String = "medium"

    @State private var selectedPresetId: String = "deepseek"
    @State private var customProviderId: String = ""
    @State private var apiKeyInput: String = ""

    @AppStorage("tau.appearance") private var appearanceMode: String = "system"
    @AppStorage("tau.fontSize") private var fontSize: Double = 14
    @AppStorage("tau.chatWidthMode") private var chatWidthMode: String = "standard"

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("通用", systemImage: "slider.horizontal.3")
                }

            modelsAuthTab
                .tabItem {
                    Label("模型与认证", systemImage: "key.horizontal")
                }

            piConfigTab
                .tabItem {
                    Label("Pi 配置", systemImage: "cpu")
                }

            updatesTab
                .tabItem {
                    Label("更新", systemImage: "arrow.triangle.2.circlepath")
                }
        }
        .frame(width: 640, height: 480)
        .onAppear {
            loadCurrentSettings()
            auth.reload()
        }
    }

    // MARK: - 1. General Tab

    private var generalTab: some View {
        Form {
            Section("显示设置") {
                Picker("界面主题", selection: $appearanceMode) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("正文字体大小")
                    Spacer()
                    Slider(value: $fontSize, in: 12...18, step: 0.5)
                        .frame(width: 180)
                    Text("\(String(format: "%.1f", fontSize)) pt")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }

                Picker("会话区左右宽度", selection: $chatWidthMode) {
                    Text("紧凑").tag("compact")
                    Text("标准").tag("standard")
                    Text("宽松").tag("wide")
                    Text("铺满").tag("full")
                }
                .pickerStyle(.segmented)
            }

            Section("独立数据目录 (与本机 Pi CLI 隔离)") {
                LabeledContent("Tau 配置目录") {
                    Text(PiRuntimeManager.shared.agentDirectory.path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack {
                    Button("在 Finder 中打开") {
                        try? FileManager.default.createDirectory(at: PiRuntimeManager.shared.agentDirectory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(PiRuntimeManager.shared.agentDirectory)
                    }
                    Button("从本机 ~/.pi/agent 导入登录与模型") {
                        do {
                            let count = try auth.importCredentialsFromLocalPiCLI()
                            if count > 0 {
                                Task { await store.restartRuntime() }
                                store.addToast("已导入 \(count) 个配置文件并重启 Pi", level: "info")
                            } else {
                                store.addToast("本机 ~/.pi/agent 中未找到可导入的凭据", level: "warning")
                            }
                        } catch {
                            store.addToast("导入失败: \(error.localizedDescription)", level: "error")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 2. Models & Auth (/login) Tab

    private var modelsAuthTab: some View {
        Form {
            Section("已登录的 Provider (auth.json)") {
                if auth.credentials.isEmpty {
                    Text("尚未配置任何模型凭据。请在下方添加 API Key 或使用 OAuth 登录。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(auth.credentials) { cred in
                        HStack {
                            Image(systemName: cred.authType == "oauth" ? "person.badge.key.fill" : "key.fill")
                                .foregroundStyle(TauTheme.Colors.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cred.provider)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(cred.authType == "oauth" ? "OAuth 账号授权" : "API Key")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("登出", role: .destructive) {
                                Task {
                                    _ = await auth.logout(provider: cred.provider)
                                    await store.restartRuntime()
                                    store.addToast("已登出 \(cred.provider)", level: "info")
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section("添加模型 API / 登录 (/login)") {
                Picker("选择 Provider", selection: $selectedPresetId) {
                    ForEach(AuthManager.presets) { preset in
                        Text(preset.displayName).tag(preset.id)
                    }
                    Text("自定义 Provider...").tag("__custom__")
                }

                if selectedPresetId == "__custom__" {
                    TextField("Provider ID (例如 openai-compatible)", text: $customProviderId)
                }

                SecureField("输入 API Key (sk-...)", text: $apiKeyInput)

                HStack {
                    Button("保存 API Key") {
                        let target = selectedPresetId == "__custom__" ? customProviderId : selectedPresetId
                        do {
                            try auth.saveAPIKey(provider: target, apiKey: apiKeyInput)
                            apiKeyInput = ""
                            Task { await store.restartRuntime() }
                            store.addToast("已保存 \(target) API Key 并刷新模型", level: "info")
                        } catch {
                            store.addToast(error.localizedDescription, level: "error")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)

                    if let preset = AuthManager.presets.first(where: { $0.id == selectedPresetId }),
                       preset.supportsOAuth {
                        Button {
                            Task {
                                let res = await auth.loginWithOAuth(provider: preset.id)
                                if res.success {
                                    await store.restartRuntime()
                                    store.addToast("\(preset.displayName) 登录成功", level: "info")
                                } else {
                                    store.addToast("登录未完成，请查看下方日志", level: "warning")
                                }
                            }
                        } label: {
                            if auth.isAuthenticating {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("浏览器 OAuth 登录")
                            }
                        }
                        .disabled(auth.isAuthenticating)
                    }
                }

                if !auth.authLog.isEmpty {
                    ScrollView {
                        Text(auth.authLog)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 64)
                }
            }

            Section("自定义模型与中转站 (models.json)") {
                HStack {
                    Text("如需配置自定义 Base URL 或第三方聚合站点，可编辑 models.json。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("编辑 models.json") {
                        if !FileManager.default.fileExists(atPath: auth.modelsFileURL.path) {
                            let template = "{\n  \"providers\": {}\n}\n"
                            try? FileManager.default.createDirectory(at: PiRuntimeManager.shared.agentDirectory, withIntermediateDirectories: true)
                            try? template.write(to: auth.modelsFileURL, atomically: true, encoding: .utf8)
                        }
                        NSWorkspace.shared.open(auth.modelsFileURL)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 3. Pi Config Tab

    private var piConfigTab: some View {
        Form {
            Section("运行行为") {
                Picker("默认思考强度", selection: $defaultThinkingLevel) {
                    ForEach(["off", "minimal", "low", "medium", "high", "xhigh", "max"], id: \.self) { lvl in
                        Text(lvl.capitalized).tag(lvl)
                    }
                }
                .onChange(of: defaultThinkingLevel) { _, val in
                    saveSetting { $0.defaultThinkingLevel = val }
                }

                Toggle("自动压缩上下文 (Auto Compaction)", isOn: $compactionEnabled)
                    .onChange(of: compactionEnabled) { _, val in
                        saveSetting { $0.compactionEnabled = val }
                    }

                Toggle("请求失败自动重试 (Auto Retry)", isOn: $retryEnabled)
                    .onChange(of: retryEnabled) { _, val in
                        saveSetting { $0.retryEnabled = val }
                    }

                Toggle("默认隐藏思考过程", isOn: $hideThinkingBlock)
                    .onChange(of: hideThinkingBlock) { _, val in
                        saveSetting { $0.hideThinkingBlock = val }
                    }

                Picker("项目本地扩展信任策略", selection: $defaultProjectTrust) {
                    Text("每次询问").tag("ask")
                    Text("自动允许").tag("allow")
                    Text("始终拒绝").tag("deny")
                }
                .onChange(of: defaultProjectTrust) { _, val in
                    saveSetting { $0.defaultProjectTrust = val }
                }
            }

            Section("配置文件") {
                HStack {
                    Button("编辑 settings.json") {
                        NSWorkspace.shared.open(ExtensionManager.shared.settingsURL)
                    }
                    Button("重启 Pi 会话") {
                        Task {
                            await store.restartRuntime()
                            store.addToast("Pi 会话已重启", level: "info")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 4. Updates Tab

    private var updatesTab: some View {
        Form {
            Section("Pi 核心运行时 (earendil-works/pi)") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前版本: v\(store.piVersion)")
                            .font(.system(size: 13, weight: .medium))
                        updateStatusBanner(state: updater.piState)
                    }
                    Spacer()
                    piUpdateActionButton
                }
            }

            Section("Tau 桌面端 (callum-albert/Tau)") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前版本: v\(updater.currentTauVersion)")
                            .font(.system(size: 13, weight: .medium))
                        updateStatusBanner(state: updater.tauState)
                    }
                    Spacer()
                    tauUpdateActionButton
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Update Buttons & Banners

    @ViewBuilder
    private var piUpdateActionButton: some View {
        switch updater.piState {
        case .checking, .downloading:
            ProgressView().controlSize(.small)
        case .available(let latest, _):
            Button("下载并更新到 v\(latest)") {
                Task { await updater.downloadAndInstallPiUpdate() }
            }
            .buttonStyle(.borderedProminent)
        case .readyToRestart:
            Button("重启 Pi 完成更新") {
                Task {
                    await store.restartRuntime()
                    updater.piState = .upToDate(current: store.piVersion)
                    store.addToast("Pi 已更新至 v\(store.piVersion)", level: "info")
                }
            }
            .buttonStyle(.borderedProminent)
        default:
            Button("检查 Pi 更新") {
                Task { await updater.checkPiUpdate() }
            }
        }
    }

    @ViewBuilder
    private var tauUpdateActionButton: some View {
        switch updater.tauState {
        case .checking, .downloading:
            ProgressView().controlSize(.small)
        case .available(let latest, _):
            Button("下载并更新到 v\(latest)") {
                Task { await updater.downloadAndInstallTauUpdate() }
            }
            .buttonStyle(.borderedProminent)
        case .readyToRestart:
            Button("重启 Tau 完成更新") {
                updater.relaunchTauWithStagedUpdate()
            }
            .buttonStyle(.borderedProminent)
        default:
            Button("检查软件更新") {
                Task { await updater.checkTauUpdate() }
            }
        }
    }

    @ViewBuilder
    private func updateStatusBanner(state: UpdateCheckState) -> some View {
        switch state {
        case .idle:
            EmptyView()
        case .checking:
            Text("正在连接 GitHub 检查最新版本...")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        case .upToDate(let current):
            Label("已是最新版本 (v\(current))", systemImage: "checkmark.circle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(TauTheme.Colors.success)
        case .available(let latest, _):
            Label("发现新版本 v\(latest)", systemImage: "arrow.down.circle.fill")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(TauTheme.Colors.accent)
        case .downloading(let progressText):
            Text(progressText)
                .font(.system(size: 11.5))
                .foregroundStyle(TauTheme.Colors.accent)
        case .readyToRestart(let version):
            Label("v\(version) 已就绪，请点击右侧按钮重启。", systemImage: "sparkles")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(TauTheme.Colors.success)
        case .error(let msg):
            Label(msg, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(TauTheme.Colors.danger)
        }
    }

    private func loadCurrentSettings() {
        let snap = ExtensionManager.shared.loadSettings()
        compactionEnabled = snap.compactionEnabled
        retryEnabled = snap.retryEnabled
        hideThinkingBlock = snap.hideThinkingBlock
        defaultProjectTrust = snap.defaultProjectTrust
        defaultThinkingLevel = snap.defaultThinkingLevel
    }

    private func saveSetting(_ mutate: (inout PiSettingsSnapshot) -> Void) {
        var snap = ExtensionManager.shared.loadSettings()
        mutate(&snap)
        try? ExtensionManager.shared.saveSettings(snap)
    }
}
