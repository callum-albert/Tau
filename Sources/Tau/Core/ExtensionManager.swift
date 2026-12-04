import Foundation

struct DiscoveredSkill: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let description: String
    let path: String
    let sourceLabel: String
}

struct DiscoveredExtension: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let sourceLabel: String
}

struct PiSettingsSnapshot {
    var raw: [String: Any]

    var defaultProvider: String {
        get { raw["defaultProvider"] as? String ?? "" }
        set { raw["defaultProvider"] = newValue.isEmpty ? nil : newValue }
    }

    var defaultModel: String {
        get { raw["defaultModel"] as? String ?? "" }
        set { raw["defaultModel"] = newValue.isEmpty ? nil : newValue }
    }

    var defaultThinkingLevel: String {
        get { raw["defaultThinkingLevel"] as? String ?? "medium" }
        set { raw["defaultThinkingLevel"] = newValue }
    }

    var defaultProjectTrust: String {
        get { raw["defaultProjectTrust"] as? String ?? "ask" }
        set { raw["defaultProjectTrust"] = newValue }
    }

    var hideThinkingBlock: Bool {
        get { raw["hideThinkingBlock"] as? Bool ?? false }
        set { raw["hideThinkingBlock"] = newValue }
    }

    var compactionEnabled: Bool {
        get { (raw["compaction"] as? [String: Any])?["enabled"] as? Bool ?? true }
        set {
            var comp = raw["compaction"] as? [String: Any] ?? [:]
            comp["enabled"] = newValue
            raw["compaction"] = comp
        }
    }

    var retryEnabled: Bool {
        get { (raw["retry"] as? [String: Any])?["enabled"] as? Bool ?? true }
        set {
            var retry = raw["retry"] as? [String: Any] ?? [:]
            retry["enabled"] = newValue
            raw["retry"] = retry
        }
    }

    var packages: [String] {
        get {
            guard let arr = raw["packages"] as? [Any] else { return [] }
            return arr.compactMap { item in
                if let s = item as? String { return s }
                if let d = item as? [String: Any], let src = d["source"] as? String { return src }
                return nil
            }
        }
    }

    var extensionPaths: [String] {
        get { raw["extensions"] as? [String] ?? [] }
        set { raw["extensions"] = newValue }
    }

    var skillPaths: [String] {
        get { raw["skills"] as? [String] ?? [] }
        set { raw["skills"] = newValue }
    }
}

@MainActor
@Observable
final class ExtensionManager {
    static let shared = ExtensionManager()

    var packages: [String] = []
    var extensionPaths: [String] = []
    var skillPaths: [String] = []
    var discoveredExtensions: [DiscoveredExtension] = []
    var discoveredSkills: [DiscoveredSkill] = []
    var isInstalling = false
    var installLog: String = ""

    private let fm = FileManager.default

    var settingsURL: URL {
        PiRuntimeManager.shared.agentDirectory.appendingPathComponent("settings.json")
    }

    var extensionsDirURL: URL {
        PiRuntimeManager.shared.agentDirectory.appendingPathComponent("extensions", isDirectory: true)
    }

    var skillsDirURL: URL {
        PiRuntimeManager.shared.agentDirectory.appendingPathComponent("skills", isDirectory: true)
    }

    var agentsSkillsDirURL: URL {
        fm.homeDirectoryForCurrentUser.appendingPathComponent(".agents/skills", isDirectory: true)
    }

    func loadSettings() -> PiSettingsSnapshot {
        guard let data = try? Data(contentsOf: settingsURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return PiSettingsSnapshot(raw: [:])
        }
        return PiSettingsSnapshot(raw: dict)
    }

    func saveSettings(_ snapshot: PiSettingsSnapshot) throws {
        try fm.createDirectory(at: PiRuntimeManager.shared.agentDirectory, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: snapshot.raw, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: settingsURL, options: .atomic)
    }

    func reloadAll(workspacePath: String) {
        let snap = loadSettings()
        packages = snap.packages
        extensionPaths = snap.extensionPaths
        skillPaths = snap.skillPaths

        var exts: [DiscoveredExtension] = []
        scanExtensions(in: extensionsDirURL, label: "全局 (Tau)", into: &exts)
        let projectExtDir = URL(fileURLWithPath: workspacePath).appendingPathComponent(".pi/extensions", isDirectory: true)
        scanExtensions(in: projectExtDir, label: "工作区 (.pi/extensions)", into: &exts)
        for p in extensionPaths {
            let url = URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
            exts.append(DiscoveredExtension(name: url.lastPathComponent, path: url.path, sourceLabel: "settings.json"))
        }
        discoveredExtensions = exts

        var skills: [DiscoveredSkill] = []
        scanSkills(in: skillsDirURL, label: "Tau Skills", into: &skills)
        let projectSkillsDir = URL(fileURLWithPath: workspacePath).appendingPathComponent(".pi/skills", isDirectory: true)
        scanSkills(in: projectSkillsDir, label: "工作区 (.pi/skills)", into: &skills)
        discoveredSkills = skills
    }

    func addCustomExtensionPath(_ path: String) throws {
        var snap = loadSettings()
        var list = snap.extensionPaths
        if !list.contains(path) {
            list.append(path)
            snap.extensionPaths = list
            try saveSettings(snap)
        }
    }

    func removeCustomExtensionPath(_ path: String) throws {
        var snap = loadSettings()
        var list = snap.extensionPaths
        list.removeAll { $0 == path }
        snap.extensionPaths = list
        try saveSettings(snap)
    }

    func addCustomSkillPath(_ path: String) throws {
        var snap = loadSettings()
        var list = snap.skillPaths
        if !list.contains(path) {
            list.append(path)
            snap.skillPaths = list
            try saveSettings(snap)
        }
    }

    func removeCustomSkillPath(_ path: String) throws {
        var snap = loadSettings()
        var list = snap.skillPaths
        list.removeAll { $0 == path }
        snap.skillPaths = list
        try saveSettings(snap)
    }

    func createStarterSkill(name: String, description: String) throws -> URL {
        let slug = name.lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let safeName = slug.isEmpty ? "custom-skill" : slug
        let dir = skillsDirURL.appendingPathComponent(safeName, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let skillFile = dir.appendingPathComponent("SKILL.md")
        let content = """
        ---
        name: \(safeName)
        description: \(description.isEmpty ? "自定义 Pi 技能" : description)
        ---

        # \(name)

        在这里编写给 Pi 的操作指南和工作流步骤。
        """
        try content.write(to: skillFile, atomically: true, encoding: .utf8)
        return skillFile
    }

    func createStarterExtension(name: String) throws -> URL {
        try fm.createDirectory(at: extensionsDirURL, withIntermediateDirectories: true)
        let slug = name.lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let safeName = slug.isEmpty ? "custom-extension" : slug
        let fileURL = extensionsDirURL.appendingPathComponent("\(safeName).ts")
        let content = """
        import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

        export default function (pi: ExtensionAPI) {
          pi.registerCommand("\(safeName)", {
            description: "Run \(safeName) command",
            handler: async (_args, ctx) => {
              ctx.ui.notify("Hello from \(safeName)!", "info");
            },
          });
        }
        """
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    func runPiPackageCommand(args: [String]) async -> (success: Bool, output: String) {
        isInstalling = true
        installLog = "正在执行: pi \(args.joined(separator: " "))...\n"
        defer { isInstalling = false }

        do {
            let exe = try PiRuntimeManager.shared.ensureRuntimeExecutable()
            let agentDirPath = PiRuntimeManager.shared.agentDirectory.path
            let output = try await Task.detached(priority: .userInitiated) {
                let proc = Process()
                proc.executableURL = exe
                proc.arguments = args
                var env = ProcessInfo.processInfo.environment
                let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
                let currentPath = env["PATH"] ?? ""
                env["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
                env["PI_CODING_AGENT_DIR"] = agentDirPath
                proc.environment = env

                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                try proc.run()
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let str = String(data: data, encoding: .utf8) ?? ""
                return (proc.terminationStatus == 0, str)
            }.value

            installLog += output.1
            return output
        } catch {
            installLog += "错误: \(error.localizedDescription)\n"
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Scanners

    private func scanExtensions(in dir: URL, label: String, into out: inout [DiscoveredExtension]) {
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return
        }
        for url in items {
            let ext = url.pathExtension.lowercased()
            if ext == "ts" || ext == "js" || ext == "mjs" {
                out.append(DiscoveredExtension(name: url.lastPathComponent, path: url.path, sourceLabel: label))
            } else {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    let indexTs = url.appendingPathComponent("index.ts")
                    let indexJs = url.appendingPathComponent("index.js")
                    if fm.fileExists(atPath: indexTs.path) || fm.fileExists(atPath: indexJs.path) {
                        out.append(DiscoveredExtension(name: url.lastPathComponent, path: url.path, sourceLabel: label))
                    }
                }
            }
        }
    }

    private func scanSkills(in dir: URL, label: String, into out: inout [DiscoveredSkill]) {
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return
        }
        for url in items {
            let skillFile = url.appendingPathComponent("SKILL.md")
            guard fm.fileExists(atPath: skillFile.path),
                  let content = try? String(contentsOf: skillFile, encoding: .utf8) else {
                continue
            }
            let meta = parseSkillFrontmatter(content)
            out.append(DiscoveredSkill(
                name: meta.name ?? url.lastPathComponent,
                description: meta.description ?? "",
                path: skillFile.path,
                sourceLabel: label
            ))
        }
    }

    private func parseSkillFrontmatter(_ text: String) -> (name: String?, description: String?) {
        let lines = text.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return (nil, nil) }
        var name: String?
        var desc: String?
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" { break }
            if trimmed.hasPrefix("name:") {
                name = trimmed.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if trimmed.hasPrefix("description:") {
                desc = trimmed.dropFirst(12).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return (name, desc)
    }
}
