import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ComposerView: View {
    @Bindable var store: TauStore
    var showInlineSelectors: Bool = false

    @State private var showSlashCommands = false

    private var canSend: Bool {
        !store.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !store.pendingAttachments.isEmpty
    }

    private var matchingSlashCommands: [PiCommandInfo] {
        guard store.composerText.hasPrefix("/"),
              !store.composerText.contains(" "),
              !store.composerText.contains("\n") else {
            return []
        }
        let query = String(store.composerText.dropFirst()).lowercased()
        let base = store.availableCommands
        if query.isEmpty {
            return Array(base.prefix(8))
        }
        return Array(base.filter {
            $0.name.lowercased().contains(query) || $0.description.lowercased().contains(query)
        }.prefix(8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Extension above-editor widgets
            if !store.aboveEditorWidgets.isEmpty {
                WidgetStackView(widgets: store.aboveEditorWidgets)
            }

            // Queued messages indicator
            if !store.queuedSteering.isEmpty || !store.queuedFollowUp.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(TauTheme.Colors.accent)
                    Text("队列中: \(store.queuedSteering.count + store.queuedFollowUp.count) 条指令")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清空并停止") {
                        store.abortRun()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(TauTheme.Colors.danger)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(TauTheme.Colors.subtleSurface)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            // Inline selectors (DeepSeek Harness style above empty-state composer)
            if showInlineSelectors {
                HStack(spacing: 14) {
                    WorkspacePickerButton(store: store)
                    ModelAndThinkingPickerButton(store: store)
                    Spacer()
                }
                .padding(.horizontal, 4)
            }

            // Slash command autocomplete popover
            if !matchingSlashCommands.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(matchingSlashCommands) { cmd in
                        Button {
                            store.composerText = "/\(cmd.name) "
                        } label: {
                            HStack(spacing: 8) {
                                Text("/\(cmd.name)")
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(TauTheme.Colors.accent)
                                Text(cmd.description)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(cmd.source)
                                    .font(.system(size: 10.5))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(TauTheme.Colors.subtleSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(TauTheme.Colors.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(TauTheme.Colors.border, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
            }

            // Main composer card
            VStack(alignment: .leading, spacing: 8) {
                // Image attachments preview strip
                if !store.pendingAttachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.pendingAttachments) { att in
                                ZStack(alignment: .topTrailing) {
                                    if let img = NSImage(data: att.data) {
                                        Image(nsImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 56, height: 56)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    Button {
                                        store.pendingAttachments.removeAll { $0.id == att.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.white, Color.black.opacity(0.65))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                // Native multi-line text input
                NativePromptTextView(
                    text: $store.composerText,
                    placeholder: "选择一个工作区或输入指令开始... (输入 / 查看扩展命令)",
                    onSubmit: {
                        if canSend {
                            store.sendPrompt()
                        }
                    },
                    onPasteImage: { imageData, mimeType in
                        let att = PendingImageAttachment(
                            id: UUID().uuidString,
                            filename: "pasted.png",
                            mimeType: mimeType,
                            data: imageData
                        )
                        store.pendingAttachments.append(att)
                    }
                )
                .frame(minHeight: 42, maxHeight: 180)

                // Bottom toolbar inside composer
                HStack(spacing: 10) {
                    Button {
                        pickImageAttachment()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(TauTheme.Colors.subtleSurface)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("添加图片附件")

                    if !showInlineSelectors {
                        ModelAndThinkingPickerButton(store: store)
                    }

                    if !store.statusEntries.isEmpty {
                        ForEach(store.statusEntries.keys.sorted(), id: \.self) { key in
                            if let val = store.statusEntries[key] {
                                Text(val)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(TauTheme.Colors.subtleSurface)
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    Spacer()

                    if store.state.isStreaming && !canSend {
                        Button {
                            store.abortRun()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(TauTheme.Colors.danger)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("停止生成 (Esc)")
                    } else {
                        Button {
                            store.sendPrompt()
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(canSend ? TauTheme.Colors.accent : TauTheme.Colors.sendDisabled)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .help(store.state.isStreaming ? "插入引导指令 (Steer)" : "发送 (Enter)")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(TauTheme.Colors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: TauTheme.Layout.cornerRadiusLarge))
            .overlay(
                RoundedRectangle(cornerRadius: TauTheme.Layout.cornerRadiusLarge)
                    .stroke(TauTheme.Colors.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.04), radius: 10, y: 3)

            // Extension below-editor widgets
            if !store.belowEditorWidgets.isEmpty {
                WidgetStackView(widgets: store.belowEditorWidgets)
            }
        }
        .frame(maxWidth: TauTheme.Layout.composerMaxWidth)
    }

    private func pickImageAttachment() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .webP, .gif]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let data = try? Data(contentsOf: url) {
                    let ext = url.pathExtension.lowercased()
                    let mime = ext == "jpg" || ext == "jpeg" ? "image/jpeg" :
                               ext == "webp" ? "image/webp" :
                               ext == "gif" ? "image/gif" : "image/png"
                    store.pendingAttachments.append(
                        PendingImageAttachment(
                            id: UUID().uuidString,
                            filename: url.lastPathComponent,
                            mimeType: mime,
                            data: data
                        )
                    )
                }
            }
        }
    }
}

// MARK: - Selectors

struct WorkspacePickerButton: View {
    @Bindable var store: TauStore

    var workspaceName: String {
        URL(fileURLWithPath: store.currentWorkspacePath).lastPathComponent
    }

    var body: some View {
        Menu {
            ForEach(store.workspaceGroups) { group in
                Button {
                    store.selectWorkspace(group.path)
                } label: {
                    HStack {
                        Text(group.name)
                        if group.path == store.currentWorkspacePath {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            Button {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.allowsMultipleSelection = false
                panel.prompt = "选择工作区"
                if panel.runModal() == .OK, let url = panel.url {
                    store.addWorkspace(url)
                }
            } label: {
                Label("选择本地文件夹...", systemImage: "folder.badge.plus")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 12))
                Text(workspaceName.isEmpty ? "选择工作区" : workspaceName)
                    .font(.system(size: 12.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(TauTheme.Colors.primaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

struct ModelAndThinkingPickerButton: View {
    @Bindable var store: TauStore

    var modelLabel: String {
        store.state.model?.name ?? store.state.model?.id ?? "选择模型"
    }

    var body: some View {
        Menu {
            if !store.availableModels.isEmpty {
                Section("模型") {
                    ForEach(store.availableModels) { model in
                        Button {
                            store.selectModel(model)
                        } label: {
                            HStack {
                                Text("\(model.name) (\(model.provider))")
                                if model.id == store.state.model?.id && model.provider == store.state.model?.provider {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
            Section("思考深度") {
                ForEach(store.availableThinkingLevels, id: \.self) { level in
                    Button {
                        store.selectThinkingLevel(level)
                    } label: {
                        HStack {
                            Text(level)
                            if level == store.state.thinkingLevel {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            if !store.messages.isEmpty {
                Divider()
                Button("压缩上下文 (Compact)") {
                    store.triggerCompaction()
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "cpu")
                    .font(.system(size: 11.5))
                Text(modelLabel)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                if store.state.thinkingLevel != "off" {
                    Text("· \(store.state.thinkingLevel)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(TauTheme.Colors.primaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(TauTheme.Colors.subtleSurface.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

private struct WidgetStackView: View {
    let widgets: [String: [String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(widgets.keys.sorted(), id: \.self) { key in
                if let lines = widgets[key] {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TauTheme.Colors.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }
}

// MARK: - Native NSTextView Wrapper for crisp Enter/Shift+Enter & Paste

struct NativePromptTextView: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void
    var onPasteImage: (Data, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = TauPromptNSTextView()
        textView.delegate = context.coordinator
        textView.onSubmit = onSubmit
        textView.onPasteImage = onPasteImage
        textView.placeholderText = placeholder
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: 4)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? TauPromptNSTextView else { return }
        if textView.string != text {
            textView.string = text
            textView.needsDisplay = true
        }
        textView.onSubmit = onSubmit
        textView.onPasteImage = onPasteImage
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativePromptTextView
        init(_ parent: NativePromptTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            textView.needsDisplay = true
        }
    }
}

private final class TauPromptNSTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onPasteImage: ((Data, String) -> Void)?
    var placeholderText: String = ""

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderText.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14),
                .foregroundColor: NSColor.placeholderTextColor
            ]
            let rect = NSRect(x: 5, y: textContainerInset.height, width: bounds.width - 10, height: 24)
            placeholderText.draw(in: rect, withAttributes: attrs)
        }
    }

    override func keyDown(with event: NSEvent) {
        // Return key (36) or Numpad Enter (76) without Shift/Option/Cmd submits
        if (event.keyCode == 36 || event.keyCode == 76),
           !event.modifierFlags.contains(.shift),
           !event.modifierFlags.contains(.option),
           !event.modifierFlags.contains(.command),
           !hasMarkedText() {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if let pngData = pb.data(forType: .png) {
            onPasteImage?(pngData, "image/png")
            return
        }
        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
            onPasteImage?(pngData, "image/png")
            return
        }
        super.paste(sender)
    }
}
