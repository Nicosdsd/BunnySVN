import AppKit
import SVNCore
import SwiftUI

struct AuthSheet: View {
    let request: PendingAuthRequest
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var password = ""
    @State private var saveToKeychain = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "lock.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SVN 服务器认证")
                        .font(.headline)
                    Text(request.hostKey)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            Text(request.message)
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("用户名")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("输入 SVN 用户名", text: $username)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("密码")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                SecureField("输入密码", text: $password)
                    .textFieldStyle(.roundedBorder)
            }

            Toggle("保存到 macOS 钥匙串（下次自动登录）", isOn: $saveToKeychain)
                .toggleStyle(.checkbox)

            HStack {
                Spacer()
                Button("取消") {
                    store.pendingAuthRequest = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("登录") {
                    let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
                    let p = password
                    let host = request.hostKey
                    let save = saveToKeychain
                    dismiss()
                    Task {
                        await store.submitAuth(hostKey: host, username: u, password: p, saveToKeychain: save)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            username = request.suggestedUsername
        }
    }
}

struct CheckoutSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var kind: VCSKind = .svn
    @State private var url = ""
    @State private var destinationPath = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(kind == .git ? "克隆 Git 仓库 (Clone)" : "检出 SVN 仓库 (Checkout)")
                    .font(.title3.bold())
                Spacer()
                Picker("", selection: $kind) {
                    Text("SVN").tag(VCSKind.svn)
                    Text("Git").tag(VCSKind.git)
                }
                .pickerStyle(.segmented)
                .frame(width: 130)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("仓库 URL")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField(
                    kind == .git ? "https://github.com/user/repo.git" : "http://svn.example.com/repo/trunk",
                    text: $url
                )
                .textFieldStyle(.roundedBorder)
                .onChange(of: url) { _, newValue in
                    let lower = newValue.lowercased()
                    if lower.hasSuffix(".git") || lower.hasPrefix("git@") || lower.contains("github.com") || lower.contains("gitlab") || lower.contains("ghe.com") {
                        kind = .git
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("本地目录")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("/Users/.../MyProject", text: $destinationPath)
                        .textFieldStyle(.roundedBorder)
                    Button("选择...") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let selected = panel.url {
                            var repoName = URL(string: url)?.lastPathComponent ?? ""
                            if repoName.hasSuffix(".git") {
                                repoName = String(repoName.dropLast(4))
                            }
                            if !repoName.isEmpty && repoName != "/" {
                                destinationPath = selected.appendingPathComponent(repoName).path
                            } else {
                                destinationPath = selected.path
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(kind == .git ? "开始 Clone" : "开始 Checkout") {
                    Task {
                        let ok = await store.checkoutOrCloneRepository(kind: kind, url: url, destinationPath: destinationPath)
                        if ok { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || destinationPath.trimmingCharacters(in: .whitespaces).isEmpty || store.isBusy)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .padding(20)
        .frame(width: 480)
    }
}

struct SettingsSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var draftSVNPath = ""
    @State private var draftGitPath = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("设置")
                .font(.title3.bold())

            VStack(alignment: .leading, spacing: 6) {
                Text("SVN 可执行文件路径")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack {
                    TextField("/opt/homebrew/bin/svn", text: $draftSVNPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))

                    Button("自动探测") {
                        if let detected = SVNClient.detectSVNExecutable() {
                            draftSVNPath = detected
                        }
                    }
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(store.svnVersion.hasPrefix("svn ") ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(store.svnVersion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Git 可执行文件路径")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack {
                    TextField("/usr/bin/git", text: $draftGitPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))

                    Button("自动探测") {
                        if let detected = GitClient.detectGitExecutable() {
                            draftGitPath = detected
                        }
                    }
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(store.gitVersion.hasPrefix("git ") ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(store.gitVersion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Finder 右键菜单扩展")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("启用后可在访达右键直接显示 BunnyTree 菜单（同时支持 SVN & Git）")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button("一键启用") {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
                    proc.arguments = ["-e", "use", "-i", "com.bunnylab.BunnyTree.FinderSync"]
                    try? proc.run()
                    proc.waitUntilExit()
                    store.showToast("已请求启用 Finder 右键扩展")
                }
                .controlSize(.small)
            }

            HStack {
                Text("SVN 钥匙串凭据")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("清除已保存的账号密码", role: .destructive) {
                    store.clearAllSavedCredentials()
                }
                .controlSize(.small)
            }

            HStack {
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    store.updateToolPaths(svn: draftSVNPath, git: draftGitPath)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            draftSVNPath = store.svnPath
            draftGitPath = store.gitPath
        }
    }
}

struct SwitchBranchSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var targetBranch = ""
    @State private var newBranchName = ""
    @State private var searchQuery = ""
    @State private var ignoreAncestry = false

    private var isGit: Bool { store.activeKind == .git }

    private var repoRoot: String {
        store.activeRepoInfo?.repositoryRoot.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
    }

    private var filteredBranches: [String] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.availableBranches }
        return store.availableBranches.filter { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isGit ? "切换 / 新建 Git 分支" : "切换 SVN 分支 (svn switch)")
                    .font(.title3.bold())
                Spacer()
                if let current = store.activeRepoInfo?.branchDisplayName {
                    Text("当前：\(current)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索分支...", text: $searchQuery)
                    .textFieldStyle(.plain)
                if store.isLoadingBranches {
                    ProgressView().controlSize(.mini)
                } else {
                    Button {
                        Task { await store.loadAvailableBranches() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("重新获取分支列表")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))

            List(filteredBranches, id: \.self, selection: $targetBranch) { item in
                let display = isGit ? item : displayName(for: item)
                let isCurrent = isGit ? (item == store.activeRepoInfo?.branchDisplayName) : (item == store.activeRepoInfo?.url)
                HStack(spacing: 8) {
                    Image(systemName: display.hasPrefix("tags/") ? "tag" : "arrow.triangle.branch")
                        .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                        .font(.caption)
                    Text(display)
                        .font(.system(size: 12.5, weight: isCurrent ? .semibold : .regular, design: .monospaced))
                    Spacer()
                    if isCurrent {
                        Text("当前")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .tag(item)
                .contentShape(Rectangle())
                .onTapGesture {
                    targetBranch = item
                }
            }
            .listStyle(.bordered)
            .frame(height: 220)

            if isGit {
                HStack(spacing: 8) {
                    TextField("新建分支名（例如 feature/foo）...", text: $newBranchName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("新建并切换") {
                        let name = newBranchName
                        Task {
                            let ok = await store.createGitBranch(name: name)
                            if ok { dismiss() }
                        }
                    }
                    .disabled(newBranchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isBusy)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("目标 URL（可直接编辑或粘贴任意分支地址）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("http://...", text: $targetBranch)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }

                Toggle("忽略祖先关系 (--ignore-ancestry)", isOn: $ignoreAncestry)
                    .toggleStyle(.checkbox)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("切换分支") {
                    let target = targetBranch
                    let ignore = ignoreAncestry
                    Task {
                        let ok = await store.switchBranch(to: target, ignoreAncestry: ignore)
                        if ok { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    targetBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    (isGit ? targetBranch == store.activeRepoInfo?.branchDisplayName : targetBranch == store.activeRepoInfo?.url) ||
                    store.isBusy
                )
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            targetBranch = isGit ? (store.activeRepoInfo?.branchDisplayName ?? "") : (store.activeRepoInfo?.url ?? "")
            Task { await store.loadAvailableBranches() }
        }
    }

    private func displayName(for fullURL: String) -> String {
        if !repoRoot.isEmpty, fullURL.hasPrefix(repoRoot + "/") {
            return String(fullURL.dropFirst(repoRoot.count + 1))
        }
        return fullURL
    }
}
