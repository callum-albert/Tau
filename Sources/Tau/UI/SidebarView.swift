import SwiftUI
import AppKit

struct SidebarView: View {
    @Bindable var store: TauStore
    var width: CGFloat = TauTheme.Layout.sidebarWidth
    @State private var isSearching = false
    @State private var collapsedWorkspaces: Set<String> = []

    private var filteredGroups: [WorkspaceGroup] {
        let q = store.sessionSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.workspaceGroups }
        return store.workspaceGroups.compactMap { group in
            let matching = group.sessions.filter {
                $0.title.lowercased().contains(q) || group.name.lowercased().contains(q)
            }
            if matching.isEmpty && !group.name.lowercased().contains(q) {
                return nil
            }
            return WorkspaceGroup(path: group.path, sessions: matching)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar with traffic light clearance + sidebar collapse button
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.isSidebarVisible = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("收起侧边栏")
            }
            .padding(.top, 10)
            .padding(.horizontal, 12)

            // Brand Header (centered)
            HStack {
                Spacer()
                Text("Tau")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(TauTheme.Colors.primaryText)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)

            // Prominent "+ 新会话" button
            Button {
                store.startNewSession()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 13.5))
                    Text("新会话")
                        .font(.system(size: 13.5, weight: .medium))
                }
                .foregroundStyle(TauTheme.Colors.primaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(TauTheme.Colors.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(TauTheme.Colors.border, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.03), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.bottom, 12)

            // Primary Navigation
            VStack(spacing: 2) {
                SidebarNavButton(
                    title: "扩展与技能",
                    icon: "puzzlepiece.extension",
                    isSelected: store.destination == .extensions
                ) {
                    store.destination = (store.destination == .extensions) ? .chat : .extensions
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)

            // Workspaces Header
            HStack(spacing: 6) {
                Text("工作区")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(TauTheme.Colors.tertiaryText)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isSearching.toggle()
                        if !isSearching { store.sessionSearchQuery = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(isSearching ? TauTheme.Colors.accent : .secondary)
                }
                .buttonStyle(.plain)
                .help("搜索会话")

                Button {
                    store.refreshWorkspaces()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("刷新工作区")

                Button {
                    pickWorkspaceFolder()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("添加工作区")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)

            if isSearching {
                TextField("搜索会话或工作区...", text: $store.sessionSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            // Workspace & Session List
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(filteredGroups) { group in
                        WorkspaceSectionView(
                            group: group,
                            isCollapsed: collapsedWorkspaces.contains(group.path),
                            isCurrentWorkspace: store.currentWorkspacePath == group.path,
                            activeSessionFile: store.activeSessionFile,
                            onToggleCollapse: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    if collapsedWorkspaces.contains(group.path) {
                                        collapsedWorkspaces.remove(group.path)
                                    } else {
                                        collapsedWorkspaces.insert(group.path)
                                    }
                                }
                            },
                            onSelectWorkspace: {
                                store.selectWorkspace(group.path)
                            },
                            onSelectSession: { session in
                                store.openSession(session)
                            },
                            onDeleteSession: { session in
                                store.deleteSession(session)
                            }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
        }
        .frame(width: width)
        .background(SidebarVisualEffectBackground())
        .clipped()
    }

    private func pickWorkspaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开工作区"
        if panel.runModal() == .OK, let url = panel.url {
            store.addWorkspace(url)
        }
    }
}

private struct SidebarNavButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13.5))
                    .foregroundStyle(isSelected ? TauTheme.Colors.accent : .secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(TauTheme.Colors.primaryText)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                isSelected ? TauTheme.Colors.sidebarSelected :
                    (isHovering ? TauTheme.Colors.sidebarHover : Color.clear)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct WorkspaceSectionView: View {
    let group: WorkspaceGroup
    let isCollapsed: Bool
    let isCurrentWorkspace: Bool
    let activeSessionFile: String?
    let onToggleCollapse: () -> Void
    let onSelectWorkspace: () -> Void
    let onSelectSession: (SessionItem) -> Void
    let onDeleteSession: (SessionItem) -> Void

    @State private var isHoveringHeader = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Button(action: onToggleCollapse) {
                    HStack(spacing: 5) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 10)
                        Image(systemName: "folder")
                            .font(.system(size: 12))
                            .foregroundStyle(isCurrentWorkspace ? TauTheme.Colors.accent : .secondary)
                        Text(group.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(TauTheme.Colors.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isHoveringHeader {
                    Button(action: onSelectWorkspace) {
                        Image(systemName: "plus")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("在此工作区新建会话")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isHoveringHeader ? TauTheme.Colors.sidebarHover : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .onHover { isHoveringHeader = $0 }

            if !isCollapsed {
                ForEach(group.sessions) { session in
                    SessionRowView(
                        session: session,
                        isSelected: activeSessionFile == session.filePath,
                        onSelect: { onSelectSession(session) },
                        onDelete: { onDeleteSession(session) }
                    )
                }
            }
        }
    }
}

private struct SessionRowView: View {
    let session: SessionItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Text(session.title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isSelected ? TauTheme.Colors.primaryText : .primary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text(relativeTimeString(from: session.updatedAt))
                    .font(.system(size: 11))
                    .foregroundStyle(TauTheme.Colors.tertiaryText)
            }
            .padding(.leading, 24)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .background(
                isSelected ? TauTheme.Colors.sidebarSelected :
                    (isHovering ? TauTheme.Colors.sidebarHover : Color.clear)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("打开会话", action: onSelect)
            Divider()
            Button("删除会话", role: .destructive, action: onDelete)
        }
    }

    private func relativeTimeString(from date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60)分钟" }
        if diff < 86400 { return "\(diff / 3600)小时" }
        return "\(diff / 86400)天"
    }
}

struct TauLogoMark: View {
    var size: CGFloat = 22

    var body: some View {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let nsImg = NSImage(contentsOf: iconURL) {
            Image(nsImage: nsImg)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size * 1.18, height: size * 1.18)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24)
                    .fill(Color.white)
                    .frame(width: size, height: size)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24)
                            .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
                    )
                Text("π")
                    .font(.custom("Georgia-BoldItalic", size: size * 0.72))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color(red: 0.99, green: 0.52, blue: 0.20),
                                Color(red: 0.30, green: 0.75, blue: 0.48),
                                Color(red: 0.24, green: 0.53, blue: 0.98)
                            ],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        )
                    )
                    .offset(y: -0.5)
            }
        }
    }
}

/// Native macOS sidebar vibrancy / translucent glass effect per Apple AppKit guidelines.
struct SidebarVisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .sidebar
        nsView.blendingMode = .behindWindow
    }
}
