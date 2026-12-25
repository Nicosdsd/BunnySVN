import Foundation

public enum SVNError: LocalizedError, Sendable {
    case executableNotFound(String)
    case authenticationRequired(realm: String, detail: String)
    case workingCopyNeedsUpgrade(path: String, detail: String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case parseFailure(String)

    public var isAuthenticationError: Bool {
        if case .authenticationRequired = self { return true }
        return false
    }

    public var isUpgradeRequired: Bool {
        if case .workingCopyNeedsUpgrade = self { return true }
        return false
    }

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "未找到 svn 命令行工具（路径：\(path)）。请在设置中配置正确的 svn 路径。"
        case .authenticationRequired(_, let detail):
            return "需要 SVN 账号认证：\n\(detail)"
        case .workingCopyNeedsUpgrade(_, let detail):
            return "该工作副本格式较旧，需要执行 svn upgrade 升级格式：\n\(detail)"
        case .commandFailed(_, let exitCode, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty ? "SVN 命令执行失败（退出码 \(exitCode)）" : detail
        case .parseFailure(let msg):
            return msg
        }
    }
}

public struct SVNExecutionResult: Sendable {
    public let stdoutData: Data
    public let stderrData: Data
    public let exitCode: Int32

    public var stdout: String { String(data: stdoutData, encoding: .utf8) ?? "" }
    public var stderr: String { String(data: stderrData, encoding: .utf8) ?? "" }
}

public actor SVNClient {
    public private(set) var svnPath: String

    public init(svnPath: String? = nil) {
        self.svnPath = svnPath ?? Self.detectSVNExecutable() ?? "/usr/bin/svn"
    }

    public func setSVNPath(_ newPath: String) {
        self.svnPath = newPath
    }

    public static func detectSVNExecutable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/svn",
            "/opt/homebrew/bin/svn",
            "/usr/local/bin/svn",
            "/usr/bin/svn"
        ]
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return nil
    }

    public func version() async throws -> String {
        let res = try await run(["--version", "--quiet"], in: FileManager.default.homeDirectoryForCurrentUser.path)
        return res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Local Commands

    public func info(at workingCopyPath: String) async throws -> SVNRepoInfo {
        let res = try await run(["info", "--xml"], in: workingCopyPath)
        return try SVNXMLParsers.parseInfo(xmlData: res.stdoutData)
    }

    public func status(at workingCopyPath: String) async throws -> [SVNStatusItem] {
        let res = try await run(["status", "--xml"], in: workingCopyPath)
        return try SVNXMLParsers.parseStatus(xmlData: res.stdoutData)
    }

    public func diff(at workingCopyPath: String, filePath: String? = nil) async throws -> String {
        var args = ["diff"]
        if let filePath {
            args.append(filePath)
        }
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    public func add(paths: [String], at workingCopyPath: String) async throws -> String {
        guard !paths.isEmpty else { return "" }
        let res = try await run(["add", "--parents"] + paths, in: workingCopyPath)
        return res.stdout
    }

    public func delete(paths: [String], at workingCopyPath: String, force: Bool = false) async throws -> String {
        guard !paths.isEmpty else { return "" }
        var args = ["delete"]
        if force { args.append("--force") }
        args.append(contentsOf: paths)
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    public func revert(paths: [String], at workingCopyPath: String, recursive: Bool = true) async throws -> String {
        guard !paths.isEmpty else { return "" }
        var args = ["revert"]
        if recursive { args.append("-R") }
        args.append(contentsOf: paths)
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    public func resolve(paths: [String], accept: SVNConflictResolution, at workingCopyPath: String) async throws -> String {
        guard !paths.isEmpty else { return "" }
        let res = try await run(["resolve", "--accept", accept.rawValue] + paths, in: workingCopyPath)
        return res.stdout
    }

    public func cleanup(at workingCopyPath: String) async throws -> String {
        let res = try await run(["cleanup"], in: workingCopyPath)
        return res.stdout
    }

    public func upgrade(at workingCopyPath: String) async throws -> String {
        let res = try await run(["upgrade"], in: workingCopyPath)
        return res.stdout
    }

    public func addToIgnore(pattern: String, directory: String, at workingCopyPath: String) async throws {
        let targetDir = directory.isEmpty ? "." : directory
        let existing: String
        do {
            let res = try await run(["propget", "svn:ignore", targetDir], in: workingCopyPath)
            existing = res.stdout
        } catch {
            existing = ""
        }
        var lines = existing
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if !lines.contains(pattern) {
            lines.append(pattern)
        }
        let newValue = lines.joined(separator: "\n") + "\n"
        _ = try await run(["propset", "svn:ignore", newValue, targetDir], in: workingCopyPath)
    }

    // MARK: - Remote Commands (accept optional credentials)

    public func log(
        at workingCopyPath: String,
        limit: Int = 80,
        credentials: SVNCredentials? = nil
    ) async throws -> [SVNLogEntry] {
        var args = ["log", "--xml", "-v", "-l", "\(limit)", "--non-interactive"]
        args.append(contentsOf: authArgs(for: credentials))
        let res = try await run(args, in: workingCopyPath)
        return try SVNXMLParsers.parseLog(xmlData: res.stdoutData)
    }

    public func diffRevision(
        at workingCopyPath: String,
        revision: Int,
        relativePath: String? = nil,
        credentials: SVNCredentials? = nil
    ) async throws -> String {
        var args = ["diff", "-c", "\(revision)", "--non-interactive"]
        args.append(contentsOf: authArgs(for: credentials))
        if let relativePath {
            let trimmed = relativePath.hasPrefix("/") ? String(relativePath.dropFirst()) : relativePath
            if !trimmed.isEmpty {
                args.append(trimmed)
            }
        }
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    public func update(at workingCopyPath: String, credentials: SVNCredentials? = nil) async throws -> String {
        var args = ["update", "--non-interactive"]
        args.append(contentsOf: authArgs(for: credentials))
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    public func commit(
        paths: [String],
        message: String,
        at workingCopyPath: String,
        credentials: SVNCredentials? = nil
    ) async throws -> String {
        guard !paths.isEmpty else { return "" }

        // Write UTF-8 commit message to a temp file and pass `--encoding UTF-8 -F`
        // so non-ASCII (e.g. Chinese) log messages work even on conda/micromamba svn builds
        // where argv locale conversion fails with E000022.
        let msgFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("bunnysvn-msg-\(UUID().uuidString).txt")
        try message.write(to: msgFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: msgFile) }

        var args = ["commit", "--non-interactive", "--encoding", "UTF-8"]
        args.append(contentsOf: authArgs(for: credentials))
        args.append(contentsOf: ["-F", msgFile.path])
        args.append(contentsOf: paths)
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    public func checkout(
        url: String,
        to destinationPath: String,
        credentials: SVNCredentials? = nil
    ) async throws -> String {
        let parentDir = (destinationPath as NSString).deletingLastPathComponent
        var args = ["checkout", "--non-interactive"]
        args.append(contentsOf: authArgs(for: credentials))
        args.append(contentsOf: [url, destinationPath])
        let res = try await run(args, in: parentDir)
        return res.stdout
    }

    public func listDirectory(
        url: String,
        at workingCopyPath: String,
        credentials: SVNCredentials? = nil
    ) async throws -> [String] {
        var args = ["list", "--non-interactive"]
        args.append(contentsOf: authArgs(for: credentials))
        args.append(url)
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
    }

    public func switchBranch(
        to targetURL: String,
        at workingCopyPath: String,
        subpath: String? = nil,
        ignoreAncestry: Bool = false,
        credentials: SVNCredentials? = nil
    ) async throws -> String {
        var args = ["switch", "--non-interactive"]
        args.append(contentsOf: authArgs(for: credentials))
        if ignoreAncestry { args.append("--ignore-ancestry") }
        args.append(targetURL)
        if let subpath, !subpath.isEmpty {
            args.append(subpath)
        }
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    // MARK: - Core Process Runner

    private func authArgs(for credentials: SVNCredentials?) -> [String] {
        guard let credentials, !credentials.username.isEmpty else { return [] }
        return ["--username", credentials.username, "--password", credentials.password, "--no-auth-cache"]
    }

    public func run(_ arguments: [String], in workingDirectory: String) async throws -> SVNExecutionResult {
        guard FileManager.default.isExecutableFile(atPath: svnPath) else {
            throw SVNError.executableNotFound(svnPath)
        }

        let executablePath = svnPath
        let result: SVNExecutionResult = try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)

            var env = ProcessInfo.processInfo.environment
            env["LC_ALL"] = "en_US.UTF-8"
            env["LANG"] = "en_US.UTF-8"
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let stdoutBuffer = LockedDataBox()
            let stderrBuffer = LockedDataBox()
            let readGroup = DispatchGroup()

            readGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stdoutBuffer.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                readGroup.leave()
            }

            readGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stderrBuffer.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                readGroup.leave()
            }

            process.terminationHandler = { proc in
                readGroup.wait()
                continuation.resume(returning: SVNExecutionResult(
                    stdoutData: stdoutBuffer.get(),
                    stderrData: stderrBuffer.get(),
                    exitCode: proc.terminationStatus
                ))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }

        if result.exitCode != 0 {
            let errText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.looksLikeAuthFailure(errText) {
                throw SVNError.authenticationRequired(realm: workingDirectory, detail: errText)
            }
            if errText.contains("E155036") {
                throw SVNError.workingCopyNeedsUpgrade(path: workingDirectory, detail: errText)
            }
            let safeCmd = arguments.first ?? "svn"
            throw SVNError.commandFailed(command: "svn \(safeCmd)", exitCode: result.exitCode, stderr: errText)
        }
        return result
    }

    private static func looksLikeAuthFailure(_ stderr: String) -> Bool {
        stderr.contains("E215004") ||
        stderr.contains("E170001") ||
        stderr.localizedCaseInsensitiveContains("Authentication failed") ||
        stderr.localizedCaseInsensitiveContains("No more credentials") ||
        stderr.localizedCaseInsensitiveContains("Authorization failed")
    }
}

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ newData: Data) {
        lock.lock()
        data = newData
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
