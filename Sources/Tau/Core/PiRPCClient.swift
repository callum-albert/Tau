import Foundation

enum PiRPCError: LocalizedError, Sendable {
    case processNotRunning
    case commandFailed(String)
    case invalidResponse
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .processNotRunning:
            return "Pi 进程未运行"
        case .commandFailed(let message):
            return message
        case .invalidResponse:
            return "Pi 返回了无效的响应"
        case .launchFailed(let message):
            return "启动 Pi 失败: \(message)"
        }
    }
}

/// Low-level JSONL subprocess client for `pi --mode rpc`.
/// Strictly splits stdout on LF (0x0A) only, never Unicode line separators.
final class PiRPCClient: @unchecked Sendable {
    private let ioQueue = DispatchQueue(label: "com.tau.pi.rpc.io", qos: .userInitiated)
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutBuffer = Data()
    private var requestCounter: Int = 0
    private var pendingResponses: [String: CheckedContinuation<[String: JSONValue], Error>] = [:]

    var onEvent: (@Sendable ([String: JSONValue]) -> Void)?
    var onStderr: (@Sendable (String) -> Void)?
    var onExit: (@Sendable (Int32) -> Void)?

    var isRunning: Bool {
        ioQueue.sync { process?.isRunning ?? false }
    }

    func start(
        executable: URL,
        workingDirectory: URL,
        agentDirectory: URL,
        ephemeral: Bool = false,
        sessionPath: String? = nil,
        extraArgs: [String] = []
    ) throws {
        stop()

        let proc = Process()
        proc.executableURL = executable
        proc.currentDirectoryURL = workingDirectory

        var args = ["--mode", "rpc", "--agent-dir", agentDirectory.path]
        if ephemeral {
            args.append("--no-session")
        } else if let sessionPath, !sessionPath.isEmpty {
            args.append(contentsOf: ["--session", sessionPath])
        }
        args.append(contentsOf: extraArgs)
        proc.arguments = args

        // Inherit user's environment + ensure standard Homebrew / local paths for tools like bash/git/gh
        var env = ProcessInfo.processInfo.environment
        let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let currentPath = env["PATH"] ?? ""
        let merged = (extraPaths + currentPath.split(separator: ":").map(String.init))
            .reduce(into: [String]()) { acc, item in
                if !item.isEmpty && !acc.contains(item) { acc.append(item) }
            }
        env["PATH"] = merged.joined(separator: ":")
        env["TERM"] = "dumb"
        env["PI_CODING_AGENT_DIR"] = agentDirectory.path
        proc.environment = env

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()

        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let client = self else { return }
            client.ioQueue.async {
                client.consumeStdoutChunk(chunk)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let text = String(data: chunk, encoding: .utf8), !text.isEmpty {
                self?.onStderr?(text)
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            guard let client = self else { return }
            let status = terminated.terminationStatus
            let pid = terminated.processIdentifier
            client.ioQueue.async {
                client.handleTermination(pid: pid, status: status)
            }
        }

        do {
            try proc.run()
        } catch {
            throw PiRPCError.launchFailed(error.localizedDescription)
        }

        ioQueue.sync {
            self.process = proc
            self.stdinHandle = stdinPipe.fileHandleForWriting
            self.stdoutBuffer.removeAll(keepingCapacity: false)
        }
    }

    func stop() {
        let proc: Process? = ioQueue.sync {
            let p = self.process
            p?.terminationHandler = nil
            self.stdinHandle?.closeFile()
            self.stdinHandle = nil
            self.process = nil
            let continuations = self.pendingResponses.values
            self.pendingResponses.removeAll()
            for cont in continuations {
                cont.resume(throwing: PiRPCError.processNotRunning)
            }
            return p
        }

        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    // MARK: - Commands

    @discardableResult
    func sendCommand(_ type: String, payload: [String: Any] = [:]) async throws -> [String: JSONValue] {
        var rawDict = payload
        rawDict["type"] = type
        let jsonValue = JSONValue(any: rawDict) ?? .object(["type": .string(type)])

        return try await withCheckedThrowingContinuation { continuation in
            ioQueue.async {
                guard let proc = self.process, proc.isRunning, let stdin = self.stdinHandle else {
                    continuation.resume(throwing: PiRPCError.processNotRunning)
                    return
                }
                self.requestCounter += 1
                let reqId = "req-\(self.requestCounter)"

                var dictObj = jsonValue.objectValue ?? [:]
                dictObj["id"] = .string(reqId)
                let foundationObj = JSONValue.object(dictObj).toFoundation() ?? [:]

                do {
                    var data = try JSONSerialization.data(withJSONObject: foundationObj, options: [])
                    data.append(0x0A) // LF
                    self.pendingResponses[reqId] = continuation
                    try stdin.write(contentsOf: data)
                } catch {
                    self.pendingResponses.removeValue(forKey: reqId)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func sendExtensionUIResponse(id: String, value: String? = nil, confirmed: Bool? = nil, cancelled: Bool = false) {
        ioQueue.async {
            guard let proc = self.process, proc.isRunning, let stdin = self.stdinHandle else { return }
            var body: [String: Any] = [
                "type": "extension_ui_response",
                "id": id
            ]
            if cancelled {
                body["cancelled"] = true
            } else if let confirmed {
                body["confirmed"] = confirmed
            } else if let value {
                body["value"] = value
            }
            if var data = try? JSONSerialization.data(withJSONObject: body, options: []) {
                data.append(0x0A)
                try? stdin.write(contentsOf: data)
            }
        }
    }

    // MARK: - Framing & Parsing (ioQueue)

    private func consumeStdoutChunk(_ chunk: Data) {
        stdoutBuffer.append(chunk)
        while let lfIndex = stdoutBuffer.firstIndex(of: 0x0A) {
            var lineData = stdoutBuffer.subdata(in: stdoutBuffer.startIndex..<lfIndex)
            stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...lfIndex)
            if lineData.last == 0x0D {
                lineData.removeLast()
            }
            guard !lineData.isEmpty else { continue }
            processLineData(lineData)
        }
    }

    private func processLineData(_ data: Data) {
        guard let rawObj = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = rawObj as? [String: Any] else {
            return
        }
        var parsed: [String: JSONValue] = [:]
        for (k, v) in dict {
            parsed[k] = JSONValue(any: v) ?? .null
        }

        if parsed["type"]?.stringValue == "response",
           let reqId = parsed["id"]?.stringValue,
           let continuation = pendingResponses.removeValue(forKey: reqId) {
            let success = parsed["success"]?.boolValue ?? false
            if success {
                continuation.resume(returning: parsed)
            } else {
                let errMsg = parsed["error"]?.stringValue ?? "命令执行失败"
                continuation.resume(throwing: PiRPCError.commandFailed(errMsg))
            }
            return
        }

        onEvent?(parsed)
    }

    private func handleTermination(pid: Int32, status: Int32) {
        // Ignore stale termination callbacks from a previously replaced process
        guard let current = process, current.processIdentifier == pid else {
            return
        }
        let continuations = pendingResponses.values
        pendingResponses.removeAll()
        for cont in continuations {
            cont.resume(throwing: PiRPCError.processNotRunning)
        }
        process = nil
        stdinHandle = nil
        onExit?(status)
    }
}
