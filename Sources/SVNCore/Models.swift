import Foundation

public struct RepositoryBookmark: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var path: String
    public var addedAt: Date

    public init(id: UUID = UUID(), name: String? = nil, path: String, addedAt: Date = Date()) {
        self.id = id
        self.path = (path as NSString).standardizingPath
        self.name = name ?? URL(fileURLWithPath: self.path).lastPathComponent
        self.addedAt = addedAt
    }
}

public enum SVNFileStatusKind: String, CaseIterable, Sendable, Codable {
    case modified
    case added
    case deleted
    case replaced
    case conflicted
    case unversioned
    case missing
    case obstructed
    case ignored
    case external
    case normal
    case unknown

    public var badge: String {
        switch self {
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .replaced: return "R"
        case .conflicted: return "C"
        case .unversioned: return "?"
        case .missing: return "!"
        case .obstructed: return "~"
        case .ignored: return "I"
        case .external: return "X"
        case .normal: return " "
        case .unknown: return "·"
        }
    }

    public var displayName: String {
        switch self {
        case .modified: return "已修改"
        case .added: return "已新增"
        case .deleted: return "已删除"
        case .replaced: return "已替换"
        case .conflicted: return "冲突"
        case .unversioned: return "未纳入版本"
        case .missing: return "文件缺失"
        case .obstructed: return "类型冲突"
        case .ignored: return "已忽略"
        case .external: return "外部引用"
        case .normal: return "正常"
        case .unknown: return "未知"
        }
    }

    public static func fromXML(_ value: String) -> SVNFileStatusKind {
        switch value.lowercased() {
        case "modified": return .modified
        case "added": return .added
        case "deleted": return .deleted
        case "replaced": return .replaced
        case "conflicted": return .conflicted
        case "unversioned": return .unversioned
        case "missing": return .missing
        case "obstructed": return .obstructed
        case "ignored": return .ignored
        case "external": return .external
        case "normal", "none": return .normal
        default: return .unknown
        }
    }
}

public struct SVNStatusItem: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let itemStatus: SVNFileStatusKind
    public let propsStatus: SVNFileStatusKind
    public let revision: Int?
    public let isTreeConflicted: Bool
    public let isSwitched: Bool

    public init(
        path: String,
        itemStatus: SVNFileStatusKind,
        propsStatus: SVNFileStatusKind = .normal,
        revision: Int? = nil,
        isTreeConflicted: Bool = false,
        isSwitched: Bool = false
    ) {
        self.path = path
        self.itemStatus = itemStatus
        self.propsStatus = propsStatus
        self.revision = revision
        self.isTreeConflicted = isTreeConflicted
        self.isSwitched = isSwitched
    }

    public var effectiveStatus: SVNFileStatusKind {
        if isTreeConflicted || itemStatus == .conflicted || propsStatus == .conflicted {
            return .conflicted
        }
        if itemStatus != .normal {
            return itemStatus
        }
        return propsStatus
    }

    public var fileName: String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    public var directoryPath: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir.isEmpty ? "." : dir
    }
}

public struct SVNRepoInfo: Hashable, Sendable {
    public let url: String
    public let relativeURL: String
    public let repositoryRoot: String
    public let workingCopyRoot: String
    public let revision: Int
    public let lastChangedRevision: Int
    public let lastChangedAuthor: String
    public let lastChangedDate: String

    public init(
        url: String,
        relativeURL: String,
        repositoryRoot: String,
        workingCopyRoot: String,
        revision: Int,
        lastChangedRevision: Int,
        lastChangedAuthor: String,
        lastChangedDate: String
    ) {
        self.url = url
        self.relativeURL = relativeURL
        self.repositoryRoot = repositoryRoot
        self.workingCopyRoot = workingCopyRoot
        self.revision = revision
        self.lastChangedRevision = lastChangedRevision
        self.lastChangedAuthor = lastChangedAuthor
        self.lastChangedDate = lastChangedDate
    }

    public var branchDisplayName: String {
        let clean = relativeURL.replacingOccurrences(of: "^/", with: "")
        return clean.isEmpty ? "root" : clean
    }
}

public struct SVNChangedPath: Identifiable, Hashable, Sendable {
    public var id: String { "\(action):\(path)" }
    public let action: String
    public let path: String
    public let copyFromPath: String?
    public let copyFromRev: Int?

    public init(action: String, path: String, copyFromPath: String? = nil, copyFromRev: Int? = nil) {
        self.action = action
        self.path = path
        self.copyFromPath = copyFromPath
        self.copyFromRev = copyFromRev
    }
}

public struct SVNLogEntry: Identifiable, Hashable, Sendable {
    public var id: Int { revision }
    public let revision: Int
    public let author: String
    public let date: Date?
    public let rawDate: String
    public let message: String
    public let changedPaths: [SVNChangedPath]

    public init(
        revision: Int,
        author: String,
        date: Date?,
        rawDate: String,
        message: String,
        changedPaths: [SVNChangedPath]
    ) {
        self.revision = revision
        self.author = author
        self.date = date
        self.rawDate = rawDate
        self.message = message
        self.changedPaths = changedPaths
    }

    public var titleLine: String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "(无提交说明)" }
        return trimmed.components(separatedBy: .newlines).first ?? trimmed
    }
}

public struct SVNCommandLog: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let workingDirectory: String
    public let command: String
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        workingDirectory: String,
        command: String,
        stdout: String,
        stderr: String,
        exitCode: Int32
    ) {
        self.id = id
        self.timestamp = timestamp
        self.workingDirectory = workingDirectory
        self.command = command
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }

    public var succeeded: Bool { exitCode == 0 }
}

public enum SVNConflictResolution: String, CaseIterable, Sendable {
    case working = "working"
    case mineFull = "mine-full"
    case theirsFull = "theirs-full"
    case base = "base"

    public var displayName: String {
        switch self {
        case .working: return "使用当前工作区版本 (working)"
        case .mineFull: return "全部采用我的版本 (mine-full)"
        case .theirsFull: return "全部采用服务器版本 (theirs-full)"
        case .base: return "还原到基线版本 (base)"
        }
    }
}
