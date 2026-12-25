import Foundation

public actor GitClient {
    public private(set) var gitPath: String

    public init(gitPath: String? = nil) {
        self.gitPath = gitPath ?? Self.detectGitExecutable() ?? "/usr/bin/git"
    }

    public func setGitPath(_ newPath: String) {
        self.gitPath = newPath
    }

    public static func detectGitExecutable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/git",
            "/usr/local/bin/git",
            "\(home)/.local/bin/git",
            "/usr/bin/git"
        ]
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return nil
    }

    public func version() async throws -> String {
        let res = try await run(["--version"], in: FileManager.default.homeDirectoryForCurrentUser.path)
        return res.stdout
            .replacingOccurrences(of: "git version ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Info & Status

    public func info(at workingCopyPath: String) async throws -> SVNRepoInfo {
        let topRes = try await run(["rev-parse", "--show-toplevel"], in: workingCopyPath)
        let wcRoot = topRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        let branch: String
        if let brRes = try? await run(["symbolic-ref", "--short", "HEAD"], in: wcRoot) {
            branch = brRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let detRes = try? await run(["rev-parse", "--short", "HEAD"], in: wcRoot) {
            branch = "HEAD (\(detRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))"
        } else {
            branch = "main"
        }

        let shortHash = (try? await run(["rev-parse", "--short", "HEAD"], in: wcRoot))?
            .stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let remoteURL = (try? await run(["remote", "get-url", "origin"], in: wcRoot))?
            .stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var ahead = 0
        var behind = 0
        if let countsRes = try? await run(["rev-list", "--left-right", "--count", "HEAD...@{upstream}"], in: wcRoot) {
            let parts = countsRes.stdout
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .whitespaces)
                .filter { !$0.isEmpty }
            if parts.count >= 2 {
                ahead = Int(parts[0]) ?? 0
                behind = Int(parts[1]) ?? 0
            }
        }

        return SVNRepoInfo(
            kind: .git,
            url: remoteURL,
            relativeURL: branch,
            repositoryRoot: remoteURL,
            workingCopyRoot: wcRoot,
            revision: 0,
            commitHash: shortHash,
            aheadCount: ahead,
            behindCount: behind
        )
    }

    public func status(at workingCopyPath: String) async throws -> [SVNStatusItem] {
        let res = try await run(["status", "--porcelain=v1", "-uall", "-z"], in: workingCopyPath)
        return Self.parsePorcelainStatus(data: res.stdoutData)
    }

    public static func parsePorcelainStatus(data: Data) -> [SVNStatusItem] {
        guard !data.isEmpty else { return [] }
        let entries = data.split(separator: 0, omittingEmptySubsequences: true)
            .compactMap { String(data: Data($0), encoding: .utf8) }

        var items: [SVNStatusItem] = []
        var i = 0
        while i < entries.count {
            let entry = entries[i]
            guard entry.count >= 4 else {
                i += 1
                continue
            }
            let x = entry[entry.startIndex]
            let y = entry[entry.index(after: entry.startIndex)]
            let pathStart = entry.index(entry.startIndex, offsetBy: 3)
            let path = String(entry[pathStart...])

            // For renames/copies in -z mode, the next NUL-delimited entry is the original path
            if x == "R" || x == "C" || y == "R" || y == "C" {
                i += 1
            }

            let kind = mapGitStatus(x: x, y: y)
            if kind != .normal {
                items.append(SVNStatusItem(path: path, itemStatus: kind))
            }
            i += 1
        }
        return items
    }

    private static func mapGitStatus(x: Character, y: Character) -> SVNFileStatusKind {
        let pair = "\(x)\(y)"
        if ["DD", "AU", "UD", "UA", "DU", "AA", "UU"].contains(pair) {
            return .conflicted
        }
        if pair == "??" { return .unversioned }
        if pair == "!!" { return .ignored }
        if x == "R" || y == "R" { return .replaced }
        if x == "A" { return .added }
        if x == "D" || y == "D" { return .deleted }
        if x == "M" || y == "M" || x == "T" || y == "T" { return .modified }
        return .modified
    }

    // MARK: - Diff & Log

    public func diff(at workingCopyPath: String, filePath: String? = nil) async throws -> String {
        var args = ["diff", "HEAD"]
        if let filePath {
            args.append("--")
            args.append(filePath)
        }
        do {
            let res = try await run(args, in: workingCopyPath)
            return res.stdout
        } catch {
            // Unborn HEAD (no commits yet): fall back to working tree + staged diff
            var fallback = ["diff"]
            if let filePath {
                fallback.append("--")
                fallback.append(filePath)
            }
            let unstaged = (try? await run(fallback, in: workingCopyPath))?.stdout ?? ""
            if !unstaged.isEmpty { return unstaged }

            var cached = ["diff", "--cached"]
            if let filePath {
                cached.append("--")
                cached.append(filePath)
            }
            return (try? await run(cached, in: workingCopyPath))?.stdout ?? ""
        }
    }

    public func log(at workingCopyPath: String, limit: Int = 80) async throws -> [SVNLogEntry] {
        // Record separator 0x1E, field separator 0x1F
        let format = "%x1e%H%x1f%h%x1f%an%x1f%aI%x1f%B%x1f"
        do {
            let res = try await run(
                ["log", "-n", "\(limit)", "--name-status", "--pretty=format:\(format)"],
                in: workingCopyPath
            )
            return Self.parseGitLog(res.stdout)
        } catch let err as SVNError {
            // Empty repo with no commits yet
            if err.localizedDescription.contains("does not have any commits yet") {
                return []
            }
            throw err
        }
    }

    public static func parseGitLog(_ output: String) -> [SVNLogEntry] {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let records = output.split(separator: "\u{1e}", omittingEmptySubsequences: true)
        var entries: [SVNLogEntry] = []

        for record in records {
            let fields = record.split(separator: "\u{1f}", maxSplits: 5, omittingEmptySubsequences: false)
            guard fields.count >= 5 else { continue }

            let fullHash = String(fields[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            let shortHash = String(fields[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            let author = String(fields[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawDate = String(fields[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            let message = String(fields[4]).trimmingCharacters(in: .whitespacesAndNewlines)
            let filesBlock = fields.count > 5 ? String(fields[5]) : ""

            var changed: [SVNChangedPath] = []
            for line in filesBlock.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let cols = trimmed.components(separatedBy: "\t")
                guard cols.count >= 2 else { continue }
                let rawAction = cols[0]
                let action = String(rawAction.prefix(1))
                let filePath = cols.count >= 3 ? cols[2] : cols[1]
                changed.append(SVNChangedPath(action: action, path: filePath))
            }

            let parsedDate = iso.date(from: rawDate) ?? isoFrac.date(from: rawDate)
            entries.append(
                SVNLogEntry(
                    commitID: fullHash,
                    shortID: shortHash,
                    author: author.isEmpty ? "unknown" : author,
                    date: parsedDate,
                    rawDate: rawDate,
                    message: message,
                    changedPaths: changed
                )
            )
        }
        return entries
    }

    public func diffCommit(at workingCopyPath: String, commitID: String, relativePath: String? = nil) async throws -> String {
        var args = ["show", "--format=", commitID]
        if let relativePath, !relativePath.isEmpty {
            args.append("--")
            args.append(relativePath)
        }
        let res = try await run(args, in: workingCopyPath)
        return res.stdout
    }

    // MARK: - Actions

    public func commit(paths: [String], message: String, at workingCopyPath: String) async throws -> String {
        guard !paths.isEmpty else { return "" }

        // Stage selected paths (handles modifications, additions, deletions cleanly)
        _ = try await run(["add", "-A", "--"] + paths, in: workingCopyPath)

        let msgFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("bunnysvn-git-msg-\(UUID().uuidString).txt")
        try message.write(to: msgFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: msgFile) }

        let res = try await run(["commit", "-F", msgFile.path, "--"] + paths, in: workingCopyPath)
        return res.stdout
    }

    public func pull(at workingCopyPath: String) async throws -> String {
        let res = try await run(["pull"], in: workingCopyPath)
        return res.stdout
    }

    public func push(at workingCopyPath: String) async throws -> String {
        let res = try await run(["push"], in: workingCopyPath)
        return res.stdout.isEmpty ? res.stderr : res.stdout
    }

    public func fetch(at workingCopyPath: String) async throws -> String {
        let res = try await run(["fetch", "--prune"], in: workingCopyPath)
        return res.stdout
    }

    public func revert(paths: [String], at workingCopyPath: String) async throws -> String {
        guard !paths.isEmpty else { return "" }
        // Unstage if staged, then restore working copy from HEAD
        _ = try? await run(["reset", "HEAD", "--"] + paths, in: workingCopyPath)
        let res = try await run(["checkout", "HEAD", "--"] + paths, in: workingCopyPath)
        return res.stdout
    }

    public func resolve(paths: [String], accept: SVNConflictResolution, at workingCopyPath: String) async throws {
        guard !paths.isEmpty else { return }
        switch accept {
        case .mineFull:
            _ = try await run(["checkout", "--ours", "--"] + paths, in: workingCopyPath)
        case .theirsFull:
            _ = try await run(["checkout", "--theirs", "--"] + paths, in: workingCopyPath)
        case .base:
            _ = try await run(["checkout", "-m", "--"] + paths, in: workingCopyPath)
        case .working:
            break
        }
        _ = try await run(["add", "--"] + paths, in: workingCopyPath)
    }

    public func addToGitignore(pattern: String, at workingCopyPath: String) async throws {
        let ignoreURL = URL(fileURLWithPath: workingCopyPath).appendingPathComponent(".gitignore")
        let existing = (try? String(contentsOf: ignoreURL, encoding: .utf8)) ?? ""
        var lines = existing.components(separatedBy: .newlines)
        if !lines.contains(pattern) {
            if let last = lines.last, !last.isEmpty {
                lines.append(pattern)
            } else if !lines.isEmpty {
                lines[lines.count - 1] = pattern
                lines.append("")
            } else {
                lines = [pattern, ""]
            }
            try lines.joined(separator: "\n").write(to: ignoreURL, atomically: true, encoding: .utf8)
        }
    }

    public func listBranches(at workingCopyPath: String) async throws -> [String] {
        _ = try? await fetch(at: workingCopyPath)
        let res = try await run(["branch", "-a", "--format=%(refname:short)"], in: workingCopyPath)
        var seen = Set<String>()
        var result: [String] = []
        for raw in res.stdout.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "origin", !trimmed.hasSuffix("/HEAD") else { continue }
            if seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    public func switchBranch(to branchName: String, at workingCopyPath: String) async throws -> String {
        let trimmed = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        // If user selected a remote branch like `origin/feature-x`, checkout tracking local branch `feature-x`
        if trimmed.hasPrefix("origin/") {
            let localName = String(trimmed.dropFirst("origin/".count))
            if let res = try? await run(["checkout", localName], in: workingCopyPath) {
                return res.stdout
            }
            let res = try await run(["checkout", "-b", localName, "--track", trimmed], in: workingCopyPath)
            return res.stdout
        }
        let res = try await run(["checkout", trimmed], in: workingCopyPath)
        return res.stdout
    }

    public func createBranch(name: String, at workingCopyPath: String) async throws -> String {
        let res = try await run(["checkout", "-b", name], in: workingCopyPath)
        return res.stdout
    }

    public func clone(url: String, to destinationPath: String) async throws -> String {
        let parentDir = (destinationPath as NSString).deletingLastPathComponent
        let res = try await run(["clone", url, destinationPath], in: parentDir)
        return res.stdout
    }

    // MARK: - Process Runner

    public func run(_ arguments: [String], in workingDirectory: String) async throws -> SVNExecutionResult {
        guard FileManager.default.isExecutableFile(atPath: gitPath) else {
            throw SVNError.executableNotFound(gitPath)
        }

        let executablePath = gitPath
        let result: SVNExecutionResult = try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)

            var env = ProcessInfo.processInfo.environment
            env["LC_ALL"] = "en_US.UTF-8"
            env["LANG"] = "en_US.UTF-8"
            env["GIT_TERMINAL_PROMPT"] = "0"
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let stdoutBox = GitLockedDataBox()
            let stderrBox = GitLockedDataBox()
            let readGroup = DispatchGroup()

            readGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stdoutBox.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                readGroup.leave()
            }

            readGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stderrBox.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                readGroup.leave()
            }

            process.terminationHandler = { proc in
                readGroup.wait()
                continuation.resume(returning: SVNExecutionResult(
                    stdoutData: stdoutBox.get(),
                    stderrData: stderrBox.get(),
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
            let outText = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = errText.isEmpty ? outText : errText
            let safeCmd = arguments.first ?? "git"
            throw SVNError.commandFailed(command: "git \(safeCmd)", exitCode: result.exitCode, stderr: detail)
        }
        return result
    }
}

private final class GitLockedDataBox: @unchecked Sendable {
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
