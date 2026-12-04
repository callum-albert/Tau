import SwiftUI
import AppKit

struct ExtensionsSkillsView: View {
    @Bindable var store: TauStore
    @State private var manager = ExtensionManager.shared

    @State private var selectedTab: ExtTab = .extensions
    @State private var packageInput: String = ""
    @State private var newItemName: String = ""
    @State private var newSkillDesc: String = ""
    @State private var showCreateSheet = false
    @State private var createKind: CreateKind = .extension

    enum ExtTab: String, CaseIterable {
        case extensions = "扩展插件"
        case skills = "技能 (Skills)"
        case packages = "包管理 (Packages)"
        case commands = "已注册命令"
    }

    enum CreateKind {
        case `extension`
        case skill
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection

                Picker("", selection: $selectedTab) {
                    ForEach(ExtTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 460)

                switch selectedTab {
                case .extensions:
                    extensionsSection
                case .skills:
                    skillsSection
                case .packages:
                    packagesSection
                case .commands:
                    commandsSection
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onAppear {
            manager.reloadAll(workspacePath: store.currentWorkspacePath)
        }
        .sheet(isPresented: $showCreateSheet) {
            createSheet
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("扩展与技能")
                    .font(.system(size: 22, weight: .semibold))
                Text("Pi 本身保持极简，所有额外工具、命令与工作流均可通过扩展插件和 Skill 灵活引入。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task {
                    await store.restartRuntime()
                    manager.reloadAll(workspacePath: store.currentWorkspacePath)
                    store.addToast("已重启 Pi 会话，扩展与技能已重新加载", level: "info")
                }
            } label: {
                Label("重新加载 Pi", systemImage: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Extensions

    private var extensionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("已发现的扩展 (\(manager.discoveredExtensions.count))")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    pickLocalFile(directories: true, title: "添加扩展文件或目录") { path in
                        try? manager.addCustomExtensionPath(path)
                        manager.reloadAll(workspacePath: store.currentWorkspacePath)
                    }
                } label: {
                    Label("添加路径", systemImage: "folder.badge.plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)

                Button {
                    createKind = .extension
                    newItemName = ""
                    showCreateSheet = true
                } label: {
                    Label("新建扩展", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderedProminent)

                Button {
                    try? FileManager.default.createDirectory(at: manager.extensionsDirURL, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(manager.extensionsDirURL)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .help("在 Finder 中打开 ~/.pi/agent/extensions")
            }

            if manager.discoveredExtensions.isEmpty {
                emptyCard(
                    icon: "puzzlepiece.extension",
                    title: "暂无自定义扩展",
                    subtitle: "点击「新建扩展」创建 TypeScript 扩展，或在「包管理」中通过 npm / git 安装社区扩展。"
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(manager.discoveredExtensions) { ext in
                        HStack(spacing: 12) {
                            Image(systemName: "puzzlepiece.extension.fill")
                                .foregroundStyle(TauTheme.Colors.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ext.name)
                                    .font(.system(size: 13.5, weight: .medium))
                                Text("\(ext.sourceLabel) · \(ext.path)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button("打开") {
                                NSWorkspace.shared.open(URL(fileURLWithPath: ext.path))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if ext.sourceLabel == "settings.json" {
                                Button("移除", role: .destructive) {
                                    try? manager.removeCustomExtensionPath(ext.path)
                                    manager.reloadAll(workspacePath: store.currentWorkspacePath)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(12)
                        .background(TauTheme.Colors.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(TauTheme.Colors.border, lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Skills

    private var skillsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("已发现的技能 (\(manager.discoveredSkills.count))")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    pickLocalFile(directories: true, title: "添加 Skill 目录或 SKILL.md") { path in
                        try? manager.addCustomSkillPath(path)
                        manager.reloadAll(workspacePath: store.currentWorkspacePath)
                    }
                } label: {
                    Label("添加路径", systemImage: "folder.badge.plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)

                Button {
                    createKind = .skill
                    newItemName = ""
                    newSkillDesc = ""
                    showCreateSheet = true
                } label: {
                    Label("新建 Skill", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderedProminent)

                Button {
                    try? FileManager.default.createDirectory(at: manager.skillsDirURL, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(manager.skillsDirURL)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .help("在 Finder 中打开 ~/.pi/agent/skills")
            }

            if manager.discoveredSkills.isEmpty {
                emptyCard(
                    icon: "wand.and.stars",
                    title: "暂无技能 (Skills)",
                    subtitle: "Skill 是包含指令的 Markdown 文档（SKILL.md），可通过 /skill:<name> 直接在输入框触发。"
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(manager.discoveredSkills) { skill in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(TauTheme.Colors.accent)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(skill.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text(skill.sourceLabel)
                                        .font(.system(size: 10.5))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(TauTheme.Colors.subtleSurface)
                                        .clipShape(Capsule())
                                        .foregroundStyle(.secondary)
                                }
                                if !skill.description.isEmpty {
                                    Text(skill.description)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer()
                            Button("编辑") {
                                NSWorkspace.shared.open(URL(fileURLWithPath: skill.path))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(12)
                        .background(TauTheme.Colors.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(TauTheme.Colors.border, lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Packages

    private var packagesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField("输入扩展包来源，例如 npm:pi-web-access 或 git:github.com/user/repo", text: $packageInput)
                    .textFieldStyle(.roundedBorder)
                Button {
                    let src = packageInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !src.isEmpty else { return }
                    Task {
                        let res = await manager.runPiPackageCommand(args: ["install", src])
                        manager.reloadAll(workspacePath: store.currentWorkspacePath)
                        if res.success {
                            packageInput = ""
                            store.addToast("安装成功，建议重新加载 Pi", level: "info")
                        } else {
                            store.addToast("安装失败，请查看下方日志", level: "error")
                        }
                    }
                } label: {
                    if manager.isInstalling {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("安装")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(manager.isInstalling || packageInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if !manager.installLog.isEmpty {
                ScrollView {
                    Text(manager.installLog)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(height: 120)
                .background(TauTheme.Colors.subtleSurface)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if manager.packages.isEmpty {
                emptyCard(
                    icon: "shippingbox",
                    title: "尚未通过 pi install 安装包",
                    subtitle: "支持 npm 包、GitHub 仓库或本地目录，安装后会自动写入 ~/.pi/agent/settings.json。"
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(manager.packages, id: \.self) { pkg in
                        HStack {
                            Image(systemName: "shippingbox.fill")
                                .foregroundStyle(TauTheme.Colors.accent)
                            Text(pkg)
                                .font(.system(size: 13, design: .monospaced))
                            Spacer()
                            Button("卸载", role: .destructive) {
                                Task {
                                    let res = await manager.runPiPackageCommand(args: ["remove", pkg])
                                    manager.reloadAll(workspacePath: store.currentWorkspacePath)
                                    if res.success {
                                        store.addToast("已卸载 \(pkg)", level: "info")
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(manager.isInstalling)
                        }
                        .padding(12)
                        .background(TauTheme.Colors.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(TauTheme.Colors.border, lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Registered Commands

    private var commandsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("当前会话中可用的斜杠命令（来自扩展、Skill 与模板）")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            if store.availableCommands.isEmpty {
                emptyCard(
                    icon: "command",
                    title: "暂无扩展命令",
                    subtitle: "在输入框输入 / 时会自动补全此处列出的命令。"
                )
            } else {
                VStack(spacing: 6) {
                    ForEach(store.availableCommands) { cmd in
                        HStack {
                            Text("/\(cmd.name)")
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(TauTheme.Colors.accent)
                            Text(cmd.description)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(cmd.source)
                                .font(.system(size: 11))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(TauTheme.Colors.subtleSurface)
                                .clipShape(Capsule())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(TauTheme.Colors.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(TauTheme.Colors.border, lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func emptyCard(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 14, weight: .medium))
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .background(TauTheme.Colors.subtleSurface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func pickLocalFile(directories: Bool, title: String, onSelect: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directories
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = title
        if panel.runModal() == .OK, let url = panel.url {
            onSelect(url.path)
        }
    }

    private var createSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(createKind == .extension ? "新建 Pi 扩展 (.ts)" : "新建 Skill (SKILL.md)")
                .font(.system(size: 15, weight: .semibold))

            TextField("名称（英文或拼音，如 code-review）", text: $newItemName)
                .textFieldStyle(.roundedBorder)

            if createKind == .skill {
                TextField("描述（告诉 Pi 何时触发此 Skill）", text: $newSkillDesc)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消") { showCreateSheet = false }
                Button("创建并打开") {
                    do {
                        let url: URL
                        if createKind == .extension {
                            url = try manager.createStarterExtension(name: newItemName)
                        } else {
                            url = try manager.createStarterSkill(name: newItemName, description: newSkillDesc)
                        }
                        manager.reloadAll(workspacePath: store.currentWorkspacePath)
                        showCreateSheet = false
                        NSWorkspace.shared.open(url)
                    } catch {
                        store.addToast("创建失败: \(error.localizedDescription)", level: "error")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(newItemName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}
