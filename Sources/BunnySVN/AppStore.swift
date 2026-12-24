import AppKit
import Foundation
import Observation
import SVNCore

enum WorkspaceTab: String, CaseIterable, Identifiable {
    case changes = "变更"
    case history = "历史"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .changes: return "doc.badge.gearshape"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

enum DiffViewMode: String, CaseIterable, Identifiable {
    case unified = "统一视图"
    case sideBySide = "并排对比"

    var id: String { rawValue }
}

struct PendingAuthRequest: Identifiable {
    let id = UUID()
    let hostKey: String
    let suggestedUsername: String
    let message: String
    let onRetry: @MainActor () async -> Void
}

@MainActor
@Observable
final class AppStore {
    private static let bookmarksKey = "BunnySVN.bookmarks.v1"
    private static let svnPathKey = "BunnySVN.svnPath.v1"
    private static let legacySuiteName = "com.emobunny.SwiftSVN"
    private static let legacyBookmarksKey = "SwiftSVN.bookmarks.v1"
    private static let legacySVNPathKey = "SwiftSVN.svnPath.v1"

    let client: SVNClient

    var bookmarks: [RepositoryBookmark] = []
    var selectedBookmarkID: UUID?
    var changeCounts: [UUID: Int] = [:]
    var repoInfos: [UUID: SVNRepoInfo] = [:]

    var activeTab: WorkspaceTab = .changes
    var diffViewMode: DiffViewMode = .unified

    // Changes tab
    var statusItems: [SVNStatusItem] = []
    var switchedSubtrees: [String] = []
    var checkedPaths: Set<String> = []
    var focusedFilePath: String?
    var currentDiff: ParsedDiff = .empty
    var isLoadingDiff = false
    var fileSearchQuery = ""
    var commitMessage = ""

    // History tab
    var logEntries: [SVNLogEntry] = []
    var logSearchQuery = ""
    var focusedLogRevision: Int?
    var focusedLogChangedPath: String?
    var historyDiff: ParsedDiff = .empty
    var isLoadingHistoryDiff = false
    var isLoadingLogs = false
    var logErrorMessage: String?
    var logLimit = 80

    // Feedback & sheets
    var isBusy = false
    var busyMessage = ""
    var errorMessage: String?
    var toastMessage: String?
    var pendingAuthRequest: PendingAuthRequest?
    var pendingUpgradePath: String?
    var pendingFinderRevertPaths: [String]?

    var svnPath: String
    var svnVersion: String = "检测中..."
    var showCheckoutSheet = false
    var showSettingsSheet = false
    var showSwitchBranchSheet = false
    var availableBranches: [String] = []
    var isLoadingBranches = false

    private var toastTask: Task<Void, Never>?

    init() {
        let savedPath = UserDefaults.standard.string(forKey: Self.svnPathKey)
        let resolvedPath = savedPath ?? SVNClient.detectSVNExecutable() ?? "/usr/bin/svn"
        self.svnPath = resolvedPath
        self.client = SVNClient(svnPath: resolvedPath)

        loadBookmarks()

        Task { [weak self] in
            guard let self else { return }
            await self.detectVersion()
            await self.refreshAllBadges()
            if self.selectedBookmarkID != nil {
                await self.refreshActiveRepository()
            }
        }
    }

    var selectedBookmark: RepositoryBookmark? {
        guard let id = selectedBookmarkID else { return nil }
        return bookmarks.first { $0.id == id }
    }

    var activeRepoInfo: SVNRepoInfo? {
        guard let id = selectedBookmarkID else { return nil }
        return repoInfos[id]
    }

    var filteredStatusItems: [SVNStatusItem] {
        let query = fileSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return statusItems }
        return statusItems.filter { $0.path.localizedCaseInsensitiveContains(query) }
    }

    var filteredLogEntries: [SVNLogEntry] {
        let query = logSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return logEntries }
        return logEntries.filter { entry in
            entry.message.localizedCaseInsensitiveContains(query) ||
            entry.author.localizedCaseInsensitiveContains(query) ||
            "r\(entry.revision)".localizedCaseInsensitiveContains(query) ||
            entry.changedPaths.contains { $0.path.localizedCaseInsensitiveContains(query) }
        }
    }

    // MARK: - Persistence & Credentials

    private func loadBookmarks() {
        if let data = UserDefaults.standard.data(forKey: Self.bookmarksKey),
           let decoded = try? JSONDecoder().decode([RepositoryBookmark].self, from: data) {
            bookmarks = decoded
            selectedBookmarkID = decoded.first?.id
            return
        }
        // One-time migration from previous SwiftSVN defaults
        if let legacy = UserDefaults(suiteName: Self.legacySuiteName),
           let data = legacy.data(forKey: Self.legacyBookmarksKey),
           let decoded = try? JSONDecoder().decode([RepositoryBookmark].self, from: data) {
            bookmarks = decoded
            selectedBookmarkID = decoded.first?.id
            saveBookmarks()
        }
    }

    private func saveBookmarks() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: Self.bookmarksKey)
        }
    }

    func updateSVNPath(_ newPath: String) {
        let trimmed = newPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        svnPath = trimmed
        UserDefaults.standard.set(trimmed, forKey: Self.svnPathKey)
        Task {
            await client.setSVNPath(trimmed)
            await detectVersion()
        }
    }

    func detectVersion() async {
        do {
            let ver = try await client.version()
            svnVersion = "svn \(ver)"
        } catch {
            svnVersion = "未找到 svn"
        }
    }

    private func credentials(forRepoURL urlString: String?) -> SVNCredentials? {
        guard let urlString, !urlString.isEmpty else { return nil }
        let key = KeychainCredentialStore.hostKey(from: urlString)
        return KeychainCredentialStore.load(forKey: key)
    }

    private func credentialsForActiveRepo() -> SVNCredentials? {
        credentials(forRepoURL: activeRepoInfo?.url)
    }

    func requestAuth(forURL urlString: String, detail: String? = nil, retry: @escaping @MainActor () async -> Void) {
        let key = KeychainCredentialStore.hostKey(from: urlString)
        let savedUser = KeychainCredentialStore.load(forKey: key)?.username
        let detectedUser = savedUser ?? KeychainCredentialStore.detectCachedSVNUsername(matchingHost: key) ?? ""
        pendingAuthRequest = PendingAuthRequest(
            hostKey: key,
            suggestedUsername: detectedUser,
            message: detail ?? "请输入 SVN 服务器账号和密码。",
            onRetry: retry
        )
    }

    func submitAuth(hostKey: String, username: String, password: String, saveToKeychain: Bool) async {
        let creds = SVNCredentials(username: username, password: password)
        if saveToKeychain {
            do {
                try KeychainCredentialStore.save(creds, forKey: hostKey)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        let retryAction = pendingAuthRequest?.onRetry
        pendingAuthRequest = nil
        if let retryAction {
            await retryAction()
        }
    }

    func clearAllSavedCredentials() {
        KeychainCredentialStore.deleteAll()
        showToast("已清除所有已保存的 SVN 账号凭据")
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    // MARK: - Repository Management

    func selectRepository(_ id: UUID) {
        guard selectedBookmarkID != id else { return }
        selectedBookmarkID = id
        statusItems = []
        switchedSubtrees = []
        checkedPaths = []
        focusedFilePath = nil
        currentDiff = .empty
        logEntries = []
        logErrorMessage = nil
        focusedLogRevision = nil
        focusedLogChangedPath = nil
        historyDiff = .empty
        logLimit = 80
        Task {
            await refreshActiveRepository()
        }
    }

    func addRepository(at rawPath: String) async {
        let path = (rawPath as NSString).standardizingPath
        do {
            let info = try await client.info(at: path)
            let wcRoot = info.workingCopyRoot.isEmpty ? path : info.workingCopyRoot
            if let existing = bookmarks.first(where: { $0.path == wcRoot }) {
                selectRepository(existing.id)
                showToast("仓库已在列表中：\(existing.name)")
                return
            }
            let bookmark = RepositoryBookmark(path: wcRoot)
            bookmarks.append(bookmark)
            repoInfos[bookmark.id] = info
            saveBookmarks()
            selectRepository(bookmark.id)
            showToast("已添加仓库：\(bookmark.name)")
        } catch let err as SVNError where err.isUpgradeRequired {
            pendingUpgradePath = path
        } catch {
            errorMessage = "无法添加该目录（可能不是有效的 SVN 工作副本）：\n\(error.localizedDescription)"
        }
    }

    func upgradeAndAddRepository(at path: String) async {
        pendingUpgradePath = nil
        isBusy = true
        busyMessage = "正在升级工作副本格式 (svn upgrade)..."
        defer { isBusy = false }

        do {
            _ = try await client.upgrade(at: path)
            showToast("工作副本格式升级成功")
            await addRepository(at: path)
        } catch {
            errorMessage = "升级工作副本失败：\n\(error.localizedDescription)"
        }
    }

    func removeRepository(_ id: UUID) {
        bookmarks.removeAll { $0.id == id }
        changeCounts.removeValue(forKey: id)
        repoInfos.removeValue(forKey: id)
        saveBookmarks()
        if selectedBookmarkID == id {
            selectedBookmarkID = bookmarks.first?.id
            if selectedBookmarkID != nil {
                Task { await refreshActiveRepository() }
            } else {
                statusItems = []
                logEntries = []
                currentDiff = .empty
                historyDiff = .empty
            }
        }
    }

    func checkoutRepository(url: String, destinationPath: String) async -> Bool {
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty, !trimmedDest.isEmpty else {
            errorMessage = "请填写仓库 URL 和本地检出路径"
            return false
        }

        isBusy = true
        busyMessage = "正在 Checkout..."
        defer { isBusy = false }

        do {
            let creds = credentials(forRepoURL: trimmedURL)
            _ = try await client.checkout(url: trimmedURL, to: trimmedDest, credentials: creds)
            await addRepository(at: trimmedDest)
            showToast("Checkout 完成")
            return true
        } catch let err as SVNError where err.isAuthenticationError {
            requestAuth(forURL: trimmedURL, detail: "Checkout 需要服务器认证") { [weak self] in
                _ = await self?.checkoutRepository(url: trimmedURL, destinationPath: trimmedDest)
            }
            return false
        } catch {
            errorMessage = "Checkout 失败：\n\(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Refresh (Local status decoupled from remote log!)

    func refreshAllBadges() async {
        for bookmark in bookmarks {
            guard FileManager.default.fileExists(atPath: bookmark.path) else { continue }
            if let rawItems = try? await client.status(at: bookmark.path) {
                changeCounts[bookmark.id] = rawItems.filter { $0.effectiveStatus != .normal }.count
            }
            if let info = try? await client.info(at: bookmark.path) {
                repoInfos[bookmark.id] = info
            }
        }
    }

    func refreshActiveRepository() async {
        guard let repo = selectedBookmark else { return }
        guard FileManager.default.fileExists(atPath: repo.path) else {
            errorMessage = "目录不存在：\(repo.path)"
            return
        }

        isBusy = true
        busyMessage = "正在刷新 \(repo.name)..."

        // 1. Local-only info & status (always succeeds offline / without auth)
        do {
            async let infoTask = client.info(at: repo.path)
            async let statusTask = client.status(at: repo.path)
            let (info, rawItems) = try await (infoTask, statusTask)

            let items = rawItems.filter { $0.effectiveStatus != .normal }
            let switched = rawItems.filter(\.isSwitched).map(\.path)

            repoInfos[repo.id] = info
            statusItems = items
            switchedSubtrees = switched
            changeCounts[repo.id] = items.count

            let validPaths = Set(items.map(\.path))
            let preserved = checkedPaths.intersection(validPaths)
            if preserved.isEmpty {
                checkedPaths = Set(items.filter { $0.effectiveStatus != .unversioned }.map(\.path))
            } else {
                checkedPaths = preserved
            }

            if let focused = focusedFilePath, validPaths.contains(focused) {
                await loadDiff(for: focused)
            } else if let first = filteredStatusItems.first {
                focusedFilePath = first.path
                await loadDiff(for: first.path)
            } else {
                focusedFilePath = nil
                currentDiff = .empty
            }
        } catch {
            errorMessage = "读取本地状态失败：\n\(error.localizedDescription)"
        }

        isBusy = false

        // 2. If user is currently on History tab, refresh remote logs too
        if activeTab == .history {
            await refreshLogs(promptAuthOnFailure: true)
        }
    }

    func refreshLogs(promptAuthOnFailure: Bool = true) async {
        guard let repo = selectedBookmark else { return }
        isLoadingLogs = true
        logErrorMessage = nil
        defer { isLoadingLogs = false }

        do {
            let logs = try await client.log(
                at: repo.path,
                limit: logLimit,
                credentials: credentialsForActiveRepo()
            )
            logEntries = logs

            if let focusedRev = focusedLogRevision, logs.contains(where: { $0.revision == focusedRev }) {
                await loadHistoryDiff(revision: focusedRev, relativePath: focusedLogChangedPath)
            } else if let firstLog = logs.first {
                focusedLogRevision = firstLog.revision
                focusedLogChangedPath = nil
                await loadHistoryDiff(revision: firstLog.revision, relativePath: nil)
            }
        } catch let err as SVNError where err.isAuthenticationError {
            logErrorMessage = "需要登录 SVN 账号后才能查看提交历史"
            if promptAuthOnFailure, let url = activeRepoInfo?.url {
                requestAuth(forURL: url, detail: "拉取提交历史需要认证") { [weak self] in
                    await self?.refreshLogs(promptAuthOnFailure: false)
                }
            }
        } catch {
            logErrorMessage = error.localizedDescription
        }
    }

    func loadMoreLogs() async {
        logLimit += 80
        await refreshLogs(promptAuthOnFailure: true)
    }

    // MARK: - Diff Loading

    func loadDiff(for relativePath: String) async {
        guard let repo = selectedBookmark else { return }
        focusedFilePath = relativePath
        isLoadingDiff = true
        defer { isLoadingDiff = false }

        let item = statusItems.first { $0.path == relativePath }
        if item?.effectiveStatus == .unversioned {
            let fullPath = (repo.path as NSString).appendingPathComponent(relativePath)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDir) {
                if isDir.boolValue {
                    currentDiff = DiffParser.fromNewFileContent("(新建文件夹，未纳入版本控制)", fileName: relativePath)
                    return
                }
                if let data = try? Data(contentsOf: URL(fileURLWithPath: fullPath)),
                   data.count <= 512_000,
                   let text = String(data: data, encoding: .utf8) {
                    currentDiff = DiffParser.fromNewFileContent(text, fileName: relativePath)
                    return
                } else {
                    currentDiff = ParsedDiff(lines: [], sideBySideRows: [], additions: 0, deletions: 0, isBinary: true)
                    return
                }
            }
        }

        do {
            let raw = try await client.diff(at: repo.path, filePath: relativePath)
            currentDiff = DiffParser.parse(raw)
        } catch {
            currentDiff = .empty
        }
    }

    func loadHistoryDiff(revision: Int, relativePath: String?) async {
        guard let repo = selectedBookmark else { return }
        focusedLogRevision = revision
        focusedLogChangedPath = relativePath
        isLoadingHistoryDiff = true
        defer { isLoadingHistoryDiff = false }

        do {
            let raw = try await client.diffRevision(
                at: repo.path,
                revision: revision,
                relativePath: relativePath,
                credentials: credentialsForActiveRepo()
            )
            historyDiff = DiffParser.parse(raw)
        } catch {
            historyDiff = .empty
        }
    }

    // MARK: - SVN Actions

    func updateActiveRepository() async {
        guard let repo = selectedBookmark else { return }
        isBusy = true
        busyMessage = "正在 Update \(repo.name)..."
        defer { isBusy = false }

        do {
            let output = try await client.update(at: repo.path, credentials: credentialsForActiveRepo())
            let summary = output.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines).last ?? "更新完成"
            showToast("\(repo.name): \(summary)")
            await refreshActiveRepository()
        } catch let err as SVNError where err.isAuthenticationError {
            if let url = activeRepoInfo?.url {
                requestAuth(forURL: url, detail: "Update 需要服务器认证") { [weak self] in
                    await self?.updateActiveRepository()
                }
            } else {
                errorMessage = err.localizedDescription
            }
        } catch {
            errorMessage = "Update 失败：\n\(error.localizedDescription)"
        }
    }

    func updateAllRepositories() async {
        guard !bookmarks.isEmpty else { return }
        isBusy = true
        busyMessage = "正在更新全部 \(bookmarks.count) 个仓库..."
        defer { isBusy = false }

        var succeeded = 0
        var failed: [String] = []
        for repo in bookmarks {
            let creds = credentials(forRepoURL: repoInfos[repo.id]?.url)
            do {
                _ = try await client.update(at: repo.path, credentials: creds)
                succeeded += 1
            } catch {
                failed.append("\(repo.name): \(error.localizedDescription)")
            }
        }

        await refreshAllBadges()
        await refreshActiveRepository()

        if failed.isEmpty {
            showToast("全部 \(succeeded) 个仓库更新完成")
        } else {
            errorMessage = "部分仓库更新失败（成功 \(succeeded) 个）：\n" + failed.joined(separator: "\n")
        }
    }

    func commitSelected() async {
        guard let repo = selectedBookmark else { return }
        let selectedItems = statusItems.filter { checkedPaths.contains($0.path) }
        guard !selectedItems.isEmpty else {
            errorMessage = "请先勾选至少一个要提交的文件"
            return
        }
        let msg = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else {
            errorMessage = "请填写提交说明"
            return
        }

        isBusy = true
        busyMessage = "正在提交 \(selectedItems.count) 个文件..."
        defer { isBusy = false }

        do {
            let unversioned = selectedItems.filter { $0.effectiveStatus == .unversioned }.map(\.path)
            if !unversioned.isEmpty {
                _ = try await client.add(paths: unversioned, at: repo.path)
            }

            let missing = selectedItems.filter { $0.effectiveStatus == .missing }.map(\.path)
            if !missing.isEmpty {
                _ = try await client.delete(paths: missing, at: repo.path, force: true)
            }

            let paths = selectedItems.map(\.path)
            let output = try await client.commit(
                paths: paths,
                message: msg,
                at: repo.path,
                credentials: credentialsForActiveRepo()
            )
            commitMessage = ""
            checkedPaths.removeAll()

            let summary = output.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines).last ?? "提交成功"
            showToast(summary)
            await refreshActiveRepository()
        } catch let err as SVNError where err.isAuthenticationError {
            if let url = activeRepoInfo?.url {
                requestAuth(forURL: url, detail: "提交变更需要服务器认证") { [weak self] in
                    await self?.commitSelected()
                }
            } else {
                errorMessage = err.localizedDescription
            }
        } catch {
            errorMessage = "提交失败：\n\(error.localizedDescription)"
        }
    }

    func addFiles(_ paths: [String]) async {
        guard let repo = selectedBookmark, !paths.isEmpty else { return }
        isBusy = true
        busyMessage = "正在加入版本控制..."
        defer { isBusy = false }

        do {
            _ = try await client.add(paths: paths, at: repo.path)
            showToast("已将 \(paths.count) 项加入版本控制")
            await refreshActiveRepository()
        } catch {
            errorMessage = "Add 失败：\n\(error.localizedDescription)"
        }
    }

    func revertFiles(_ paths: [String]) async {
        guard let repo = selectedBookmark, !paths.isEmpty else { return }
        isBusy = true
        busyMessage = "正在还原更改..."
        defer { isBusy = false }

        let statusMap = Dictionary(uniqueKeysWithValues: statusItems.map { ($0.path, $0.effectiveStatus) })
        let unversioned = paths.filter { statusMap[$0] == .unversioned }
        let versioned = paths.filter { statusMap[$0] != .unversioned }

        do {
            if !versioned.isEmpty {
                _ = try await client.revert(paths: versioned, at: repo.path)
            }
            for rel in unversioned {
                let fullURL = URL(fileURLWithPath: (repo.path as NSString).appendingPathComponent(rel))
                try FileManager.default.trashItem(at: fullURL, resultingItemURL: nil)
            }
            showToast("已还原 \(paths.count) 项更改")
            await refreshActiveRepository()
        } catch {
            errorMessage = "还原失败：\n\(error.localizedDescription)"
        }
    }

    func ignoreItem(_ item: SVNStatusItem) async {
        guard let repo = selectedBookmark else { return }
        isBusy = true
        busyMessage = "正在添加到 svn:ignore..."
        defer { isBusy = false }

        do {
            try await client.addToIgnore(pattern: item.fileName, directory: item.directoryPath, at: repo.path)
            showToast("已忽略 \(item.fileName)")
            await refreshActiveRepository()
        } catch {
            errorMessage = "设置忽略失败：\n\(error.localizedDescription)"
        }
    }

    func resolveConflicts(paths: [String], accept: SVNConflictResolution) async {
        guard let repo = selectedBookmark, !paths.isEmpty else { return }
        isBusy = true
        busyMessage = "正在解决冲突..."
        defer { isBusy = false }

        do {
            _ = try await client.resolve(paths: paths, accept: accept, at: repo.path)
            showToast("已解决 \(paths.count) 项冲突")
            await refreshActiveRepository()
        } catch {
            errorMessage = "解决冲突失败：\n\(error.localizedDescription)"
        }
    }

    func cleanupActiveRepository() async {
        guard let repo = selectedBookmark else { return }
        isBusy = true
        busyMessage = "正在执行 Cleanup..."
        defer { isBusy = false }

        do {
            _ = try await client.cleanup(at: repo.path)
            showToast("Cleanup 完成")
            await refreshActiveRepository()
        } catch {
            errorMessage = "Cleanup 失败：\n\(error.localizedDescription)"
        }
    }

    func loadAvailableBranches() async {
        guard let repo = selectedBookmark, let info = activeRepoInfo else { return }
        let root = info.repositoryRoot.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !root.isEmpty else { return }

        isLoadingBranches = true
        defer { isLoadingBranches = false }

        let creds = credentialsForActiveRepo()
        var results: [String] = []

        do {
            let rootItems = try await client.listDirectory(url: root, at: repo.path, credentials: creds)
            if rootItems.contains("trunk") {
                results.append("\(root)/trunk")
            }
            if rootItems.contains("branches") {
                let branches = try await client.listDirectory(url: "\(root)/branches", at: repo.path, credentials: creds)
                results.append(contentsOf: branches.map { "\(root)/branches/\($0)" })
            }
            if rootItems.contains("tags") {
                let tags = try await client.listDirectory(url: "\(root)/tags", at: repo.path, credentials: creds)
                results.append(contentsOf: tags.map { "\(root)/tags/\($0)" })
            }
            availableBranches = results
        } catch let err as SVNError where err.isAuthenticationError {
            showSwitchBranchSheet = false
            requestAuth(forURL: info.url, detail: "获取分支列表需要服务器认证") { [weak self] in
                self?.showSwitchBranchSheet = true
                await self?.loadAvailableBranches()
            }
        } catch {
            availableBranches = []
        }
    }

    func syncSwitchedSubtrees() async {
        guard let repo = selectedBookmark, let info = activeRepoInfo else { return }
        let subtrees = switchedSubtrees
        guard !subtrees.isEmpty else { return }

        let rootURL = info.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        isBusy = true
        busyMessage = "正在同步子目录分支到 \(info.branchDisplayName)..."
        defer { isBusy = false }

        do {
            let creds = credentialsForActiveRepo()
            for subpath in subtrees {
                let target = "\(rootURL)/\(subpath)"
                _ = try await client.switchBranch(
                    to: target,
                    at: repo.path,
                    subpath: subpath,
                    ignoreAncestry: true,
                    credentials: creds
                )
            }
            showToast("已将 \(subtrees.joined(separator: ", ")) 同步到 \(info.branchDisplayName)")
            await refreshActiveRepository()
        } catch let err as SVNError where err.isAuthenticationError {
            requestAuth(forURL: info.url, detail: "同步子目录分支需要服务器认证") { [weak self] in
                await self?.syncSwitchedSubtrees()
            }
        } catch {
            errorMessage = "同步子目录失败：\n\(error.localizedDescription)"
        }
    }

    func switchBranch(to targetURL: String, ignoreAncestry: Bool) async -> Bool {
        guard let repo = selectedBookmark else { return false }
        let trimmed = targetURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return false }

        isBusy = true
        busyMessage = "正在切换分支..."
        defer { isBusy = false }

        do {
            let creds = credentialsForActiveRepo()
            _ = try await client.switchBranch(
                to: trimmed,
                at: repo.path,
                ignoreAncestry: ignoreAncestry,
                credentials: creds
            )

            // Automatically synchronize any switched subtrees (e.g. Client) so the whole repo stays in sync
            let postStatus = (try? await client.status(at: repo.path)) ?? []
            let remainingSwitched = postStatus.filter(\.isSwitched).map(\.path)
            for subpath in remainingSwitched {
                busyMessage = "正在同步子目录 \(subpath)..."
                _ = try await client.switchBranch(
                    to: "\(trimmed)/\(subpath)",
                    at: repo.path,
                    subpath: subpath,
                    ignoreAncestry: true,
                    credentials: creds
                )
            }

            logEntries = []
            showToast(remainingSwitched.isEmpty ? "分支切换成功" : "分支切换成功（已同步 \(remainingSwitched.joined(separator: ", "))）")
            await refreshActiveRepository()
            return true
        } catch let err as SVNError where err.isAuthenticationError {
            if let url = activeRepoInfo?.url {
                requestAuth(forURL: url, detail: "切换分支需要服务器认证") { [weak self] in
                    _ = await self?.switchBranch(to: trimmed, ignoreAncestry: ignoreAncestry)
                }
            }
            return false
        } catch {
            errorMessage = "切换分支失败：\n\(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Selection Helpers

    func toggleCheck(_ path: String) {
        if checkedPaths.contains(path) {
            checkedPaths.remove(path)
        } else {
            checkedPaths.insert(path)
        }
    }

    func selectAllFiltered() {
        for item in filteredStatusItems {
            checkedPaths.insert(item.path)
        }
    }

    func deselectAllFiltered() {
        for item in filteredStatusItems {
            checkedPaths.remove(item.path)
        }
    }

    func openInFinder(path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    // MARK: - Finder Right-Click Services

    private func ensureRepositoryForFinder(path: String) async -> (repo: RepositoryBookmark, relativePath: String?)? {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        guard exists else {
            errorMessage = "路径不存在：\(path)"
            return nil
        }

        let probeDir = isDir.boolValue ? path : (path as NSString).deletingLastPathComponent
        do {
            let info = try await client.info(at: probeDir)
            let rawRoot = info.workingCopyRoot.isEmpty ? probeDir : info.workingCopyRoot
            let wcRoot = (rawRoot as NSString).standardizingPath

            let bookmark: RepositoryBookmark
            if let existing = bookmarks.first(where: { $0.path == wcRoot }) {
                bookmark = existing
            } else {
                let created = RepositoryBookmark(path: wcRoot)
                bookmarks.append(created)
                repoInfos[created.id] = info
                saveBookmarks()
                bookmark = created
            }

            selectedBookmarkID = bookmark.id
            await refreshActiveRepository()

            let standardized = (path as NSString).standardizingPath
            if standardized == wcRoot {
                return (bookmark, nil)
            }
            let prefix = wcRoot.hasSuffix("/") ? wcRoot : wcRoot + "/"
            if standardized.hasPrefix(prefix) {
                return (bookmark, String(standardized.dropFirst(prefix.count)))
            }
            return (bookmark, nil)
        } catch let err as SVNError where err.isUpgradeRequired {
            pendingUpgradePath = probeDir
            return nil
        } catch {
            errorMessage = "所选路径不在有效的 SVN 工作副本内：\n\(path)"
            return nil
        }
    }

    private func relativePaths(for fullPaths: [String], under wcRoot: String) -> [String] {
        let prefix = wcRoot.hasSuffix("/") ? wcRoot : wcRoot + "/"
        return fullPaths.compactMap { raw in
            let std = (raw as NSString).standardizingPath
            if std == wcRoot { return "." }
            if std.hasPrefix(prefix) {
                return String(std.dropFirst(prefix.count))
            }
            return nil
        }
    }

    func handleFinderOpen(paths: [String]) async {
        guard let first = paths.first,
              let resolved = await ensureRepositoryForFinder(path: first) else { return }
        activeTab = .changes
        if let rel = resolved.relativePath {
            if statusItems.contains(where: { $0.path == rel }) {
                await loadDiff(for: rel)
            } else {
                fileSearchQuery = (rel as NSString).lastPathComponent
            }
        }
    }

    func handleFinderUpdate(paths: [String]) async {
        guard let first = paths.first,
              await ensureRepositoryForFinder(path: first) != nil else { return }
        await updateActiveRepository()
    }

    func handleFinderCommit(paths: [String]) async {
        guard let first = paths.first,
              let resolved = await ensureRepositoryForFinder(path: first) else { return }
        activeTab = .changes
        let rels = relativePaths(for: paths, under: resolved.repo.path)
        if rels.contains(".") {
            selectAllFiltered()
        } else {
            let matching = statusItems.filter { item in
                rels.contains { rel in
                    item.path == rel || item.path.hasPrefix(rel + "/")
                }
            }
            if !matching.isEmpty {
                checkedPaths = Set(matching.map(\.path))
                await loadDiff(for: matching[0].path)
            } else {
                showToast("所选路径当前没有未提交的变更")
            }
        }
    }

    func handleFinderRevert(paths: [String]) async {
        guard let first = paths.first,
              let resolved = await ensureRepositoryForFinder(path: first) else { return }
        activeTab = .changes
        let rels = relativePaths(for: paths, under: resolved.repo.path)
        let matching: [String]
        if rels.contains(".") {
            matching = statusItems.map(\.path)
        } else {
            matching = statusItems.filter { item in
                rels.contains { rel in
                    item.path == rel || item.path.hasPrefix(rel + "/")
                }
            }.map(\.path)
        }
        if matching.isEmpty {
            showToast("所选路径没有可还原的修改")
        } else {
            pendingFinderRevertPaths = matching
        }
    }

    func handleFinderLog(paths: [String]) async {
        guard let first = paths.first,
              let resolved = await ensureRepositoryForFinder(path: first) else { return }
        activeTab = .history
        if let rel = resolved.relativePath {
            logSearchQuery = (rel as NSString).lastPathComponent
        } else {
            logSearchQuery = ""
        }
        await refreshLogs(promptAuthOnFailure: true)
    }

    func handleFinderSwitch(paths: [String]) async {
        guard let first = paths.first,
              await ensureRepositoryForFinder(path: first) != nil else { return }
        showSwitchBranchSheet = true
    }

    func handleFinderCleanup(paths: [String]) async {
        guard let first = paths.first,
              await ensureRepositoryForFinder(path: first) != nil else { return }
        await cleanupActiveRepository()
    }

    func handleActionURL(_ url: URL) async {
        guard url.scheme == "bunnysvn",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = components.queryItems ?? []
        let cmd = items.first(where: { $0.name == "cmd" })?.value ?? "open"
        let paths = items.filter { $0.name == "path" }.compactMap(\.value)
        guard !paths.isEmpty else { return }

        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        }

        switch cmd {
        case "update": await handleFinderUpdate(paths: paths)
        case "commit": await handleFinderCommit(paths: paths)
        case "revert": await handleFinderRevert(paths: paths)
        case "log": await handleFinderLog(paths: paths)
        case "switch": await handleFinderSwitch(paths: paths)
        case "cleanup": await handleFinderCleanup(paths: paths)
        default: await handleFinderOpen(paths: paths)
        }
    }
}
