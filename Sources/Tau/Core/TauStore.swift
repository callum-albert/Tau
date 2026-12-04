import Foundation
import SwiftUI
import AppKit

enum SidebarDestination: Hashable {
    case chat
    case extensions
    case settings
}

@MainActor
@Observable
final class TauStore {
    // Navigation & Layout
    var destination: SidebarDestination = .chat
    var isSidebarVisible: Bool = true
    var isRightSidebarVisible: Bool = false
    var sessionSearchQuery: String = ""

    // Workspace & Session
    var workspaceGroups: [WorkspaceGroup] = []
    var currentWorkspacePath: String
    var activeSessionFile: String?
    var isEphemeral: Bool = false
    var isSwitchingSession: Bool = false

    // Runtime & RPC State
    private let rpcClient = PiRPCClient()
    private let sessionStore = SessionStore()
    var piVersion: String = PiRuntimeManager.shared.currentVersion()
    var isConnected: Bool = false
    var connectionError: String?

    var state = PiStateData()
    var availableModels: [PiModelInfo] = []
    var availableThinkingLevels: [String] = ["off", "minimal", "low", "medium", "high"]
    var availableCommands: [PiCommandInfo] = []

    // Conversation
    var messages: [ChatMessage] = []
    var composerText: String = ""
    var pendingAttachments: [PendingImageAttachment] = []
    var pendingFileAttachments: [PendingFileAttachment] = []
    var queuedSteering: [String] = []
    var queuedFollowUp: [String] = []

    private let savedProviderKey = "tau.preferredProvider"
    private let savedModelIdKey = "tau.preferredModelId"
    private let savedThinkingKey = "tau.preferredThinkingLevel"

    // Extension UI
    var activeDialogRequest: ExtensionUIRequest?
    var statusEntries: [String: String] = [:]
    var aboveEditorWidgets: [String: [String]] = [:]
    var belowEditorWidgets: [String: [String]] = [:]
    var toasts: [ToastNotification] = []
    var windowTitle: String?

    // Streaming & session switching tracking
    private var streamingMessageId: String?
    private var streamingBlocksByIndex: [Int: ChatBlock] = [:]
    private var sessionSwitchTask: Task<Void, Never>?
    private var sessionMessageCache: [String: [ChatMessage]] = [:]

    init() {
        let saved = sessionStore.savedWorkspacePaths()
        let defaultWS = PiRuntimeManager.shared.defaultWorkspaceDirectory
        try? FileManager.default.createDirectory(at: defaultWS, withIntermediateDirectories: true)
        self.currentWorkspacePath = saved.first ?? defaultWS.path
        setupRPCHandlers()
        refreshWorkspaces()
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        refreshWorkspaces()
        if let firstWorkspace = workspaceGroups.first?.path,
           !FileManager.default.fileExists(atPath: currentWorkspacePath) {
            currentWorkspacePath = firstWorkspace
        }
        await startSession(workspacePath: currentWorkspacePath, sessionFile: nil)
    }

    func refreshWorkspaces() {
        workspaceGroups = sessionStore.loadWorkspaceGroups()
    }

    func addWorkspace(_ url: URL) {
        sessionStore.addWorkspacePath(url.path)
        currentWorkspacePath = url.path
        refreshWorkspaces()
        Task {
            await startSession(workspacePath: url.path, sessionFile: nil)
        }
    }

    func selectWorkspace(_ path: String) {
        currentWorkspacePath = path
        destination = .chat
        Task {
            await startSession(workspacePath: path, sessionFile: nil)
        }
    }

    func startNewSession() {
        destination = .chat
        activeSessionFile = nil
        messages = []
        statusEntries = [:]
        aboveEditorWidgets = [:]
        belowEditorWidgets = [:]
        Task {
            if isConnected {
                _ = try? await rpcClient.sendCommand("new_session")
                await syncStateAndMessages()
            } else {
                await startSession(workspacePath: currentWorkspacePath, sessionFile: nil)
            }
            refreshWorkspaces()
        }
    }

    func openSession(_ item: SessionItem) {
        let sameWorkspace = (item.cwd == currentWorkspacePath)
        destination = .chat
        currentWorkspacePath = item.cwd
        activeSessionFile = item.filePath
        isEphemeral = false
        isSwitchingSession = true

        // Cancel any in-flight switch so fast clicks never race
        sessionSwitchTask?.cancel()

        // 1) Instant UI update from in-memory cache if available
        if let cached = sessionMessageCache[item.filePath], !cached.isEmpty {
            self.messages = cached
        }

        let targetFile = item.filePath
        let targetCwd = item.cwd

        sessionSwitchTask = Task {
            // 2) Fast local JSONL pre-load if not cached yet (renders in <5ms before RPC completes)
            if sessionMessageCache[targetFile] == nil {
                let localMsgs = await Task.detached(priority: .userInitiated) {
                    Self.parseLocalSessionMessages(at: targetFile)
                }.value
                if Task.isCancelled || self.activeSessionFile != targetFile { return }
                if !localMsgs.isEmpty {
                    self.sessionMessageCache[targetFile] = localMsgs
                    self.messages = localMsgs
                }
            }

            if Task.isCancelled || self.activeSessionFile != targetFile { return }

            if sameWorkspace && rpcClient.isRunning {
                do {
                    _ = try await rpcClient.sendCommand("switch_session", payload: ["sessionPath": targetFile])
                    if Task.isCancelled || self.activeSessionFile != targetFile { return }
                    streamingMessageId = nil
                    streamingBlocksByIndex = [:]
                    statusEntries = [:]
                    aboveEditorWidgets = [:]
                    belowEditorWidgets = [:]
                    await syncStateAndMessages()
                    isSwitchingSession = false
                    return
                } catch {
                    // Fallback to full restart if switch_session fails
                }
            }
            if Task.isCancelled || self.activeSessionFile != targetFile { return }
            await startSession(workspacePath: targetCwd, sessionFile: targetFile)
            if self.activeSessionFile == targetFile {
                isSwitchingSession = false
            }
        }
    }

    func toggleEphemeral() {
        isEphemeral.toggle()
        activeSessionFile = nil
        messages = []
        Task {
            await startSession(workspacePath: currentWorkspacePath, sessionFile: nil)
        }
    }

    func deleteSession(_ item: SessionItem) {
        let wasActive = (activeSessionFile == item.filePath)
        try? sessionStore.deleteSession(item)
        refreshWorkspaces()
        if wasActive {
            startNewSession()
        }
    }

    func restartRuntime() async {
        piVersion = PiRuntimeManager.shared.currentVersion()
        await startSession(workspacePath: currentWorkspacePath, sessionFile: activeSessionFile)
    }

    private func startSession(workspacePath: String, sessionFile: String?) async {
        connectionError = nil
        isConnected = false
        // Only clear messages immediately when explicitly opening an empty/new session;
        // when opening an existing session, keep previous content until new messages arrive to avoid flashing the home view.
        if sessionFile == nil {
            messages = []
        }
        streamingMessageId = nil
        streamingBlocksByIndex = [:]
        statusEntries = [:]
        aboveEditorWidgets = [:]
        belowEditorWidgets = [:]

        do {
            let exe = try PiRuntimeManager.shared.ensureRuntimeExecutable()
            piVersion = PiRuntimeManager.shared.currentVersion()
            let cwdURL = URL(fileURLWithPath: workspacePath, isDirectory: true)
            let fallbackCwd = PiRuntimeManager.shared.defaultWorkspaceDirectory
            try? FileManager.default.createDirectory(at: fallbackCwd, withIntermediateDirectories: true)
            let finalCwd = FileManager.default.fileExists(atPath: cwdURL.path) ? cwdURL : fallbackCwd

            try rpcClient.start(
                executable: exe,
                workingDirectory: finalCwd,
                agentDirectory: PiRuntimeManager.shared.agentDirectory,
                ephemeral: isEphemeral,
                sessionPath: sessionFile
            )
            isConnected = true
            await applySavedModelAndThinkingIfNeeded()
            await syncStateAndMessages()
            await loadModelsAndCommands()
        } catch {
            connectionError = error.localizedDescription
            isConnected = false
        }
    }

    // MARK: - RPC Sync

    func syncStateAndMessages() async {
        do {
            let stateResp = try await rpcClient.sendCommand("get_state")
            if let data = stateResp["data"]?.objectValue {
                applyStateData(data)
            }
            let msgResp = try await rpcClient.sendCommand("get_messages")
            if let data = msgResp["data"]?.objectValue,
               let rawMessages = data["messages"]?.arrayValue {
                let parsed = reconstructMessages(from: rawMessages)
                self.messages = parsed
                if let file = activeSessionFile {
                    self.sessionMessageCache[file] = parsed
                }
            }
        } catch {
            // Non-fatal if shutting down
        }
    }

    func loadModelsAndCommands() async {
        if let modelsResp = try? await rpcClient.sendCommand("get_available_models"),
           let data = modelsResp["data"]?.objectValue,
           let list = data["models"]?.arrayValue {
            availableModels = list.compactMap { parseModel($0) }
        }

        if let levelsResp = try? await rpcClient.sendCommand("get_available_thinking_levels"),
           let data = levelsResp["data"]?.objectValue,
           let levels = data["levels"]?.arrayValue {
            let parsed = levels.compactMap { $0.stringValue }
            if !parsed.isEmpty {
                availableThinkingLevels = parsed
            }
        }

        if let cmdResp = try? await rpcClient.sendCommand("get_commands"),
           let data = cmdResp["data"]?.objectValue,
           let cmds = data["commands"]?.arrayValue {
            availableCommands = cmds.compactMap { item in
                guard let name = item["name"]?.stringValue else { return nil }
                return PiCommandInfo(
                    name: name,
                    description: item["description"]?.stringValue ?? "",
                    source: item["source"]?.stringValue ?? "extension"
                )
            }
        }
    }

    // MARK: - User Actions

    func sendPrompt(streamingBehavior: String? = nil) {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)

        // If streaming and input is empty, pressing Enter promotes queued follow-up messages to immediate steer
        if trimmed.isEmpty && pendingAttachments.isEmpty && pendingFileAttachments.isEmpty {
            if state.isStreaming && !queuedFollowUp.isEmpty {
                promoteQueuedFollowUpsToSteer()
            }
            return
        }

        let fileRefs = pendingFileAttachments.map { "@\($0.displayPath)" }.joined(separator: " ")
        let combinedMessage: String
        if fileRefs.isEmpty {
            combinedMessage = trimmed
        } else if trimmed.isEmpty {
            combinedMessage = fileRefs
        } else {
            combinedMessage = "\(fileRefs)\n\(trimmed)"
        }

        let attachmentsToSend = pendingAttachments
        composerText = ""
        pendingAttachments = []
        pendingFileAttachments = []

        if !isEphemeral {
            sessionStore.addWorkspacePath(currentWorkspacePath)
        }

        Task {
            if !rpcClient.isRunning {
                await startSession(workspacePath: currentWorkspacePath, sessionFile: activeSessionFile)
            }
            var payload: [String: Any] = ["message": combinedMessage]
            if !attachmentsToSend.isEmpty {
                payload["images"] = attachmentsToSend.map { att in
                    [
                        "type": "image",
                        "data": att.base64String,
                        "mimeType": att.mimeType
                    ]
                }
            }
            if state.isStreaming {
                // Default to followUp (wait in floating queue above composer); Cmd+Enter or ↑ sends as steer
                payload["streamingBehavior"] = streamingBehavior ?? "followUp"
            }

            do {
                _ = try await rpcClient.sendCommand("prompt", payload: payload)
            } catch {
                addToast("发送失败: \(error.localizedDescription)", level: "error")
            }
        }
    }

    func promoteQueuedFollowUpsToSteer() {
        Task {
            let itemsToSend: [String]
            if let cleared = try? await rpcClient.sendCommand("clear_queue"),
               let data = cleared["data"]?.objectValue {
                let followUp = data["followUp"]?.arrayValue?.compactMap { $0.stringValue } ?? []
                itemsToSend = followUp.isEmpty ? queuedFollowUp : followUp
            } else {
                itemsToSend = queuedFollowUp
            }
            queuedFollowUp = []
            for msg in itemsToSend where !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try? await rpcClient.sendCommand("steer", payload: ["message": msg])
            }
        }
    }

    func sendQueuedItemImmediately(at index: Int) {
        guard index >= 0 && index < queuedFollowUp.count else { return }
        let target = queuedFollowUp[index]
        Task {
            if let cleared = try? await rpcClient.sendCommand("clear_queue"),
               let data = cleared["data"]?.objectValue {
                var followUp = data["followUp"]?.arrayValue?.compactMap { $0.stringValue } ?? []
                if index < followUp.count {
                    followUp.remove(at: index)
                }
                _ = try? await rpcClient.sendCommand("steer", payload: ["message": target])
                for remaining in followUp {
                    _ = try? await rpcClient.sendCommand("follow_up", payload: ["message": remaining])
                }
            } else {
                queuedFollowUp.remove(at: index)
                _ = try? await rpcClient.sendCommand("steer", payload: ["message": target])
            }
        }
    }

    func editQueuedItem(at index: Int) {
        guard index >= 0 && index < queuedFollowUp.count else { return }
        let target = queuedFollowUp[index]
        composerText = target
        removeQueuedItem(at: index)
    }

    func removeQueuedItem(at index: Int) {
        guard index >= 0 && index < queuedFollowUp.count else { return }
        Task {
            if let cleared = try? await rpcClient.sendCommand("clear_queue"),
               let data = cleared["data"]?.objectValue {
                var followUp = data["followUp"]?.arrayValue?.compactMap { $0.stringValue } ?? []
                if index < followUp.count {
                    followUp.remove(at: index)
                }
                for remaining in followUp {
                    _ = try? await rpcClient.sendCommand("follow_up", payload: ["message": remaining])
                }
            } else {
                queuedFollowUp.remove(at: index)
            }
        }
    }

    func abortRun() {
        Task {
            if let cleared = try? await rpcClient.sendCommand("clear_queue"),
               let data = cleared["data"]?.objectValue {
                let steering = data["steering"]?.arrayValue?.compactMap { $0.stringValue } ?? []
                let followUp = data["followUp"]?.arrayValue?.compactMap { $0.stringValue } ?? []
                let restored = (steering + followUp).joined(separator: "\n")
                if !restored.isEmpty && composerText.isEmpty {
                    composerText = restored
                }
            }
            _ = try? await rpcClient.sendCommand("abort")
        }
    }

    func selectModel(_ model: PiModelInfo) {
        UserDefaults.standard.set(model.provider, forKey: savedProviderKey)
        UserDefaults.standard.set(model.id, forKey: savedModelIdKey)
        var snap = ExtensionManager.shared.loadSettings()
        snap.defaultProvider = model.provider
        snap.defaultModel = model.id
        try? ExtensionManager.shared.saveSettings(snap)

        Task {
            do {
                let resp = try await rpcClient.sendCommand("set_model", payload: [
                    "provider": model.provider,
                    "modelId": model.id
                ])
                if let data = resp["data"]?.objectValue, let parsed = parseModel(.object(data)) {
                    state.model = parsed
                }
            } catch {
                addToast("切换模型失败: \(error.localizedDescription)", level: "error")
            }
        }
    }

    func selectThinkingLevel(_ level: String) {
        UserDefaults.standard.set(level, forKey: savedThinkingKey)
        var snap = ExtensionManager.shared.loadSettings()
        snap.defaultThinkingLevel = level
        try? ExtensionManager.shared.saveSettings(snap)

        Task {
            do {
                _ = try await rpcClient.sendCommand("set_thinking_level", payload: ["level": level])
                state.thinkingLevel = level
            } catch {
                addToast("切换思考深度失败: \(error.localizedDescription)", level: "error")
            }
        }
    }

    private func applySavedModelAndThinkingIfNeeded() async {
        if let provider = UserDefaults.standard.string(forKey: savedProviderKey),
           let modelId = UserDefaults.standard.string(forKey: savedModelIdKey),
           !provider.isEmpty, !modelId.isEmpty {
            _ = try? await rpcClient.sendCommand("set_model", payload: [
                "provider": provider,
                "modelId": modelId
            ])
        }
        if let level = UserDefaults.standard.string(forKey: savedThinkingKey), !level.isEmpty {
            _ = try? await rpcClient.sendCommand("set_thinking_level", payload: ["level": level])
        }
    }

    func triggerCompaction() {
        Task {
            do {
                _ = try await rpcClient.sendCommand("compact")
                addToast("上下文压缩完成", level: "info")
            } catch {
                addToast("压缩失败: \(error.localizedDescription)", level: "error")
            }
        }
    }

    func respondToExtensionDialog(id: String, value: String? = nil, confirmed: Bool? = nil, cancelled: Bool = false) {
        rpcClient.sendExtensionUIResponse(id: id, value: value, confirmed: confirmed, cancelled: cancelled)
        if activeDialogRequest?.id == id {
            activeDialogRequest = nil
        }
    }

    func addToast(_ message: String, level: String = "info") {
        let toast = ToastNotification(
            id: UUID().uuidString,
            message: message,
            level: level,
            createdAt: Date()
        )
        toasts.append(toast)
        Task {
            try? await Task.sleep(for: .seconds(4))
            toasts.removeAll { $0.id == toast.id }
        }
    }

    func attachFilesOrImages(urls: [URL]) {
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "tiff", "tif", "bmp"]
        for url in urls {
            let ext = url.pathExtension.lowercased()
            if imageExtensions.contains(ext), let rawData = try? Data(contentsOf: url) {
                let (finalData, mime) = normalizeImageData(rawData, ext: ext)
                pendingAttachments.append(
                    PendingImageAttachment(
                        id: UUID().uuidString,
                        filename: url.lastPathComponent,
                        mimeType: mime,
                        data: finalData
                    )
                )
            } else {
                let prefix = currentWorkspacePath.hasSuffix("/") ? currentWorkspacePath : currentWorkspacePath + "/"
                let displayPath = url.path.hasPrefix(prefix)
                    ? String(url.path.dropFirst(prefix.count))
                    : url.path
                if !pendingFileAttachments.contains(where: { $0.path == url.path }) {
                    pendingFileAttachments.append(
                        PendingFileAttachment(
                            id: UUID().uuidString,
                            filename: url.lastPathComponent,
                            path: url.path,
                            displayPath: displayPath
                        )
                    )
                }
            }
        }
    }

    func attachImageData(_ data: Data, filename: String = "dropped.png") {
        let (finalData, mime) = normalizeImageData(data, ext: "png")
        pendingAttachments.append(
            PendingImageAttachment(
                id: UUID().uuidString,
                filename: filename,
                mimeType: mime,
                data: finalData
            )
        )
    }

    private func normalizeImageData(_ data: Data, ext: String) -> (Data, String) {
        switch ext {
        case "jpg", "jpeg": return (data, "image/jpeg")
        case "webp": return (data, "image/webp")
        case "gif": return (data, "image/gif")
        case "png": return (data, "image/png")
        default:
            if let rep = NSBitmapImageRep(data: data),
               let png = rep.representation(using: .png, properties: [:]) {
                return (png, "image/png")
            }
            return (data, "image/png")
        }
    }

    // MARK: - Event Handling

    private func setupRPCHandlers() {
        rpcClient.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleRPCEvent(event)
            }
        }
        rpcClient.onExit = { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isConnected = false
                self.state.isStreaming = false
                if status != 0 {
                    self.connectionError = "Pi 进程意外退出 (code \(status))"
                }
            }
        }
    }

    private func handleRPCEvent(_ event: [String: JSONValue]) {
        guard let type = event["type"]?.stringValue else { return }

        switch type {
        case "agent_start":
            state.isStreaming = true

        case "agent_settled":
            state.isStreaming = false
            if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                messages[lastIdx].isStreaming = false
                if messages[lastIdx].completedAt == nil {
                    messages[lastIdx].completedAt = Date()
                }
            }
            streamingMessageId = nil
            streamingBlocksByIndex = [:]
            refreshWorkspaces()

        case "message_start":
            if let msgObj = event["message"]?.objectValue {
                handleMessageStart(msgObj)
            }

        case "message_update":
            if let ame = event["assistantMessageEvent"]?.objectValue {
                handleMessageUpdate(ame, usage: event["usage"])
            }

        case "message_end":
            if let msgObj = event["message"]?.objectValue {
                handleMessageEnd(msgObj)
            }

        case "tool_execution_start":
            handleToolStart(event)

        case "tool_execution_update":
            handleToolUpdate(event)

        case "tool_execution_end":
            handleToolEnd(event)

        case "compaction_start":
            state.isCompacting = true

        case "compaction_end":
            state.isCompacting = false

        case "queue_update":
            queuedSteering = event["steering"]?.arrayValue?.compactMap { $0.stringValue } ?? []
            queuedFollowUp = event["followUp"]?.arrayValue?.compactMap { $0.stringValue } ?? []

        case "session_info_changed":
            state.sessionName = event["name"]?.stringValue
            refreshWorkspaces()

        case "thinking_level_changed":
            if let level = event["level"]?.stringValue {
                state.thinkingLevel = level
            }

        case "extension_error":
            let err = event["error"]?.stringValue ?? "扩展执行出错"
            addToast(err, level: "error")

        case "extension_ui_request":
            handleExtensionUIRequest(event)

        default:
            break
        }
    }

    private func handleMessageStart(_ msgObj: [String: JSONValue]) {
        let roleStr = msgObj["role"]?.stringValue ?? ""
        if roleStr == "system" || roleStr == "toolResult" { return }

        let role: ChatRole = (roleStr == "user") ? .user : .assistant
        let msgId = UUID().uuidString
        let blocks = parseBlocks(from: msgObj["content"])

        let chatMsg = ChatMessage(
            id: msgId,
            role: role,
            blocks: blocks,
            timestamp: Date(),
            isStreaming: role == .assistant
        )
        messages.append(chatMsg)

        if role == .assistant {
            streamingMessageId = msgId
            streamingBlocksByIndex = [:]
        }
    }

    private func handleMessageUpdate(_ ame: [String: JSONValue], usage: JSONValue?) {
        guard let msgId = streamingMessageId,
              let msgIdx = messages.firstIndex(where: { $0.id == msgId }),
              let subType = ame["type"]?.stringValue else { return }

        let contentIdx = ame["contentIndex"]?.intValue ?? 0

        switch subType {
        case "text_start":
            streamingBlocksByIndex[contentIdx] = .text(id: "\(msgId)-text-\(contentIdx)", text: "")

        case "text_delta":
            let delta = ame["delta"]?.stringValue ?? ""
            if case .text(let id, let existing) = streamingBlocksByIndex[contentIdx] {
                streamingBlocksByIndex[contentIdx] = .text(id: id, text: existing + delta)
            } else {
                streamingBlocksByIndex[contentIdx] = .text(id: "\(msgId)-text-\(contentIdx)", text: delta)
            }

        case "text_end":
            let final = ame["content"]?.stringValue ?? ""
            streamingBlocksByIndex[contentIdx] = .text(id: "\(msgId)-text-\(contentIdx)", text: final)

        case "thinking_start":
            streamingBlocksByIndex[contentIdx] = .thinking(id: "\(msgId)-think-\(contentIdx)", text: "", isStreaming: true)

        case "thinking_delta":
            let delta = ame["delta"]?.stringValue ?? ""
            if case .thinking(let id, let existing, _) = streamingBlocksByIndex[contentIdx] {
                streamingBlocksByIndex[contentIdx] = .thinking(id: id, text: existing + delta, isStreaming: true)
            } else {
                streamingBlocksByIndex[contentIdx] = .thinking(id: "\(msgId)-think-\(contentIdx)", text: delta, isStreaming: true)
            }

        case "thinking_end":
            let final = ame["content"]?.stringValue ?? ""
            streamingBlocksByIndex[contentIdx] = .thinking(id: "\(msgId)-think-\(contentIdx)", text: final, isStreaming: false)

        case "toolcall_start":
            let callId = ame["id"]?.stringValue ?? UUID().uuidString
            let toolName = ame["toolName"]?.stringValue ?? "tool"
            let item = ToolCallItem(id: callId, toolName: toolName, argsText: "", argsSummary: "")
            streamingBlocksByIndex[contentIdx] = .toolCall(item)

        case "toolcall_delta":
            let delta = ame["delta"]?.stringValue ?? ""
            if case .toolCall(var item) = streamingBlocksByIndex[contentIdx] {
                item.argsText += delta
                streamingBlocksByIndex[contentIdx] = .toolCall(item)
            }

        case "toolcall_end":
            if let tc = ame["toolCall"]?.objectValue {
                let callId = tc["id"]?.stringValue ?? UUID().uuidString
                let toolName = tc["name"]?.stringValue ?? "tool"
                let argsVal = tc["arguments"]
                let item = ToolCallItem(
                    id: callId,
                    toolName: toolName,
                    argsText: argsVal?.prettyPrinted() ?? "",
                    argsSummary: summarizeToolArgs(toolName: toolName, args: argsVal),
                    isRunning: true
                )
                streamingBlocksByIndex[contentIdx] = .toolCall(item)
            }

        default:
            break
        }

        let orderedBlocks = streamingBlocksByIndex.keys.sorted().compactMap { streamingBlocksByIndex[$0] }
        messages[msgIdx].blocks = orderedBlocks
        if let u = parseUsage(usage) {
            messages[msgIdx].usage = u
        }
    }

    private func handleMessageEnd(_ msgObj: [String: JSONValue]) {
        let roleStr = msgObj["role"]?.stringValue ?? ""
        if roleStr == "system" || roleStr == "toolResult" { return }

        let parsedBlocks = parseBlocks(from: msgObj["content"])
        let errorMsg = msgObj["errorMessage"]?.stringValue
        let usage = parseUsage(msgObj["usage"])

        if roleStr == "assistant",
           let msgId = streamingMessageId,
           let idx = messages.firstIndex(where: { $0.id == msgId }) {
            // Preserve live tool outputs if already populated by tool_execution_* events
            var mergedBlocks = parsedBlocks
            for bIdx in mergedBlocks.indices {
                if case .toolCall(var tc) = mergedBlocks[bIdx],
                   let existing = messages[idx].blocks.compactMap({ block -> ToolCallItem? in
                       if case .toolCall(let old) = block, old.id == tc.id { return old }
                       return nil
                   }).first {
                    tc.outputText = existing.outputText
                    tc.isError = existing.isError
                    tc.isRunning = existing.isRunning
                    tc.durationMs = existing.durationMs
                    mergedBlocks[bIdx] = .toolCall(tc)
                }
            }
            messages[idx].blocks = mergedBlocks
            messages[idx].isStreaming = false
            messages[idx].completedAt = Date()
            messages[idx].usage = usage
            messages[idx].errorMessage = errorMsg
            streamingMessageId = nil
            streamingBlocksByIndex = [:]
        } else if roleStr == "user", let lastIdx = messages.indices.last, messages[lastIdx].role == .user {
            messages[lastIdx].blocks = parsedBlocks
            messages[lastIdx].isStreaming = false
        }
    }

    private func handleToolStart(_ event: [String: JSONValue]) {
        guard let callId = event["toolCallId"]?.stringValue else { return }
        let toolName = event["toolName"]?.stringValue ?? "tool"
        let args = event["args"]
        updateToolCall(id: callId) { item in
            item.toolName = toolName
            if item.argsText.isEmpty {
                item.argsText = args?.prettyPrinted() ?? ""
            }
            if item.argsSummary.isEmpty {
                item.argsSummary = summarizeToolArgs(toolName: toolName, args: args)
            }
            item.isRunning = true
        }
    }

    private func handleToolUpdate(_ event: [String: JSONValue]) {
        guard let callId = event["toolCallId"]?.stringValue else { return }
        let partialText = extractToolResultText(event["partialResult"])
        updateToolCall(id: callId) { item in
            if !partialText.isEmpty {
                item.outputText = partialText
            }
        }
    }

    private func handleToolEnd(_ event: [String: JSONValue]) {
        guard let callId = event["toolCallId"]?.stringValue else { return }
        let resultText = extractToolResultText(event["result"])
        let isError = event["isError"]?.boolValue ?? false
        let durationMs = event["durationMs"]?.intValue
        updateToolCall(id: callId) { item in
            item.outputText = resultText
            item.isError = isError
            item.isRunning = false
            item.durationMs = durationMs
        }
    }

    private func updateToolCall(id: String, mutate: (inout ToolCallItem) -> Void) {
        for mIdx in messages.indices.reversed() {
            for bIdx in messages[mIdx].blocks.indices {
                if case .toolCall(var item) = messages[mIdx].blocks[bIdx], item.id == id {
                    mutate(&item)
                    messages[mIdx].blocks[bIdx] = .toolCall(item)
                    return
                }
            }
        }
    }

    private func handleExtensionUIRequest(_ event: [String: JSONValue]) {
        guard let id = event["id"]?.stringValue,
              let method = event["method"]?.stringValue else { return }

        let req = ExtensionUIRequest(
            id: id,
            method: method,
            title: event["title"]?.stringValue,
            message: event["message"]?.stringValue,
            options: event["options"]?.arrayValue?.compactMap { $0.stringValue },
            placeholder: event["placeholder"]?.stringValue,
            prefill: event["prefill"]?.stringValue,
            timeout: event["timeout"]?.intValue,
            notifyType: event["notifyType"]?.stringValue,
            statusKey: event["statusKey"]?.stringValue,
            statusText: event["statusText"]?.stringValue,
            widgetKey: event["widgetKey"]?.stringValue,
            widgetLines: event["widgetLines"]?.arrayValue?.compactMap { $0.stringValue },
            widgetPlacement: event["widgetPlacement"]?.stringValue,
            text: event["text"]?.stringValue
        )

        switch method {
        case "select", "confirm", "input", "editor":
            activeDialogRequest = req
        case "notify":
            addToast(req.message ?? "", level: req.notifyType ?? "info")
        case "setStatus":
            if let key = req.statusKey {
                if let text = req.statusText, !text.isEmpty {
                    statusEntries[key] = text
                } else {
                    statusEntries.removeValue(forKey: key)
                }
            }
        case "setWidget":
            if let key = req.widgetKey {
                let isBelow = (req.widgetPlacement == "belowEditor")
                if let lines = req.widgetLines, !lines.isEmpty {
                    if isBelow {
                        belowEditorWidgets[key] = lines
                    } else {
                        aboveEditorWidgets[key] = lines
                    }
                } else {
                    aboveEditorWidgets.removeValue(forKey: key)
                    belowEditorWidgets.removeValue(forKey: key)
                }
            }
        case "setTitle":
            windowTitle = req.title
        case "set_editor_text":
            if let text = req.text {
                composerText = text
            }
        default:
            break
        }
    }

    // MARK: - Parsing Helpers

    private func applyStateData(_ data: [String: JSONValue]) {
        if let m = data["model"] {
            state.model = parseModel(m)
        }
        state.thinkingLevel = data["thinkingLevel"]?.stringValue ?? state.thinkingLevel
        state.isStreaming = data["isStreaming"]?.boolValue ?? false
        state.isCompacting = data["isCompacting"]?.boolValue ?? false
        state.sessionFile = data["sessionFile"]?.stringValue
        if let sf = state.sessionFile { activeSessionFile = sf }
        state.sessionId = data["sessionId"]?.stringValue
        state.sessionName = data["sessionName"]?.stringValue
        state.autoCompactionEnabled = data["autoCompactionEnabled"]?.boolValue ?? true
        state.messageCount = data["messageCount"]?.intValue ?? 0
        state.pendingMessageCount = data["pendingMessageCount"]?.intValue ?? 0
    }

    private func parseModel(_ val: JSONValue) -> PiModelInfo? {
        guard let provider = val["provider"]?.stringValue,
              let id = val["id"]?.stringValue else { return nil }
        return PiModelInfo(
            provider: provider,
            id: id,
            name: val["name"]?.stringValue ?? id,
            reasoning: val["reasoning"]?.boolValue ?? false,
            contextWindow: val["contextWindow"]?.intValue
        )
    }

    private func parseUsage(_ val: JSONValue?) -> PiUsage? {
        guard let obj = val?.objectValue else { return nil }
        let cost = obj["cost"]?["total"]?.doubleValue ?? 0
        return PiUsage(
            input: obj["input"]?.intValue ?? 0,
            output: obj["output"]?.intValue ?? 0,
            cacheRead: obj["cacheRead"]?.intValue ?? 0,
            cacheWrite: obj["cacheWrite"]?.intValue ?? 0,
            totalTokens: obj["totalTokens"]?.intValue ?? 0,
            totalCost: cost
        )
    }

    private func reconstructMessages(from raw: [JSONValue]) -> [ChatMessage] {
        var result: [ChatMessage] = []

        for item in raw {
            guard let obj = item.objectValue,
                  let roleStr = obj["role"]?.stringValue else { continue }

            if roleStr == "system" { continue }

            if roleStr == "toolResult" {
                let callId = obj["toolCallId"]?.stringValue ?? ""
                let outputText = extractToolResultText(item)
                let isError = obj["isError"]?.boolValue ?? false
                // Attach to matching toolCall in the latest assistant message
                if !callId.isEmpty {
                    outer: for mIdx in result.indices.reversed() {
                        for bIdx in result[mIdx].blocks.indices {
                            if case .toolCall(var tc) = result[mIdx].blocks[bIdx], tc.id == callId {
                                tc.outputText = outputText
                                tc.isError = isError
                                tc.isRunning = false
                                result[mIdx].blocks[bIdx] = .toolCall(tc)
                                break outer
                            }
                        }
                    }
                }
                continue
            }

            let role: ChatRole = (roleStr == "user") ? .user : .assistant
            let blocks = parseBlocks(from: obj["content"])
            let tsMs = obj["timestamp"]?.doubleValue ?? 0
            let date = tsMs > 0 ? Date(timeIntervalSince1970: tsMs / 1000.0) : Date()

            result.append(ChatMessage(
                id: UUID().uuidString,
                role: role,
                blocks: blocks,
                timestamp: date,
                isStreaming: false,
                usage: parseUsage(obj["usage"]),
                errorMessage: obj["errorMessage"]?.stringValue
            ))
        }

        return result
    }

    private func parseBlocks(from content: JSONValue?) -> [ChatBlock] {
        guard let content else { return [] }
        if let str = content.stringValue {
            return str.isEmpty ? [] : [.text(id: UUID().uuidString, text: str)]
        }
        guard let arr = content.arrayValue else { return [] }
        var blocks: [ChatBlock] = []
        for item in arr {
            guard let type = item["type"]?.stringValue else { continue }
            switch type {
            case "text":
                if let text = item["text"]?.stringValue, !text.isEmpty {
                    blocks.append(.text(id: UUID().uuidString, text: text))
                }
            case "thinking":
                if let text = item["thinking"]?.stringValue, !text.isEmpty {
                    blocks.append(.thinking(id: UUID().uuidString, text: text, isStreaming: false))
                }
            case "toolCall":
                let callId = item["id"]?.stringValue ?? UUID().uuidString
                let name = item["name"]?.stringValue ?? "tool"
                let args = item["arguments"]
                let tc = ToolCallItem(
                    id: callId,
                    toolName: name,
                    argsText: args?.prettyPrinted() ?? "",
                    argsSummary: summarizeToolArgs(toolName: name, args: args),
                    isRunning: false
                )
                blocks.append(.toolCall(tc))
            case "image":
                if let b64 = item["data"]?.stringValue,
                   let data = Data(base64Encoded: b64) {
                    let mime = item["mimeType"]?.stringValue ?? "image/png"
                    blocks.append(.image(id: UUID().uuidString, data: data, mimeType: mime))
                }
            default:
                break
            }
        }
        return blocks
    }

    private func extractToolResultText(_ result: JSONValue?) -> String {
        guard let result else { return "" }
        if let content = result["content"]?.arrayValue {
            let texts = content.compactMap { block -> String? in
                if block["type"]?.stringValue == "text" {
                    return block["text"]?.stringValue
                }
                return nil
            }
            if !texts.isEmpty {
                return texts.joined(separator: "\n")
            }
        }
        if let text = result["text"]?.stringValue {
            return text
        }
        return ""
    }

    private func summarizeToolArgs(toolName: String, args: JSONValue?) -> String {
        guard let args else { return "" }
        switch toolName {
        case "bash":
            return args["command"]?.stringValue ?? ""
        case "read", "edit", "write":
            return args["path"]?.stringValue ?? ""
        default:
            if let path = args["path"]?.stringValue { return path }
            if let query = args["query"]?.stringValue { return query }
            if let cmd = args["command"]?.stringValue { return cmd }
            return ""
        }
    }

    /// Fast, non-blocking local JSONL parser for instant session switch preview before RPC sync finishes.
    nonisolated static func parseLocalSessionMessages(at path: String) -> [ChatMessage] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let rawText = String(data: data, encoding: .utf8) else {
            return []
        }

        var result: [ChatMessage] = []
        var toolOutputsById: [String: (String, Bool)] = [:]
        var rawMessages: [[String: Any]] = []

        for line in rawText.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  obj["type"] as? String == "message",
                  let msg = obj["message"] as? [String: Any] else {
                continue
            }
            rawMessages.append(msg)
            if msg["role"] as? String == "toolResult",
               let callId = msg["toolCallId"] as? String {
                let isErr = (msg["isError"] as? Bool) ?? false
                var textOut = ""
                if let content = msg["content"] as? [[String: Any]] {
                    textOut = content.compactMap { ($0["type"] as? String == "text") ? ($0["text"] as? String) : nil }.joined(separator: "\n")
                }
                toolOutputsById[callId] = (textOut, isErr)
            }
        }

        for msg in rawMessages {
            let roleStr = msg["role"] as? String ?? ""
            if roleStr == "system" || roleStr == "toolResult" { continue }
            let role: ChatRole = (roleStr == "user") ? .user : .assistant

            var blocks: [ChatBlock] = []
            if let str = msg["content"] as? String, !str.isEmpty {
                blocks.append(.text(id: UUID().uuidString, text: str))
            } else if let arr = msg["content"] as? [[String: Any]] {
                for item in arr {
                    switch item["type"] as? String ?? "" {
                    case "text":
                        if let t = item["text"] as? String, !t.isEmpty {
                            blocks.append(.text(id: UUID().uuidString, text: t))
                        }
                    case "thinking":
                        if let t = item["thinking"] as? String, !t.isEmpty {
                            blocks.append(.thinking(id: UUID().uuidString, text: t, isStreaming: false))
                        }
                    case "toolCall":
                        let callId = item["id"] as? String ?? UUID().uuidString
                        let name = item["name"] as? String ?? "tool"
                        let argsDict = item["arguments"] as? [String: Any]
                        let summary = (argsDict?["command"] as? String)
                            ?? (argsDict?["path"] as? String)
                            ?? (argsDict?["query"] as? String)
                            ?? ""
                        let argsText: String = {
                            guard let argsDict,
                                  let d = try? JSONSerialization.data(withJSONObject: argsDict, options: [.prettyPrinted, .sortedKeys]),
                                  let s = String(data: d, encoding: .utf8) else { return "" }
                            return s
                        }()
                        let output = toolOutputsById[callId]
                        let tc = ToolCallItem(
                            id: callId,
                            toolName: name,
                            argsText: argsText,
                            argsSummary: summary,
                            outputText: output?.0 ?? "",
                            isError: output?.1 ?? false,
                            isRunning: false
                        )
                        blocks.append(.toolCall(tc))
                    default:
                        break
                    }
                }
            }

            let ts: Date = {
                if let ms = msg["timestamp"] as? Double {
                    return Date(timeIntervalSince1970: ms / 1000.0)
                }
                return Date()
            }()

            result.append(ChatMessage(
                id: UUID().uuidString,
                role: role,
                blocks: blocks,
                timestamp: ts,
                completedAt: ts,
                isStreaming: false,
                usage: nil,
                errorMessage: msg["errorMessage"] as? String
            ))
        }

        return result
    }
}
