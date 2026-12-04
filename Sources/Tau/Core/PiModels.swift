import Foundation

// MARK: - JSON Helper

enum JSONValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init?(any value: Any?) {
        guard let value else { self = .null; return }
        switch value {
        case is NSNull:
            self = .null
        case let b as Bool:
            // Note: Check Bool before NSNumber since NSNumber bridges Bool in Swift/ObjC.
            self = .bool(b)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                self = .bool(n.boolValue)
            } else {
                self = .number(n.doubleValue)
            }
        case let s as String:
            self = .string(s)
        case let arr as [Any]:
            self = .array(arr.compactMap { JSONValue(any: $0) })
        case let dict as [String: Any]:
            var out: [String: JSONValue] = [:]
            for (k, v) in dict {
                out[k] = JSONValue(any: v) ?? .null
            }
            self = .object(out)
        default:
            return nil
        }
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var doubleValue: Double? {
        if case .number(let n) = self { return n }
        return nil
    }

    var intValue: Int? {
        if case .number(let n) = self { return Int(n) }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }

    func prettyPrinted() -> String {
        guard let obj = toFoundation() else { return "" }
        if JSONSerialization.isValidJSONObject(obj),
           let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "\(obj)"
    }

    func toFoundation() -> Any? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b
        case .null: return NSNull()
        case .array(let arr): return arr.compactMap { $0.toFoundation() }
        case .object(let dict):
            var out: [String: Any] = [:]
            for (k, v) in dict {
                out[k] = v.toFoundation() ?? NSNull()
            }
            return out
        }
    }
}

// MARK: - Pi Model & State

struct PiModelInfo: Identifiable, Hashable, Sendable {
    let provider: String
    let id: String
    let name: String
    let reasoning: Bool
    let contextWindow: Int?

    var compositeId: String { "\(provider)/\(id)" }
}

struct PiCommandInfo: Identifiable, Hashable, Sendable {
    var id: String { "\(source):\(name)" }
    let name: String
    let description: String
    let source: String // "extension", "skill", "prompt", etc.
}

struct PiStateData: Sendable {
    var model: PiModelInfo?
    var thinkingLevel: String = "medium"
    var isStreaming: Bool = false
    var isCompacting: Bool = false
    var sessionFile: String?
    var sessionId: String?
    var sessionName: String?
    var autoCompactionEnabled: Bool = true
    var messageCount: Int = 0
    var pendingMessageCount: Int = 0
}

struct PiUsage: Sendable, Equatable {
    var input: Int = 0
    var output: Int = 0
    var cacheRead: Int = 0
    var cacheWrite: Int = 0
    var totalTokens: Int = 0
    var totalCost: Double = 0
}

// MARK: - Chat & Tool Rendering Models

enum ChatRole: String, Sendable {
    case user
    case assistant
    case system
}

struct ToolCallItem: Identifiable, Equatable, Sendable {
    let id: String
    var toolName: String
    var argsText: String
    var argsSummary: String
    var outputText: String = ""
    var isError: Bool = false
    var isRunning: Bool = true
    var durationMs: Int?
}

enum ChatBlock: Identifiable, Equatable, Sendable {
    case text(id: String, text: String)
    case thinking(id: String, text: String, isStreaming: Bool)
    case toolCall(ToolCallItem)
    case image(id: String, data: Data, mimeType: String)

    var id: String {
        switch self {
        case .text(let id, _): return id
        case .thinking(let id, _, _): return id
        case .toolCall(let item): return item.id
        case .image(let id, _, _): return id
        }
    }
}

struct ChatMessage: Identifiable, Equatable, Sendable {
    let id: String
    let role: ChatRole
    var blocks: [ChatBlock]
    var timestamp: Date
    var completedAt: Date? = nil
    var isStreaming: Bool = false
    var usage: PiUsage?
    var errorMessage: String?
}

struct PendingImageAttachment: Identifiable, Equatable, Sendable {
    let id: String
    let filename: String
    let mimeType: String
    let data: Data

    var base64String: String {
        data.base64EncodedString()
    }
}

struct PendingFileAttachment: Identifiable, Equatable, Sendable {
    let id: String
    let filename: String
    let path: String
    let displayPath: String

    var iconName: String {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        switch ext {
        case "pdf": return "doc.richtext"
        case "swift", "ts", "tsx", "js", "py", "rs", "go", "c", "cpp", "h": return "doc.text"
        case "md", "txt": return "doc.plaintext"
        case "json", "yaml", "yml", "toml": return "curlybraces"
        case "zip", "tar", "gz": return "doc.zipper"
        default: return "doc"
        }
    }
}

// MARK: - Extension UI Subprotocol

struct ExtensionUIRequest: Identifiable, Sendable {
    let id: String
    let method: String
    let title: String?
    let message: String?
    let options: [String]?
    let placeholder: String?
    let prefill: String?
    let timeout: Int?
    let notifyType: String?
    let statusKey: String?
    let statusText: String?
    let widgetKey: String?
    let widgetLines: [String]?
    let widgetPlacement: String?
    let text: String?
}

struct ToastNotification: Identifiable, Sendable {
    let id: String
    let message: String
    let level: String // info, warning, error
    let createdAt: Date
}

// MARK: - Workspace & Session History

struct SessionItem: Identifiable, Hashable, Sendable {
    var id: String { filePath }
    let filePath: String
    let sessionId: String
    let cwd: String
    let title: String
    let updatedAt: Date
    let messageCount: Int
}

struct WorkspaceGroup: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    var name: String {
        let last = URL(fileURLWithPath: path).lastPathComponent
        return last.isEmpty ? path : last
    }
    var sessions: [SessionItem]
}
