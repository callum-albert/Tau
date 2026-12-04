import SwiftUI
import AppKit

struct MessageListView: View {
    let messages: [ChatMessage]
    let isStreaming: Bool
    let isCompacting: Bool
    var fontSize: CGFloat = 14
    var maxWidth: CGFloat = TauTheme.Layout.messageMaxWidth

    @State private var isNearBottom = true
    @State private var lastAutoScrollTime: Date = .distantPast

    private var displayEntries: [DisplayEntry] {
        DisplayEntry.group(messages: messages, globalStreaming: isStreaming)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(displayEntries) { entry in
                        switch entry {
                        case .user(let msg):
                            MessageRowView(message: msg, fontSize: fontSize)
                                .id(msg.id)
                        case .assistantRun(let run):
                            AssistantRunView(run: run, fontSize: fontSize)
                                .id(run.id)
                        }
                    }

                    if isCompacting {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在压缩上下文...")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }

                    Color.clear
                        .frame(height: 16)
                        .id("bottom-anchor")
                        .onAppear { isNearBottom = true }
                        .onDisappear { isNearBottom = false }
                }
                .frame(maxWidth: maxWidth, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [
                        TauTheme.Colors.canvasBackground.opacity(0),
                        TauTheme.Colors.canvasBackground
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 22)
                .allowsHitTesting(false)
            }
            .onChange(of: messages.count) { _, _ in
                isNearBottom = true
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: messages.last?.blocks.count) { _, _ in
                if isStreaming && isNearBottom {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: lastMessageContentSignature) { _, _ in
                if isStreaming && isNearBottom {
                    let now = Date()
                    if now.timeIntervalSince(lastAutoScrollTime) >= 0.12 {
                        lastAutoScrollTime = now
                        proxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var lastMessageContentSignature: Int {
        guard let last = messages.last else { return 0 }
        return last.blocks.reduce(0) { acc, block in
            switch block {
            case .text(_, let t): return acc ^ t.count
            case .thinking(_, let t, _): return acc ^ (t.count * 31)
            case .toolCall(let item): return acc ^ (item.outputText.count * 17 + item.argsText.count)
            case .image: return acc ^ 7
            }
        }
    }
}

// MARK: - Grouped Assistant Run (Collapsible Thinking & Tools)

private enum DisplayEntry: Identifiable {
    case user(ChatMessage)
    case assistantRun(AssistantRun)

    var id: String {
        switch self {
        case .user(let m): return "u-\(m.id)"
        case .assistantRun(let r): return "r-\(r.id)"
        }
    }

    static func group(messages: [ChatMessage], globalStreaming: Bool) -> [DisplayEntry] {
        var entries: [DisplayEntry] = []
        var currentAssistantMsgs: [ChatMessage] = []

        func flushAssistantRun(isLast: Bool) {
            guard !currentAssistantMsgs.isEmpty else { return }
            let runId = currentAssistantMsgs.first?.id ?? UUID().uuidString
            let isRunning = isLast && (globalStreaming || currentAssistantMsgs.contains(where: { $0.isStreaming }))
            entries.append(.assistantRun(AssistantRun(id: runId, messages: currentAssistantMsgs, isRunning: isRunning)))
            currentAssistantMsgs.removeAll()
        }

        for msg in messages {
            if msg.role == .user {
                flushAssistantRun(isLast: false)
                entries.append(.user(msg))
            } else {
                currentAssistantMsgs.append(msg)
            }
        }
        flushAssistantRun(isLast: true)
        return entries
    }
}

private struct AssistantRun {
    let id: String
    let messages: [ChatMessage]
    let isRunning: Bool

    var processBlocks: [ChatBlock] {
        var result: [ChatBlock] = []
        for (mIdx, msg) in messages.enumerated() {
            let isLastMsg = (mIdx == messages.count - 1)
            for block in msg.blocks {
                switch block {
                case .thinking, .toolCall:
                    result.append(block)
                case .text:
                    // Intermediate text before a tool call stays inside process steps; final message's text renders outside
                    if !isLastMsg || msg.blocks.contains(where: { if case .toolCall = $0 { return true }; return false }) && isRunning {
                        result.append(block)
                    }
                case .image:
                    break
                }
            }
        }
        return result
    }

    var finalBlocks: [ChatBlock] {
        guard let last = messages.last else { return [] }
        return last.blocks.filter { block in
            switch block {
            case .text, .image:
                // Only show outside if it's the final response (or no tool calls follow in this message)
                return !(isRunning && last.blocks.contains(where: { if case .toolCall = $0 { return true }; return false }))
            case .thinking, .toolCall:
                return false
            }
        }
    }

    var toolCount: Int {
        processBlocks.reduce(0) { acc, b in
            if case .toolCall = b { return acc + 1 }
            return acc
        }
    }

    var thinkingCount: Int {
        processBlocks.reduce(0) { acc, b in
            if case .thinking = b { return acc + 1 }
            return acc
        }
    }

    var errorMessage: String? {
        messages.last?.errorMessage
    }

    var lastUsage: PiUsage? {
        messages.last?.usage
    }

    var startTime: Date {
        messages.first?.timestamp ?? Date()
    }

    var endTime: Date? {
        isRunning ? nil : (messages.last?.completedAt ?? messages.last?.timestamp)
    }
}

private struct AssistantRunView: View {
    let run: AssistantRun
    let fontSize: CGFloat
    @State private var isExpanded = false

    private var summaryTitle: String {
        if run.isRunning {
            if run.toolCount > 0 {
                return "正在执行（已调用 \(run.toolCount) 个工具）"
            }
            return "正在深度思考..."
        } else {
            if run.toolCount > 0 && run.thinkingCount > 0 {
                return "已思考并调用 \(run.toolCount) 个工具"
            } else if run.toolCount > 0 {
                return "已调用 \(run.toolCount) 个工具"
            } else {
                return "已深度思考"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !run.processBlocks.isEmpty || run.isRunning {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                isExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if run.isRunning {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(TauTheme.Colors.success)
                                }
                                Text(summaryTitle)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(TauTheme.Colors.subtleSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)

                        RunElapsedTimerView(
                            startTime: run.startTime,
                            endTime: run.endTime,
                            isRunning: run.isRunning
                        )
                    }

                    if isExpanded && !run.processBlocks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(run.processBlocks) { block in
                                switch block {
                                case .thinking(_, let text, let thinkingStreaming):
                                    ThinkingBlockView(text: text, isStreaming: thinkingStreaming)
                                case .toolCall(let item):
                                    ToolCallCardView(item: item)
                                case .text(_, let text):
                                    MarkdownBlockView(text: text, fontSize: max(12, fontSize - 1))
                                case .image:
                                    EmptyView()
                                }
                            }
                        }
                        .padding(.leading, 8)
                    }
                }
            }

            ForEach(run.finalBlocks) { block in
                switch block {
                case .text(_, let text):
                    MarkdownBlockView(text: text, fontSize: fontSize)
                case .image(_, let data, _):
                    if let nsImage = NSImage(data: data) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 320, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                default:
                    EmptyView()
                }
            }

            if let err = run.errorMessage, !err.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(TauTheme.Colors.danger)
                    Text(err)
                        .font(.system(size: 12.5))
                        .foregroundStyle(TauTheme.Colors.danger)
                        .textSelection(.enabled)
                }
                .padding(10)
                .background(TauTheme.Colors.danger.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RunElapsedTimerView: View {
    let startTime: Date
    let endTime: Date?
    let isRunning: Bool

    var body: some View {
        if isRunning {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(startTime))
                timerContent(elapsed: elapsed, running: true)
            }
        } else {
            let elapsed = max(0, (endTime ?? startTime).timeIntervalSince(startTime))
            if elapsed >= 0.05 {
                timerContent(elapsed: elapsed, running: false)
            }
        }
    }

    private func timerContent(elapsed: TimeInterval, running: Bool) -> some View {
        HStack(spacing: 4) {
            if running {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "clock")
                    .font(.system(size: 10.5))
                    .foregroundStyle(TauTheme.Colors.tertiaryText)
            }
            Text(formatDuration(elapsed))
                .font(.system(size: 11.5, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(running ? .secondary : TauTheme.Colors.tertiaryText)
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        if seconds < 60 {
            return String(format: "%.1fs", seconds)
        }
        let mins = Int(seconds) / 60
        let secs = seconds.truncatingRemainder(dividingBy: 60)
        return String(format: "%dm %.1fs", mins, secs)
    }
}

private struct MessageRowView: View {
    let message: ChatMessage
    var fontSize: CGFloat = 14

    var body: some View {
        if message.role == .user {
            userView
        } else {
            assistantView
        }
    }

    private var userView: some View {
        HStack {
            Spacer(minLength: 80)
            VStack(alignment: .trailing, spacing: 8) {
                ForEach(message.blocks) { block in
                    switch block {
                    case .text(_, let text):
                        Text(text)
                            .font(.system(size: fontSize))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(TauTheme.Colors.subtleSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(TauTheme.Colors.border, lineWidth: 1)
                            )
                    case .image(_, let data, _):
                        if let nsImage = NSImage(data: data) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 260, maxHeight: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(TauTheme.Colors.border, lineWidth: 1)
                                )
                        }
                    default:
                        EmptyView()
                    }
                }
            }
        }
    }

    private var assistantView: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(message.blocks) { block in
                switch block {
                case .thinking(_, let text, let thinkingStreaming):
                    ThinkingBlockView(text: text, isStreaming: thinkingStreaming)
                case .toolCall(let item):
                    ToolCallCardView(item: item)
                case .text(_, let text):
                    MarkdownBlockView(text: text, fontSize: fontSize)
                case .image(_, let data, _):
                    if let nsImage = NSImage(data: data) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 320, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            if message.isStreaming && message.blocks.isEmpty {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("思考中...")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }

            if let err = message.errorMessage, !err.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(TauTheme.Colors.danger)
                    Text(err)
                        .font(.system(size: 12.5))
                        .foregroundStyle(TauTheme.Colors.danger)
                        .textSelection(.enabled)
                }
                .padding(10)
                .background(TauTheme.Colors.danger.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if !message.isStreaming, let usage = message.usage, usage.totalTokens > 0 {
                HStack(spacing: 10) {
                    Text("\(usage.totalTokens) tokens")
                    if usage.totalCost > 0 {
                        Text(String(format: "$%.4f", usage.totalCost))
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(TauTheme.Colors.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ThinkingBlockView: View {
    let text: String
    let isStreaming: Bool
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    if isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "brain")
                            .font(.system(size: 11))
                    }
                    Text(isStreaming ? "深度思考中..." : "已深度思考")
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(TauTheme.Colors.subtleSurface)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)

            if isExpanded || isStreaming {
                Text(text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TauTheme.Colors.subtleSurface.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(TauTheme.Colors.border, lineWidth: 1)
                    )
            }
        }
    }
}

private struct ToolCallCardView: View {
    let item: ToolCallItem
    @State private var isExpanded = false

    private var iconName: String {
        switch item.toolName {
        case "bash": return "terminal"
        case "read": return "doc.text"
        case "edit": return "pencil.line"
        case "write": return "square.and.pencil"
        default: return "wrench.and.screwdriver"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    if item.isRunning {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: item.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(item.isError ? TauTheme.Colors.danger : TauTheme.Colors.success)
                    }

                    Image(systemName: iconName)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    Text(item.toolName)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(TauTheme.Colors.primaryText)

                    if !item.argsSummary.isEmpty {
                        Text(item.argsSummary)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()

                    if let ms = item.durationMs {
                        Text(ms >= 1000 ? String(format: "%.1fs", Double(ms) / 1000.0) : "\(ms)ms")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TauTheme.Colors.tertiaryText)
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    if !item.argsText.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("参数")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: true) {
                                Text(item.argsText)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 140)
                        }
                    }

                    if !item.outputText.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("输出")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(item.isError ? TauTheme.Colors.danger : .secondary)
                            ScrollView([.vertical, .horizontal], showsIndicators: true) {
                                Text(item.outputText)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(item.isError ? TauTheme.Colors.danger : TauTheme.Colors.primaryText)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 220)
                        }
                    }
                }
                .padding(12)
                .background(TauTheme.Colors.subtleSurface.opacity(0.45))
            }
        }
        .background(TauTheme.Colors.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(item.isError ? TauTheme.Colors.danger.opacity(0.4) : TauTheme.Colors.border, lineWidth: 1)
        )
    }
}
