import Foundation

struct ConfiguredProviderCredential: Identifiable, Hashable, Sendable {
    var id: String { provider }
    let provider: String
    let authType: String // "api_key" or "oauth"
}

struct KnownProviderPreset: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let supportsOAuth: Bool
}

@MainActor
@Observable
final class AuthManager {
    static let shared = AuthManager()

    static let presets: [KnownProviderPreset] = [
        KnownProviderPreset(id: "deepseek", displayName: "DeepSeek", supportsOAuth: false),
        KnownProviderPreset(id: "anthropic", displayName: "Anthropic (Claude)", supportsOAuth: true),
        KnownProviderPreset(id: "openai", displayName: "OpenAI", supportsOAuth: false),
        KnownProviderPreset(id: "openai-codex", displayName: "OpenAI Codex (ChatGPT)", supportsOAuth: true),
        KnownProviderPreset(id: "google", displayName: "Google Gemini", supportsOAuth: true),
        KnownProviderPreset(id: "github-copilot", displayName: "GitHub Copilot", supportsOAuth: true),
        KnownProviderPreset(id: "openrouter", displayName: "OpenRouter", supportsOAuth: false),
        KnownProviderPreset(id: "xai", displayName: "xAI (Grok)", supportsOAuth: false),
        KnownProviderPreset(id: "groq", displayName: "Groq", supportsOAuth: false),
        KnownProviderPreset(id: "kimi", displayName: "Kimi For Coding", supportsOAuth: false),
        KnownProviderPreset(id: "minimax", displayName: "MiniMax", supportsOAuth: false),
        KnownProviderPreset(id: "qwen", displayName: "Qwen", supportsOAuth: false)
    ]

    var credentials: [ConfiguredProviderCredential] = []
    var isAuthenticating = false
    var authLog: String = ""

    private let fm = FileManager.default

    var authFileURL: URL {
        PiRuntimeManager.shared.agentDirectory.appendingPathComponent("auth.json")
    }

    var modelsFileURL: URL {
        PiRuntimeManager.shared.agentDirectory.appendingPathComponent("models.json")
    }

    func reload() {
        guard let data = try? Data(contentsOf: authFileURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            credentials = []
            return
        }
        credentials = dict.keys.sorted().compactMap { key in
            guard let entry = dict[key] as? [String: Any] else { return nil }
            let type = entry["type"] as? String ?? "api_key"
            return ConfiguredProviderCredential(provider: key, authType: type)
        }
    }

    func saveAPIKey(provider: String, apiKey: String) throws {
        let cleanProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanProvider.isEmpty, !cleanKey.isEmpty else {
            throw NSError(domain: "Tau.Auth", code: 1, userInfo: [NSLocalizedDescriptionKey: "Provider 和 API Key 不能为空"])
        }

        try fm.createDirectory(at: PiRuntimeManager.shared.agentDirectory, withIntermediateDirectories: true)

        var dict: [String: Any] = [:]
        if let data = try? Data(contentsOf: authFileURL),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            dict = existing
        }

        dict[cleanProvider] = [
            "type": "api_key",
            "key": cleanKey
        ]

        let out = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: authFileURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: authFileURL.path)
        reload()
    }

    func logout(provider: String) async -> (success: Bool, message: String) {
        let res = await runAuthCommand(args: ["auth", "logout", provider])
        reload()
        return res
    }

    func loginWithOAuth(provider: String) async -> (success: Bool, message: String) {
        isAuthenticating = true
        authLog = "正在启动 \(provider) 浏览器授权...\n"
        defer { isAuthenticating = false }
        let res = await runAuthCommand(args: ["auth", "login", provider])
        reload()
        return res
    }

    /// Optional helper: copies auth.json and models.json/models-store.json from ~/.pi/agent
    /// without touching sessions.
    func importCredentialsFromLocalPiCLI() throws -> Int {
        let localAgent = fm.homeDirectoryForCurrentUser.appendingPathComponent(".pi/agent", isDirectory: true)
        try fm.createDirectory(at: PiRuntimeManager.shared.agentDirectory, withIntermediateDirectories: true)
        var copied = 0
        for filename in ["auth.json", "models.json", "models-store.json"] {
            let src = localAgent.appendingPathComponent(filename)
            let dst = PiRuntimeManager.shared.agentDirectory.appendingPathComponent(filename)
            if fm.fileExists(atPath: src.path) {
                if fm.fileExists(atPath: dst.path) {
                    try fm.removeItem(at: dst)
                }
                try fm.copyItem(at: src, to: dst)
                copied += 1
            }
        }
        reload()
        return copied
    }

    private func runAuthCommand(args: [String]) async -> (success: Bool, message: String) {
        do {
            let exe = try PiRuntimeManager.shared.ensureRuntimeExecutable()
            let agentDirPath = PiRuntimeManager.shared.agentDirectory.path
            let result = try await Task.detached(priority: .userInitiated) {
                let proc = Process()
                proc.executableURL = exe
                proc.arguments = args
                var env = ProcessInfo.processInfo.environment
                env["PI_CODING_AGENT_DIR"] = agentDirPath
                proc.environment = env

                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                try proc.run()
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let out = String(data: data, encoding: .utf8) ?? ""
                return (proc.terminationStatus == 0, out)
            }.value

            authLog += result.1
            return result
        } catch {
            authLog += "错误: \(error.localizedDescription)\n"
            return (false, error.localizedDescription)
        }
    }
}
