import SwiftUI

struct MainCanvasView: View {
    @Bindable var store: TauStore
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                topBar

                switch store.destination {
                case .chat:
                    chatBody
                case .extensions:
                    ExtensionsSkillsView(store: store)
                case .settings:
                    chatBody
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(TauTheme.Colors.canvasBackground)

            // Toast stack
            if !store.toasts.isEmpty {
                VStack(alignment: .trailing, spacing: 8) {
                    ForEach(store.toasts) { toast in
                        HStack(spacing: 8) {
                            Image(systemName: toastIcon(toast.level))
                                .foregroundStyle(toastColor(toast.level))
                            Text(toast.message)
                                .font(.system(size: 12.5))
                                .foregroundStyle(TauTheme.Colors.primaryText)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(TauTheme.Colors.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(TauTheme.Colors.border, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                    }
                }
                .padding(.top, 52)
                .padding(.trailing, 18)
            }
        }
        .sheet(item: $store.activeDialogRequest) { req in
            ExtensionDialogSheet(request: req) { value, confirmed, cancelled in
                store.respondToExtensionDialog(
                    id: req.id,
                    value: value,
                    confirmed: confirmed,
                    cancelled: cancelled
                )
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            if !store.isSidebarVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.isSidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 68) // Clearance for macOS traffic lights when sidebar collapsed
            }

            if store.destination == .chat && !store.messages.isEmpty {
                HStack(spacing: 6) {
                    Text(URL(fileURLWithPath: store.currentWorkspacePath).lastPathComponent)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    if let name = store.state.sessionName, !name.isEmpty {
                        Text("/")
                            .foregroundStyle(TauTheme.Colors.tertiaryText)
                        Text(name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            if let err = store.connectionError {
                Button {
                    Task { await store.restartRuntime() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(TauTheme.Colors.danger)
                        Text("重连 Pi")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(TauTheme.Colors.danger.opacity(0.1))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(err)
            }

            if store.destination == .chat {
                Button {
                    store.toggleEphemeral()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.isEphemeral ? "eye.slash.fill" : "clock.arrow.trianglehead.counterclockwise.rotate.90")
                            .font(.system(size: 12))
                        Text("临时聊天")
                            .font(.system(size: 12.5, weight: store.isEphemeral ? .semibold : .regular))
                    }
                    .foregroundStyle(store.isEphemeral ? TauTheme.Colors.accent : .secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(store.isEphemeral ? TauTheme.Colors.accentSoft : Color.clear)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("开启后不保存会话记录 (--no-session)")
            }

            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("设置 (⌘,)")
        }
        .frame(height: 44)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var chatBody: some View {
        if store.messages.isEmpty {
            // DeepSeek Harness inspired centered empty state
            VStack(spacing: 24) {
                Spacer()

                HStack(spacing: 10) {
                    TauLogoMark(size: 32)
                    Text("探索未至之境")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(TauTheme.Colors.primaryText)
                    Text("pi v\(store.piVersion)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TauTheme.Colors.badgeText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(TauTheme.Colors.badgeBackground)
                        .clipShape(Capsule())
                }

                ComposerView(store: store, showInlineSelectors: true)
                    .padding(.horizontal, 28)

                Spacer()
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                MessageListView(
                    messages: store.messages,
                    isStreaming: store.state.isStreaming,
                    isCompacting: store.state.isCompacting
                )

                ComposerView(store: store, showInlineSelectors: false)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 14)
                    .padding(.top, 2)
            }
        }
    }

    private func toastIcon(_ level: String) -> String {
        switch level {
        case "error": return "xmark.circle.fill"
        case "warning": return "exclamationmark.triangle.fill"
        default: return "info.circle.fill"
        }
    }

    private func toastColor(_ level: String) -> Color {
        switch level {
        case "error": return TauTheme.Colors.danger
        case "warning": return TauTheme.Colors.warning
        default: return TauTheme.Colors.accent
        }
    }
}
