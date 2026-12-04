import Foundation

/// Manages the self-contained Pi runtime binary inside Application Support
/// (bootstrapped from the app bundle's Resources/pi, and updatable in-place).
@MainActor
final class PiRuntimeManager {
    static let shared = PiRuntimeManager()

    let appSupportDirectory: URL
    let runtimeDirectory: URL
    let agentDirectory: URL
    let defaultWorkspaceDirectory: URL
    private var hasSyncedBundledExtensions = false

    private init() {
        let fm = FileManager.default
        let baseSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        self.appSupportDirectory = baseSupport.appendingPathComponent("Tau", isDirectory: true)
        self.runtimeDirectory = appSupportDirectory.appendingPathComponent("pi-runtime", isDirectory: true)
        // Isolated Tau agent directory (does not share sessions/state with local ~/.pi/agent CLI)
        self.agentDirectory = appSupportDirectory.appendingPathComponent("agent", isDirectory: true)
        // Safe app-owned default workspace (avoids triggering ~/Documents or ~/Desktop TCC prompts on launch)
        self.defaultWorkspaceDirectory = appSupportDirectory.appendingPathComponent("workspace", isDirectory: true)
    }

    var managedPiExecutable: URL {
        runtimeDirectory.appendingPathComponent("pi")
    }

    var bundledPiDirectory: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("pi", isDirectory: true)
    }

    var bundledExtensionsDirectory: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("extensions", isDirectory: true)
    }

    /// Installs or updates bundled built-in extensions (e.g. deepseek-balance) into `agentDirectory/extensions/`.
    private func syncBundledExtensions() {
        guard !hasSyncedBundledExtensions else { return }
        hasSyncedBundledExtensions = true
        guard let srcRoot = bundledExtensionsDirectory else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: srcRoot.path),
              let items = try? fm.contentsOfDirectory(at: srcRoot, includingPropertiesForKeys: nil) else {
            return
        }
        let dstRoot = agentDirectory.appendingPathComponent("extensions", isDirectory: true)
        try? fm.createDirectory(at: dstRoot, withIntermediateDirectories: true)

        for srcItem in items {
            let dstItem = dstRoot.appendingPathComponent(srcItem.lastPathComponent, isDirectory: true)
            try? fm.removeItem(at: dstItem)
            try? fm.copyItem(at: srcItem, to: dstItem)
        }
    }

    /// Ensures a runnable `pi` executable is available and returns its path.
    func ensureRuntimeExecutable() throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: agentDirectory, withIntermediateDirectories: true)
        syncBundledExtensions()

        if let bundledDir = bundledPiDirectory,
           fm.isExecutableFile(atPath: bundledDir.appendingPathComponent("pi").path) {
            let bundledVersion = readVersion(in: bundledDir)
            let installedVersion = readVersion(in: runtimeDirectory)

            let needsInstall = !fm.isExecutableFile(atPath: managedPiExecutable.path)
            let bundledIsNewer = isVersion(bundledVersion, newerThan: installedVersion)

            if needsInstall || bundledIsNewer {
                try installDirectory(from: bundledDir, to: runtimeDirectory)
            }
        }

        if fm.isExecutableFile(atPath: managedPiExecutable.path) {
            return managedPiExecutable
        }

        // Development fallback when running via `swift run` without an .app bundle
        let devCandidates = [
            fm.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/pi").path,
            "/opt/homebrew/bin/pi",
            "/usr/local/bin/pi"
        ]
        for candidate in devCandidates where fm.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }

        throw NSError(
            domain: "Tau.PiRuntime",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "未找到可用的 Pi 运行时。请重新打包 Tau.app 或在设置中更新 Pi。"]
        )
    }

    func currentVersion() -> String {
        if let v = readVersion(in: runtimeDirectory), !v.isEmpty {
            return v
        }
        if let bundledDir = bundledPiDirectory, let v = readVersion(in: bundledDir), !v.isEmpty {
            return v
        }
        if let exe = try? ensureRuntimeExecutable() {
            return queryBinaryVersion(exe) ?? "unknown"
        }
        return "unknown"
    }

    /// Atomically replaces `runtimeDirectory` with an extracted Pi release directory.
    func installDirectory(from sourceDir: URL, to targetDir: URL) throws {
        let fm = FileManager.default
        let stagingDir = appSupportDirectory.appendingPathComponent("pi-runtime-staging-\(UUID().uuidString)", isDirectory: true)
        let backupDir = appSupportDirectory.appendingPathComponent("pi-runtime-backup-\(UUID().uuidString)", isDirectory: true)

        defer {
            try? fm.removeItem(at: stagingDir)
            try? fm.removeItem(at: backupDir)
        }

        try fm.copyItem(at: sourceDir, to: stagingDir)

        // Ensure executable bit on `pi`
        let stagedPi = stagingDir.appendingPathComponent("pi")
        if fm.fileExists(atPath: stagedPi.path) {
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stagedPi.path)
        }

        if fm.fileExists(atPath: targetDir.path) {
            try fm.moveItem(at: targetDir, to: backupDir)
        }
        do {
            try fm.moveItem(at: stagingDir, to: targetDir)
        } catch {
            if fm.fileExists(atPath: backupDir.path), !fm.fileExists(atPath: targetDir.path) {
                try? fm.moveItem(at: backupDir, to: targetDir)
            }
            throw error
        }
    }

    private func readVersion(in dir: URL) -> String? {
        let pkg = dir.appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: pkg),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = json["version"] as? String else {
            return nil
        }
        return version.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func queryBinaryVersion(_ executable: URL) -> String? {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return out?.isEmpty == false ? out : nil
        } catch {
            return nil
        }
    }

    func isVersion(_ lhs: String?, newerThan rhs: String?) -> Bool {
        guard let lhs else { return false }
        guard let rhs else { return true }
        let lParts = lhs.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: ".").compactMap { Int($0.prefix(while: \.isNumber)) }
        let rParts = rhs.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: ".").compactMap { Int($0.prefix(while: \.isNumber)) }
        let count = max(lParts.count, rParts.count)
        for i in 0..<count {
            let l = i < lParts.count ? lParts[i] : 0
            let r = i < rParts.count ? rParts[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
