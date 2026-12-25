import AppKit
import SVNCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct BunnyTreeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup("BunnyTree") {
            MainContentView(store: store)
                .frame(minWidth: 920, minHeight: 600)
                .onAppear {
                    appDelegate.attach(store: store)
                }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .newItem) {
                Button("添加本地仓库 (SVN / Git)...") {
                    pickAndAddRepository(store: store)
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Checkout / Clone 远程仓库...") {
                    store.showCheckoutSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandMenu("仓库操作") {
                Button("刷新当前仓库") {
                    Task { await store.refreshActiveRepository() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(store.activeKind == .git ? "Pull 当前仓库" : "Update 当前仓库") {
                    Task { await store.updateActiveRepository() }
                }
                .keyboardShortcut("u", modifiers: .command)

                if store.activeKind == .git {
                    Button("Push 当前仓库") {
                        Task { await store.pushActiveRepository() }
                    }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                } else {
                    Button("Cleanup 当前仓库") {
                        Task { await store.cleanupActiveRepository() }
                    }
                }

                Button("全部更新 (Update / Pull All)") {
                    Task { await store.updateAllRepositories() }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])

                Button("切换分支...") {
                    store.showSwitchBranchSheet = true
                }
                .keyboardShortcut("b", modifiers: .command)

                Divider()

                Button("变更") { store.activeTab = .changes }
                    .keyboardShortcut("1", modifiers: .command)
                Button("历史") { store.activeTab = .history }
                    .keyboardShortcut("2", modifiers: .command)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var servicesProvider: FinderServicesProvider?
    private weak var store: AppStore?
    private var pendingURLs: [URL] = []

    func attach(store: AppStore) {
        guard self.store == nil else { return }
        self.store = store
        let provider = FinderServicesProvider(store: store)
        self.servicesProvider = provider
        NSApp.servicesProvider = provider
        NSUpdateDynamicServices()

        if !pendingURLs.isEmpty {
            let queued = pendingURLs
            pendingURLs.removeAll()
            handleIncomingURLs(queued)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if store == nil {
            pendingURLs.append(contentsOf: urls)
            return
        }
        handleIncomingURLs(urls)
    }

    private func handleIncomingURLs(_ urls: [URL]) {
        guard let store else { return }
        for url in urls {
            if url.scheme == "bunnytree" || url.scheme == "bunnysvn" {
                Task { await store.handleActionURL(url) }
            } else if url.isFileURL {
                Task { await store.handleFinderOpen(paths: [url.path]) }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct MainContentView: View {
    @Bindable var store: AppStore
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            sidebarView
                .navigationSplitViewColumnWidth(min: 205, ideal: 235, max: 295)
        } detail: {
            detailContainer
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                if let info = store.activeRepoInfo {
                    Button {
                        store.showSwitchBranchSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.branch")
                                .foregroundStyle(info.kind == .git ? .orange : Color.accentColor)
                            Text(info.branchDisplayName)
                                .font(.system(size: 12, weight: .medium))
                            Text(info.revisionDisplay)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                            if info.kind == .git && (info.aheadCount > 0 || info.behindCount > 0) {
                                Text("\(info.aheadCount > 0 ? "↑\(info.aheadCount)" : "")\(info.behindCount > 0 ? " ↓\(info.behindCount)" : "")".trimmingCharacters(in: .whitespaces))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.orange)
                            }
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                    .help("点击切换分支 (⌘B)")
                }
            }

            ToolbarItem(placement: .principal) {
                if store.selectedBookmark != nil {
                    Picker("", selection: $store.activeTab) {
                        ForEach(WorkspaceTab.allCases) { tab in
                            Label(tab.rawValue, systemImage: tab.systemImage).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if let repo = store.selectedBookmark {
                    Button {
                        Task { await store.updateActiveRepository() }
                    } label: {
                        Label(repo.kind == .git ? "Pull" : "Update", systemImage: "arrow.down.circle")
                    }
                    .help(repo.kind == .git ? "拉取远程更新 (⌘U)" : "更新当前仓库 (⌘U)")
                    .disabled(store.isBusy)

                    if repo.kind == .git {
                        Button {
                            Task { await store.pushActiveRepository() }
                        } label: {
                            let ahead = store.activeRepoInfo?.aheadCount ?? 0
                            Label(ahead > 0 ? "Push (\(ahead))" : "Push", systemImage: "arrow.up.circle")
                        }
                        .help("推送本地提交到远程 (⌘⇧P)")
                        .disabled(store.isBusy)
                    } else {
                        Button {
                            Task { await store.cleanupActiveRepository() }
                        } label: {
                            Label("Cleanup", systemImage: "wrench")
                        }
                        .help("执行 svn cleanup")
                        .disabled(store.isBusy)
                    }

                    Button {
                        Task { await store.refreshActiveRepository() }
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .help("刷新当前仓库 (⌘R)")
                    .disabled(store.isBusy)

                    Button {
                        store.openInFinder(path: repo.path)
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .help("在 Finder 中打开")
                }

                Button {
                    store.showSettingsSheet = true
                } label: {
                    Label("设置", systemImage: "gearshape")
                }
                .help("设置")
            }
        }
        .sheet(item: $store.pendingAuthRequest) { request in
            AuthSheet(request: request, store: store)
        }
        .sheet(isPresented: $store.showSwitchBranchSheet) {
            SwitchBranchSheet(store: store)
        }
        .sheet(isPresented: $store.showCheckoutSheet) {
            CheckoutSheet(store: store)
        }
        .sheet(isPresented: $store.showSettingsSheet) {
            SettingsSheet(store: store)
        }
        .alert("确认还原更改", isPresented: Binding(
            get: { store.pendingFinderRevertPaths != nil },
            set: { if !$0 { store.pendingFinderRevertPaths = nil } }
        )) {
            Button("还原（未纳入版本的文件将移至废纸篓）", role: .destructive) {
                if let paths = store.pendingFinderRevertPaths {
                    store.pendingFinderRevertPaths = nil
                    Task { await store.revertFiles(paths) }
                }
            }
            Button("取消", role: .cancel) { store.pendingFinderRevertPaths = nil }
        } message: {
            let count = store.pendingFinderRevertPaths?.count ?? 0
            Text("确定要还原从 Finder 选中的 \(count) 项更改吗？")
        }
        .alert("需要升级 SVN 工作副本格式", isPresented: Binding(
            get: { store.pendingUpgradePath != nil },
            set: { if !$0 { store.pendingUpgradePath = nil } }
        )) {
            Button("立即升级并添加") {
                if let path = store.pendingUpgradePath {
                    Task { await store.upgradeAndAddRepository(at: path) }
                }
            }
            Button("取消", role: .cancel) { store.pendingUpgradePath = nil }
        } message: {
            Text("目录 \(store.pendingUpgradePath ?? "") 是旧版 SVN（1.7）格式的工作副本，需执行一次 svn upgrade（纯本地元数据升级，不会改动代码文件）才能被新版 svn 1.15 读取。")
        }
        .alert("操作失败", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("确定", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var sidebarView: some View {
        VStack(spacing: 0) {
            List(selection: Binding(
                get: { store.selectedBookmarkID },
                set: { newId in
                    if let newId { store.selectRepository(newId) }
                }
            )) {
                Section("仓库列表 (\(store.bookmarks.count))") {
                    ForEach(store.bookmarks) { repo in
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(repo.kind == .git ? .orange : Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(repo.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    VCSKindBadge(kind: repo.kind)
                                }
                                if let info = store.repoInfos[repo.id] {
                                    Text("\(info.revisionDisplay) · \(info.branchDisplayName)")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            let count = store.changeCounts[repo.id] ?? 0
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.2), in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(repo.id)
                        .contextMenu {
                            Button(repo.kind == .git ? "Pull" : "Update") {
                                store.selectRepository(repo.id)
                                Task { await store.updateActiveRepository() }
                            }
                            if repo.kind == .git {
                                Button("Push") {
                                    store.selectRepository(repo.id)
                                    Task { await store.pushActiveRepository() }
                                }
                            }
                            Button("在 Finder 中显示") {
                                store.openInFinder(path: repo.path)
                            }
                            Divider()
                            Button("从列表移除", role: .destructive) {
                                store.removeRepository(repo.id)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .background(Color.accentColor.opacity(0.08))
                        .padding(6)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            await store.addRepository(at: url.path)
                        }
                    }
                }
                return true
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    pickAndAddRepository(store: store)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("添加本地 SVN 或 Git 仓库 (⌘O)")

                Button {
                    store.showCheckoutSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .buttonStyle(.borderless)
                .help("Checkout / Clone 远程仓库 (⌘⇧N)")

                Spacer()

                if store.bookmarks.count > 1 {
                    Button {
                        Task { await store.updateAllRepositories() }
                    } label: {
                        Label("全部更新", systemImage: "arrow.down.circle")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .disabled(store.isBusy)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var detailContainer: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if !store.switchedSubtrees.isEmpty, let info = store.activeRepoInfo {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("检测到子目录分支与根目录不一致：\(store.switchedSubtrees.joined(separator: ", "))")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Button("一键同步到 \(info.branchDisplayName)") {
                            Task { await store.syncSwitchedSubtrees() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                        .disabled(store.isBusy)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.12))
                    Divider()
                }

                if store.selectedBookmark == nil {
                    welcomeEmptyState
                } else {
                    switch store.activeTab {
                    case .changes:
                        ChangesView(store: store)
                    case .history:
                        HistoryView(store: store)
                    }
                }
            }

            if store.isBusy {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(store.busyMessage)
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .shadow(radius: 4)
                .padding(.bottom, 14)
            } else if let toast = store.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(toast)
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .shadow(radius: 4)
                .padding(.bottom, 14)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
        .animation(.easeInOut(duration: 0.2), value: store.isBusy)
    }

    private var welcomeEmptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)

            Text("BunnyTree")
                .font(.title2.bold())

            Text("轻量原生 macOS 版本管理工具 · 同屏管理 SVN & Git · 双模式 Diff · 历史记录")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    pickAndAddRepository(store: store)
                } label: {
                    Label("添加本地仓库", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    store.showCheckoutSheet = true
                } label: {
                    Label("Checkout / Clone", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Text("支持直接将任意 SVN 或 Git 文件夹拖入左侧边栏")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
private func pickAndAddRepository(store: AppStore) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    panel.message = "选择一个或多个本地 SVN / Git 仓库目录"
    if panel.runModal() == .OK {
        let urls = panel.urls
        Task {
            for url in urls {
                await store.addRepository(at: url.path)
            }
        }
    }
}
