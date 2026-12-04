import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable var store: TauStore
    @State private var updater = UpdaterService.shared

    @State private var compactionEnabled: Bool = true
    @State private var retryEnabled: Bool = true
    @State private var hideThinkingBlock: Bool = false
    @State private var defaultProjectTrust: String = "ask"
    @AppStorage("tau.appearance") private var appearanceMode: String = "system"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("设置")
                        .font(.system(size: 22, weight: .semibold))
                    Text("管理 Tau 桌面端外观、Pi 核心参数以及软件与内核更新。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                // 1. Appearance
                settingsCard(title: "外观") {
                    HStack {
                        Text("界面主题")
                            .font(.system(size: 13.5))
                        Spacer()
                        Picker("", selection: $appearanceMode) {
                            Text("跟随系统").tag("system")
                            Text("浅色").tag("light")
                            Text("深色").tag("dark")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                    }
                }

                // 2. Pi Core Settings
                settingsCard(title: "Pi Agent 配置 (~/.pi/agent/settings.json)") {
                    Toggle("自动压缩上下文 (Auto Compaction)", isOn: $compactionEnabled)
                        .onChange(of: compactionEnabled) { _, val in
                            saveSetting { $0.compactionEnabled = val }
                        }

                    Divider()

                    Toggle("请求失败自动重试 (Auto Retry)", isOn: $retryEnabled)
                        .onChange(of: retryEnabled) { _, val in
                            saveSetting { $0.retryEnabled = val }
                        }

                    Divider()

                    Toggle("默认隐藏思考过程", isOn: $hideThinkingBlock)
                        .onChange(of: hideThinkingBlock) { _, val in
                            saveSetting { $0.hideThinkingBlock = val }
                        }

                    Divider()

                    HStack {
                        Text("项目本地扩展信任策略")
                            .font(.system(size: 13.5))
                        Spacer()
                        Picker("", selection: $defaultProjectTrust) {
                            Text("每次询问").tag("ask")
                            Text("自动允许").tag("allow")
                            Text("始终拒绝").tag("deny")
                        }
                        .frame(width: 140)
                        .onChange(of: defaultProjectTrust) { _, val in
                            saveSetting { $0.defaultProjectTrust = val }
                        }
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Button("打开配置目录 (~/.pi/agent)") {
                            NSWorkspace.shared.open(PiRuntimeManager.shared.agentDirectory)
                        }
                        .buttonStyle(.bordered)

                        Button("编辑 settings.json") {
                            NSWorkspace.shared.open(ExtensionManager.shared.settingsURL)
                        }
                        .buttonStyle(.bordered)

                        Button("重启 Pi 会话") {
                            Task {
                                await store.restartRuntime()
                                store.addToast("Pi 会话已重启", level: "info")
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }

                // 3. Dual Updates
                settingsCard(title: "更新管理") {
                    // Pi Core Update
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Pi 核心运行时 (earendil-works/pi)")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("当前版本: v\(store.piVersion)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            piUpdateActionButton
                        }
                        updateStatusBanner(state: updater.piState)
                    }

                    Divider()

                    // Tau Self Update
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tau 桌面端 (callum-albert/Tau)")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("当前版本: v\(updater.currentTauVersion)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            tauUpdateActionButton
                        }
                        updateStatusBanner(state: updater.tauState)
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(width: 680, height: 560)
        .background(TauTheme.Colors.canvasBackground)
        .onAppear {
            let snap = ExtensionManager.shared.loadSettings()
            compactionEnabled = snap.compactionEnabled
            retryEnabled = snap.retryEnabled
            hideThinkingBlock = snap.hideThinkingBlock
            defaultProjectTrust = snap.defaultProjectTrust
        }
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
            .buttonStyle(.bordered)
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
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private func updateStatusBanner(state: UpdateCheckState) -> some View {
        switch state {
        case .idle:
            EmptyView()
        case .checking:
            Text("正在连接 GitHub 检查最新版本...")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .upToDate(let current):
            Label("已是最新版本 (v\(current))", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(TauTheme.Colors.success)
        case .available(let latest, let notes):
            VStack(alignment: .leading, spacing: 4) {
                Label("发现新版本 v\(latest)", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(TauTheme.Colors.accent)
                if !notes.isEmpty {
                    Text(notes)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
            }
        case .downloading(let progressText):
            Text(progressText)
                .font(.system(size: 12))
                .foregroundStyle(TauTheme.Colors.accent)
        case .readyToRestart(let version):
            Label("v\(version) 已准备就绪，请点击右侧按钮重启完成更新。", systemImage: "sparkles")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(TauTheme.Colors.success)
        case .error(let msg):
            Label(msg, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(TauTheme.Colors.danger)
        }
    }

    // MARK: - Card Helper

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TauTheme.Colors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(TauTheme.Colors.border, lineWidth: 1)
            )
        }
    }

    private func saveSetting(_ mutate: (inout PiSettingsSnapshot) -> Void) {
        var snap = ExtensionManager.shared.loadSettings()
        mutate(&snap)
        try? ExtensionManager.shared.saveSettings(snap)
    }
}
