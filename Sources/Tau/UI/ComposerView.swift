import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ComposerView: View {
    @Bindable var store: TauStore
    var showInlineSelectors: Bool = false
    var maxWidth: CGFloat = TauTheme.Layout.composerMaxWidth

    @State private var textHeight: CGFloat = 24

    private var canSend: Bool {
        !store.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || !store.pendingAttachments.isEmpty
        || !store.pendingFileAttachments.isEmpty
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
        VStack(alignment: .leading, spacing: 8) {
            // Extension above-editor widgets
            if !store.aboveEditorWidgets.isEmpty {
                WidgetStackView(widgets: store.aboveEditorWidgets)
            }

            // Floating queued messages card above composer (Image-1 style)
            if !store.queuedFollowUp.isEmpty || !store.queuedSteering.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(store.queuedFollowUp.enumerated()), id: \.offset) { idx, item in
                        HStack(spacing: 8) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Text(item)
                                .font(.system(size: 12.5))
                                .foregroundStyle(TauTheme.Colors.primaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Button {
                                store.editQueuedItem(at: idx)
                            } label: {
                                Image(systemName: "square.and.pencil")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("编辑")

                            Button {
                                store.removeQueuedItem(at: idx)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("删除")

                            Button {
                                store.sendQueuedItemImmediately(at: idx)
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("立即插话发送")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(TauTheme.Colors.subtleSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(TauTheme.Colors.border, lineWidth: 1)
                        )
                    }

                    if !store.queuedSteering.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(TauTheme.Colors.accent)
                            Text("插话发送中: \(store.queuedSteering.count) 条")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("停止并清空") {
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
                }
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

            // Compact Image-3 style composer card
            VStack(alignment: .leading, spacing: 6) {
                // Image & File attachments thumbnail strip (Image-2 style)
                if !store.pendingAttachments.isEmpty || !store.pendingFileAttachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.pendingAttachments) { att in
                                ZStack(alignment: .topTrailing) {
                                    if let img = NSImage(data: att.data) {
                                        Image(nsImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 48, height: 48)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(TauTheme.Colors.border, lineWidth: 1)
                                            )
                                    }
                                    Button {
                                        store.pendingAttachments.removeAll { $0.id == att.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.white, Color.black.opacity(0.65))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                            }

                            ForEach(store.pendingFileAttachments) { file in
                                ZStack(alignment: .topTrailing) {
                                    HStack(spacing: 6) {
                                        Image(systemName: file.iconName)
                                            .font(.system(size: 15))
                                            .foregroundStyle(TauTheme.Colors.accent)
                                        Text(file.filename)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(TauTheme.Colors.primaryText)
                                            .lineLimit(1)
                                            .frame(maxWidth: 130, alignment: .leading)
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 48)
                                    .background(TauTheme.Colors.subtleSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(TauTheme.Colors.border, lineWidth: 1)
                                    )

                                    Button {
                                        store.pendingFileAttachments.removeAll { $0.id == file.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.white, Color.black.opacity(0.65))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                            }
                        }
                        .padding(.top, 4)
                        .padding(.trailing, 4)
                    }
                }

                // Dynamic-height native multi-line text input (starts compact at 1 line)
                NativePromptTextView(
                    text: $store.composerText,
                    calculatedHeight: $textHeight,
                    placeholder: store.state.isStreaming
                        ? (store.queuedFollowUp.isEmpty ? "任务运行中，回车排队等待发送，Cmd+Enter 立即插话" : "再次回车立即发送排队消息，或继续输入...")
                        : "发消息或输入指令，/ 调用扩展命令",
                    onSubmit: {
                        if canSend {
                            store.sendPrompt()
                        } else if store.state.isStreaming && !store.queuedFollowUp.isEmpty {
                            store.promoteQueuedFollowUpsToSteer()
                        }
                    },
                    onSteerSubmit: {
                        if canSend {
                            store.sendPrompt(streamingBehavior: "steer")
                        } else if store.state.isStreaming && !store.queuedFollowUp.isEmpty {
                            store.promoteQueuedFollowUpsToSteer()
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
                    },
                    onDropURLs: { urls in
                        store.attachFilesOrImages(urls: urls)
                    }
                )
                .frame(height: min(max(textHeight, 24), 128))

                // Bottom toolbar inside composer (Image-3 layout)
                HStack(spacing: 8) {
                    Button {
                        pickFilesOrImages()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(TauTheme.Colors.subtleSurface)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("添加文件或图片")

                    WorkspacePickerButton(store: store)

                    Spacer()

                    ModelAndThinkingPickerButton(store: store)

                    if store.state.isStreaming && !canSend {
                        Button {
                            store.abortRun()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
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
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(canSend ? TauTheme.Colors.accent : TauTheme.Colors.sendDisabled)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .help(store.state.isStreaming ? "插入引导指令 (Steer)" : "发送 (Enter)")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(TauTheme.Colors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(TauTheme.Colors.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 10, y: 3)

            // Fixed-height subtle bottom status / extension bar (hidden on empty new session)
            if !store.messages.isEmpty {
                HStack(spacing: 14) {
                    ForEach(store.statusEntries.keys.sorted(), id: \.self) { key in
                        if let val = store.statusEntries[key] {
                            if key == "deepseek-balance" {
                                Label(val, systemImage: "yensign.circle")
                                    .monospacedDigit()
                            } else {
                                Text(val)
                            }
                        }
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(TauTheme.Colors.tertiaryText)
                .lineLimit(1)
                .frame(height: 16)
                .frame(maxWidth: .infinity, alignment: .center)
                .opacity(!store.statusEntries.isEmpty ? 1 : 0)
            }

            // Extension below-editor widgets
            if !store.belowEditorWidgets.isEmpty {
                WidgetStackView(widgets: store.belowEditorWidgets)
            }
        }
        .frame(maxWidth: maxWidth)
    }

    private func pickFilesOrImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "添加"
        if panel.runModal() == .OK {
            store.attachFilesOrImages(urls: panel.urls)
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
            HStack(spacing: 4) {
                Image(systemName: "folder")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text(workspaceName.isEmpty ? "选择工作区" : workspaceName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TauTheme.Colors.primaryText)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
    }
}

struct ModelAndThinkingPickerButton: View {
    @Bindable var store: TauStore

    var modelLabel: String {
        store.state.model?.name ?? store.state.model?.id ?? "选择模型"
    }

    var thinkingLabel: String {
        let lvl = store.state.thinkingLevel
        return lvl.prefix(1).uppercased() + lvl.dropFirst()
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
            Section("思考强度") {
                ForEach(store.availableThinkingLevels, id: \.self) { level in
                    Button {
                        store.selectThinkingLevel(level)
                    } label: {
                        HStack {
                            Text(level.prefix(1).uppercased() + level.dropFirst())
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
                Text(modelLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TauTheme.Colors.primaryText)
                    .lineLimit(1)
                Text(thinkingLabel)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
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

// MARK: - Native NSTextView Wrapper with Dynamic Height

struct NativePromptTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var calculatedHeight: CGFloat
    var placeholder: String
    var onSubmit: () -> Void
    var onSteerSubmit: (() -> Void)? = nil
    var onPasteImage: (Data, String) -> Void
    var onDropURLs: ([URL]) -> Void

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
        textView.onSteerSubmit = onSteerSubmit
        textView.onPasteImage = onPasteImage
        textView.onDropURLs = onDropURLs
        textView.placeholderText = placeholder
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 13.5)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.minSize = NSSize(width: 0, height: 24)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])

        scrollView.documentView = textView
        DispatchQueue.main.async {
            context.coordinator.recalculateHeight(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? TauPromptNSTextView else { return }
        if textView.string != text {
            textView.string = text
            textView.needsDisplay = true
            if text.isEmpty {
                if abs(calculatedHeight - 24) > 1 {
                    calculatedHeight = 24
                }
            } else {
                DispatchQueue.main.async {
                    context.coordinator.recalculateHeight(textView)
                }
            }
        }
        if textView.placeholderText != placeholder {
            textView.placeholderText = placeholder
            textView.needsDisplay = true
        }
        textView.onSubmit = onSubmit
        textView.onSteerSubmit = onSteerSubmit
        textView.onPasteImage = onPasteImage
        textView.onDropURLs = onDropURLs
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativePromptTextView
        init(_ parent: NativePromptTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            textView.needsDisplay = true
            recalculateHeight(textView)
        }

        func recalculateHeight(_ textView: NSTextView) {
            guard let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else { return }
            layoutManager.ensureLayout(for: textContainer)
            let usedRect = layoutManager.usedRect(for: textContainer)
            let newHeight = max(24, ceil(usedRect.height + textView.textContainerInset.height * 2 + 4))
            if abs(parent.calculatedHeight - newHeight) > 1 {
                parent.calculatedHeight = newHeight
            }
        }
    }
}

private final class TauPromptNSTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onSteerSubmit: (() -> Void)?
    var onPasteImage: ((Data, String) -> Void)?
    var onDropURLs: (([URL]) -> Void)?
    var placeholderText: String = ""

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let pb = sender.draggingPasteboard
        if pb.canReadObject(forClasses: [NSURL.self], options: nil)
            || pb.data(forType: .png) != nil
            || pb.data(forType: .tiff) != nil {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            onDropURLs?(urls)
            return true
        }
        if let pngData = pb.data(forType: .png) {
            onPasteImage?(pngData, "image/png")
            return true
        }
        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
            onPasteImage?(pngData, "image/png")
            return true
        }
        return super.performDragOperation(sender)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderText.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13.5),
                .foregroundColor: NSColor.placeholderTextColor
            ]
            let rect = NSRect(x: 5, y: textContainerInset.height, width: bounds.width - 10, height: 22)
            placeholderText.draw(in: rect, withAttributes: attrs)
        }
    }

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76), !hasMarkedText() {
            if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
                onSteerSubmit?()
                return
            }
            if !event.modifierFlags.contains(.shift),
               !event.modifierFlags.contains(.option) {
                onSubmit?()
                return
            }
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
