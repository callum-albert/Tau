import SwiftUI
import AppKit

enum RightSidebarTool: String, Hashable {
    case home
    case files
    case changes
    case terminal
    case tools
}

struct RightSidebarView: View {
    @Bindable var store: TauStore
    var width: CGFloat = 320

    @State private var activeTool: RightSidebarTool = .home
    @State private var fileFilter: String = ""
    @State private var workspaceFiles: [String] = []
    @State private var selectedFileContent: String?
    @State private var selectedFilePath: String?

    @State private var gitStatusLines: [String] = []
    @State private var gitDiffText: String = ""
    @State private var isLoadingGit = false

    @State private var terminalCommand: String = ""
    @State private var terminalOutput: String = ""
    @State private var isRunningCommand = false

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 8) {
                if activeTool == .home {
                    Image(systemName: "safari")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Text("开始")
                        .font(.system(size: 13, weight: .medium))
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            activeTool = .home
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text(toolTitle(activeTool))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(TauTheme.Colors.primaryText)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.isRightSidebarVisible = false
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("收起右侧边栏")
            }
            .frame(height: 44)
            .padding(.horizontal, 14)

            Divider()

            switch activeTool {
            case .home:
                homeMenuView
            case .files:
                filesBrowserView
            case .changes:
                gitChangesView
            case .terminal:
                terminalRunnerView
            case .tools:
                moreToolsView
            }
        }
        .frame(width: width)
        .background(TauTheme.Colors.canvasBackground)
    }

    // MARK: - Home Menu (Image-3 style)

    private var homeMenuView: some View {
        ScrollView {
            VStack(spacing: 12) {
                Circle()
                    .stroke(TauTheme.Colors.border, lineWidth: 1.5)
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "safari.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary.opacity(0.45))
                    )
                    .padding(.top, 24)
                    .padding(.bottom, 12)

                RightMenuCard(
                    icon: "folder.fill",
                    iconColor: Color(red: 0.96, green: 0.72, blue: 0.25),
                    title: "工作区文件",
                    subtitle: "浏览会话工作区的文件",
                    shortcut: "⌘ P"
                ) {
                    loadWorkspaceFiles()
                    activeTool = .files
                }

                RightMenuCard(
                    icon: "arrow.triangle.branch",
                    iconColor: Color.secondary,
                    title: "代码审查和变更",
                    subtitle: "查看代码变更与工作区 Git 状态",
                    shortcut: nil
                ) {
                    loadGitChanges()
                    activeTool = .changes
                }

                RightMenuCard(
                    icon: "terminal.fill",
                    iconColor: TauTheme.Colors.accent,
                    title: "新建终端",
                    subtitle: "在会话工作区运行命令",
                    shortcut: "^ `"
                ) {
                    activeTool = .terminal
                }

                RightMenuCard(
                    icon: "square.grid.2x2",
                    iconColor: .secondary,
                    title: "更多工具",
                    subtitle: "会话工具、扩展命令与快捷操作",
                    shortcut: nil
                ) {
                    activeTool = .tools
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
    }

    // MARK: - 1. Workspace Files

    private var filesBrowserView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                TextField("过滤文件...", text: $fileFilter)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                Button {
                    loadWorkspaceFiles()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            let filtered = fileFilter.isEmpty ? workspaceFiles : workspaceFiles.filter {
                $0.localizedCaseInsensitiveContains(fileFilter)
            }

            List(filtered, id: \.self) { relPath in
                Button {
                    previewFile(relPath)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(relPath)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("引用到输入框 (@\(relPath))") {
                        store.composerText += (store.composerText.isEmpty ? "" : " ") + "@\(relPath) "
                    }
                    Button("在默认编辑器中打开") {
                        let full = URL(fileURLWithPath: store.currentWorkspacePath).appendingPathComponent(relPath)
                        NSWorkspace.shared.open(full)
                    }
                }
            }
            .listStyle(.plain)

            if let path = selectedFilePath, let content = selectedFileContent {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(path)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Button("引用") {
                            store.composerText += (store.composerText.isEmpty ? "" : " ") + "@\(path) "
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    ScrollView {
                        Text(content)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 160)
                }
                .padding(10)
                .background(TauTheme.Colors.subtleSurface)
            }
        }
    }

    // MARK: - 2. Git Changes

    private var gitChangesView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("工作区 Git 变更")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button("刷新") { loadGitChanges() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if isLoadingGit {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if gitStatusLines.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text("工作区无未提交变更或非 Git 仓库")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(gitStatusLines, id: \.self) { line in
                            Text(line)
                                .font(.system(size: 11.5, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(TauTheme.Colors.subtleSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }

                        if !gitDiffText.isEmpty {
                            Divider()
                            Text(gitDiffText)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    // MARK: - 3. Terminal Runner

    private var terminalRunnerView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField("在工作区执行命令...", text: $terminalCommand)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .onSubmit { runQuickCommand() }

                Button {
                    runQuickCommand()
                } label: {
                    if isRunningCommand {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isRunningCommand || terminalCommand.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            HStack {
                Button("在系统终端打开") {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    proc.arguments = ["-a", "Terminal", store.currentWorkspacePath]
                    try? proc.run()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("清空输出") {
                    terminalOutput = ""
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)

            ScrollView {
                Text(terminalOutput.isEmpty ? "输出将显示在这里..." : terminalOutput)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(terminalOutput.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(TauTheme.Colors.subtleSurface)
        }
    }

    // MARK: - 4. More Tools

    private var moreToolsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("会话快捷操作")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                Button {
                    store.triggerCompaction()
                } label: {
                    Label("压缩当前上下文 (Compact)", systemImage: "arrow.down.right.and.arrow.up.left")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)

                Button {
                    store.toggleEphemeral()
                } label: {
                    Label(store.isEphemeral ? "关闭临时聊天" : "开启临时聊天 (--no-session)", systemImage: "eye.slash")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)

                Divider()

                Text("已加载斜杠命令 (\(store.availableCommands.count))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(store.availableCommands) { cmd in
                    Button {
                        store.composerText = "/\(cmd.name) "
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("/\(cmd.name)")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(TauTheme.Colors.accent)
                            if !cmd.description.isEmpty {
                                Text(cmd.description)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(TauTheme.Colors.subtleSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
    }

    // MARK: - Helpers

    private func toolTitle(_ tool: RightSidebarTool) -> String {
        switch tool {
        case .home: return "开始"
        case .files: return "工作区文件"
        case .changes: return "代码审查和变更"
        case .terminal: return "新建终端"
        case .tools: return "更多工具"
        }
    }

    private func loadWorkspaceFiles() {
        let root = URL(fileURLWithPath: store.currentWorkspacePath, isDirectory: true)
        let fm = FileManager.default
        var files: [String] = []
        if let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let url as URL in enumerator {
                if url.path.contains("/.git/") || url.path.contains("/node_modules/") || url.path.contains("/.build/") {
                    continue
                }
                let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                if isFile {
                    let rel = url.path.replacingOccurrences(of: root.path + "/", with: "")
                    files.append(rel)
                    if files.count >= 400 { break }
                }
            }
        }
        workspaceFiles = files.sorted()
    }

    private func previewFile(_ relPath: String) {
        let url = URL(fileURLWithPath: store.currentWorkspacePath).appendingPathComponent(relPath)
        selectedFilePath = relPath
        if let data = try? Data(contentsOf: url),
           let str = String(data: data.prefix(32768), encoding: .utf8) {
            selectedFileContent = str
        } else {
            selectedFileContent = "(二进制文件或无法以 UTF-8 读取)"
        }
    }

    private func loadGitChanges() {
        isLoadingGit = true
        let cwd = store.currentWorkspacePath
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                let status = Self.execShell("git status --short", cwd: cwd)
                let diff = Self.execShell("git diff --stat && git diff | head -n 200", cwd: cwd)
                return (status, diff)
            }.value
            gitStatusLines = result.0.components(separatedBy: .newlines).filter { !$0.isEmpty }
            gitDiffText = result.1
            isLoadingGit = false
        }
    }

    private func runQuickCommand() {
        let cmd = terminalCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        isRunningCommand = true
        let cwd = store.currentWorkspacePath
        terminalOutput += "$ \(cmd)\n"
        terminalCommand = ""
        Task {
            let out = await Task.detached(priority: .userInitiated) {
                Self.execShell(cmd, cwd: cwd)
            }.value
            terminalOutput += out + "\n"
            isRunningCommand = false
        }
    }

    private nonisolated static func execShell(_ command: String, cwd: String) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-lc", command]
        proc.currentDirectoryURL = URL(fileURLWithPath: cwd, isDirectory: true)
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return error.localizedDescription
        }
    }
}

private struct RightMenuCard: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let shortcut: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(iconColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(TauTheme.Colors.primaryText)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(TauTheme.Colors.tertiaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(isHovering ? TauTheme.Colors.subtleSurface : TauTheme.Colors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(TauTheme.Colors.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
