import Foundation

/// Scans Pi's session directory (~/.pi/agent/sessions) and manages workspace groupings.
@MainActor
final class SessionStore {
    private let fm = FileManager.default
    private let savedWorkspacesKey = "tau.savedWorkspaces"

    var sessionsRoot: URL {
        PiRuntimeManager.shared.agentDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    func savedWorkspacePaths() -> [String] {
        UserDefaults.standard.stringArray(forKey: savedWorkspacesKey) ?? []
    }

    func addWorkspacePath(_ path: String) {
        var list = savedWorkspacePaths()
        if !list.contains(path) {
            list.insert(path, at: 0)
            UserDefaults.standard.set(list, forKey: savedWorkspacesKey)
        }
    }

    func removeWorkspacePath(_ path: String) {
        var list = savedWorkspacePaths()
        list.removeAll { $0 == path }
        UserDefaults.standard.set(list, forKey: savedWorkspacesKey)
    }

    func loadWorkspaceGroups() -> [WorkspaceGroup] {
        var grouped: [String: [SessionItem]] = [:]

        // Seed with user-added workspaces so empty workspaces still appear
        for path in savedWorkspacePaths() where fm.fileExists(atPath: path) {
            grouped[path] = []
        }

        if let enumerator = fm.enumerator(
            at: sessionsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                guard fileURL.pathExtension == "jsonl" else { continue }
                if let item = parseSessionSummary(at: fileURL) {
                    grouped[item.cwd, default: []].append(item)
                }
            }
        }

        var result: [WorkspaceGroup] = grouped.map { (cwd, items) in
            let sorted = items.sorted { $0.updatedAt > $1.updatedAt }
            return WorkspaceGroup(path: cwd, sessions: sorted)
        }

        result.sort { lhs, rhs in
            let lDate = lhs.sessions.first?.updatedAt ?? .distantPast
            let rDate = rhs.sessions.first?.updatedAt ?? .distantPast
            if lDate != rDate { return lDate > rDate }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        return result
    }

    func deleteSession(_ item: SessionItem) throws {
        try fm.removeItem(atPath: item.filePath)
    }

    private func parseSessionSummary(at url: URL) -> SessionItem? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        // Read up to 64 KB for fast summary extraction without loading huge sessions
        let data = (try? handle.read(upToCount: 65536)) ?? Data()
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        guard let firstLine = lines.first,
              let headerData = firstLine.data(using: .utf8),
              let header = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              header["type"] as? String == "session" else {
            return nil
        }

        let sessionId = (header["id"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let cwd = (header["cwd"] as? String) ?? NSHomeDirectory()

        var title: String?
        var userCount = 0

        for line in lines.dropFirst() {
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let type = obj["type"] as? String else {
                continue
            }
            if type == "session_info", let name = obj["name"] as? String, !name.isEmpty {
                title = name
            } else if type == "message",
                      let msg = obj["message"] as? [String: Any],
                      let role = msg["role"] as? String {
                if role == "user" {
                    userCount += 1
                    if title == nil {
                        title = extractUserText(from: msg["content"])
                    }
                }
            }
        }

        let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        let updatedAt = attrs?.contentModificationDate ?? Date()
        let finalTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "新会话"

        return SessionItem(
            filePath: url.path,
            sessionId: sessionId,
            cwd: cwd,
            title: String(finalTitle.prefix(80)),
            updatedAt: updatedAt,
            messageCount: userCount
        )
    }

    private func extractUserText(from content: Any?) -> String? {
        if let str = content as? String {
            return str
        }
        if let arr = content as? [[String: Any]] {
            for item in arr {
                if item["type"] as? String == "text", let text = item["text"] as? String {
                    return text
                }
            }
        }
        return nil
    }
}
