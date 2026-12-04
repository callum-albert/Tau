import Foundation
import CryptoKit
import AppKit

struct GitHubReleaseInfo: Sendable {
    let tagName: String
    let version: String
    let name: String
    let body: String
    let htmlURL: URL
    let assets: [Asset]

    struct Asset: Sendable {
        let name: String
        let downloadURL: URL
        let size: Int
    }
}

enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(current: String)
    case available(latest: String, notes: String)
    case downloading(progressText: String)
    case readyToRestart(version: String)
    case error(String)
}

@MainActor
@Observable
final class UpdaterService {
    static let shared = UpdaterService()

    var piState: UpdateCheckState = .idle
    var tauState: UpdateCheckState = .idle

    private var latestPiRelease: GitHubReleaseInfo?
    private var latestTauRelease: GitHubReleaseInfo?

    var currentTauVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    // MARK: - 1. Pi Core Updater (earendil-works/pi)

    func checkPiUpdate() async {
        piState = .checking
        let current = PiRuntimeManager.shared.currentVersion()
        do {
            let release = try await fetchLatestRelease(owner: "earendil-works", repo: "pi")
            latestPiRelease = release
            if PiRuntimeManager.shared.isVersion(release.version, newerThan: current) {
                piState = .available(latest: release.version, notes: release.body)
            } else {
                piState = .upToDate(current: current)
            }
        } catch {
            piState = .error("检查 Pi 更新失败: \(error.localizedDescription)")
        }
    }

    func downloadAndInstallPiUpdate() async {
        guard let release = latestPiRelease else { return }

        #if arch(arm64)
        let targetAssetName = "pi-darwin-arm64.tar.gz"
        #else
        let targetAssetName = "pi-darwin-x64.tar.gz"
        #endif

        guard let asset = release.assets.first(where: { $0.name == targetAssetName }) else {
            piState = .error("未在 Release 中找到 \(targetAssetName)")
            return
        }

        piState = .downloading(progressText: "正在下载 \(targetAssetName)...")

        do {
            let fm = FileManager.default
            let tmpDir = fm.temporaryDirectory.appendingPathComponent("tau-pi-update-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tmpDir) }

            let (archiveURL, _) = try await URLSession.shared.download(from: asset.downloadURL)
            let localArchive = tmpDir.appendingPathComponent(targetAssetName)
            try fm.moveItem(at: archiveURL, to: localArchive)

            // Verify SHA256SUMS if available
            if let sumsAsset = release.assets.first(where: { $0.name == "SHA256SUMS" }) {
                piState = .downloading(progressText: "正在校验 SHA-256...")
                let (sumsData, _) = try await URLSession.shared.data(from: sumsAsset.downloadURL)
                if let sumsText = String(data: sumsData, encoding: .utf8),
                   let expectedHash = parseSHA256(for: targetAssetName, in: sumsText) {
                    let fileData = try Data(contentsOf: localArchive)
                    let actualHash = SHA256.hash(data: fileData).map { String(format: "%02x", $0) }.joined()
                    if actualHash.lowercased() != expectedHash.lowercased() {
                        throw NSError(domain: "Tau.Updater", code: 2, userInfo: [NSLocalizedDescriptionKey: "SHA-256 校验不匹配"])
                    }
                }
            }

            piState = .downloading(progressText: "正在解压并替换 Pi 运行时...")
            let extractDir = tmpDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            try await runProcess("/usr/bin/tar", args: ["-xzf", localArchive.path, "-C", extractDir.path])

            let piDir = extractDir.appendingPathComponent("pi", isDirectory: true)
            guard fm.fileExists(atPath: piDir.appendingPathComponent("pi").path) else {
                throw NSError(domain: "Tau.Updater", code: 3, userInfo: [NSLocalizedDescriptionKey: "解压后的目录结构无效"])
            }

            try PiRuntimeManager.shared.installDirectory(from: piDir, to: PiRuntimeManager.shared.runtimeDirectory)
            piState = .readyToRestart(version: release.version)
        } catch {
            piState = .error("更新 Pi 失败: \(error.localizedDescription)")
        }
    }

    // MARK: - 2. Tau Self-Updater (callum-albert/Tau)

    func checkTauUpdate() async {
        tauState = .checking
        let current = currentTauVersion
        do {
            let release = try await fetchLatestRelease(owner: "callum-albert", repo: "Tau")
            latestTauRelease = release
            if PiRuntimeManager.shared.isVersion(release.version, newerThan: current) {
                tauState = .available(latest: release.version, notes: release.body)
            } else {
                tauState = .upToDate(current: current)
            }
        } catch {
            tauState = .error("检查 Tau 更新失败: \(error.localizedDescription)")
        }
    }

    func downloadAndInstallTauUpdate() async {
        guard let release = latestTauRelease else { return }
        guard let asset = release.assets.first(where: { $0.name.hasSuffix(".dmg") })
                ?? release.assets.first(where: { $0.name.hasSuffix(".zip") && $0.name.localizedCaseInsensitiveContains("Tau") })
                ?? release.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
            tauState = .error("未在 Release 中找到 .dmg 或 .zip 安装包")
            return
        }

        tauState = .downloading(progressText: "正在下载 \(asset.name)...")

        do {
            let fm = FileManager.default
            let stagingRoot = PiRuntimeManager.shared.appSupportDirectory.appendingPathComponent("tau-update", isDirectory: true)
            try? fm.removeItem(at: stagingRoot)
            try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)

            let (downloadedURL, _) = try await URLSession.shared.download(from: asset.downloadURL)
            let localArchive = stagingRoot.appendingPathComponent(asset.name)
            try fm.moveItem(at: downloadedURL, to: localArchive)

            tauState = .downloading(progressText: "正在解压新版本...")
            let extractDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            if asset.name.hasSuffix(".dmg") {
                let mountPoint = stagingRoot.appendingPathComponent("dmg-mount", isDirectory: true)
                try fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)
                try await runProcess("/usr/bin/hdiutil", args: ["attach", localArchive.path, "-mountpoint", mountPoint.path, "-nobrowse", "-quiet"])
                let mountedApp = mountPoint.appendingPathComponent("Tau.app")
                let stagedApp = extractDir.appendingPathComponent("Tau.app")
                if fm.fileExists(atPath: mountedApp.path) {
                    try fm.copyItem(at: mountedApp, to: stagedApp)
                }
                _ = try? await runProcess("/usr/bin/hdiutil", args: ["detach", mountPoint.path, "-quiet"])
            } else {
                try await runProcess("/usr/bin/ditto", args: ["-xk", localArchive.path, extractDir.path])
            }

            guard let newAppURL = findAppBundle(in: extractDir) else {
                throw NSError(domain: "Tau.Updater", code: 4, userInfo: [NSLocalizedDescriptionKey: "安装包中未找到 Tau.app"])
            }

            let currentBundleURL = Bundle.main.bundleURL
            guard currentBundleURL.pathExtension == "app" else {
                NSWorkspace.shared.activateFileViewerSelecting([newAppURL])
                tauState = .readyToRestart(version: release.version)
                return
            }

            tauState = .readyToRestart(version: release.version)
            stagedTauAppURL = newAppURL
        } catch {
            tauState = .error("更新 Tau 失败: \(error.localizedDescription)")
        }
    }

    private var stagedTauAppURL: URL?

    func relaunchTauWithStagedUpdate() {
        guard let newAppURL = stagedTauAppURL else {
            NSApp.terminate(nil)
            return
        }
        let currentBundleURL = Bundle.main.bundleURL
        guard currentBundleURL.pathExtension == "app" else {
            NSWorkspace.shared.open(newAppURL)
            NSApp.terminate(nil)
            return
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf "\(currentBundleURL.path)"
        mv "\(newAppURL.path)" "\(currentBundleURL.path)"
        open -n "\(currentBundleURL.path)"
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script]
        try? proc.run()
        NSApp.terminate(nil)
    }

    // MARK: - Networking & Helpers

    private func fetchLatestRelease(owner: String, repo: String) async throws -> GitHubReleaseInfo {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Tau-macOS/\(currentTauVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let msg = http.statusCode == 404 ? "仓库暂无已发布的 Release" : "GitHub API 返回 HTTP \(http.statusCode)"
            throw NSError(domain: "Tau.GitHub", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String else {
            throw NSError(domain: "Tau.GitHub", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法解析 Release 数据"])
        }

        let version = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let name = json["name"] as? String ?? tagName
        let body = json["body"] as? String ?? ""
        let htmlStr = json["html_url"] as? String ?? "https://github.com/\(owner)/\(repo)/releases"
        let rawAssets = json["assets"] as? [[String: Any]] ?? []
        let assets: [GitHubReleaseInfo.Asset] = rawAssets.compactMap { item in
            guard let aName = item["name"] as? String,
                  let dlStr = item["browser_download_url"] as? String,
                  let dlURL = URL(string: dlStr) else { return nil }
            let size = item["size"] as? Int ?? 0
            return GitHubReleaseInfo.Asset(name: aName, downloadURL: dlURL, size: size)
        }

        return GitHubReleaseInfo(
            tagName: tagName,
            version: version,
            name: name,
            body: body,
            htmlURL: URL(string: htmlStr)!,
            assets: assets
        )
    }

    private func parseSHA256(for filename: String, in sumsText: String) -> String? {
        for line in sumsText.components(separatedBy: .newlines) {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 2 && parts[1].hasSuffix(filename) {
                return String(parts[0])
            }
        }
        return nil
    }

    private func findAppBundle(in dir: URL) -> URL? {
        if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "app" {
                return item
            }
        }
        return nil
    }

    private func runProcess(_ path: String, args: [String]) async throws {
        try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            let errPipe = Pipe()
            proc.standardError = errPipe
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let errStr = String(data: errData, encoding: .utf8) ?? "命令执行失败"
                throw NSError(domain: "Tau.Process", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errStr])
            }
        }.value
    }
}
