import AppKit
import SVNCore
import SwiftUI

struct ChangesView: View {
    @Bindable var store: AppStore
    @State private var pendingRevertPaths: [String] = []
    @State private var showRevertConfirm = false

    var body: some View {
        HSplitView {
            fileListPanel
                .frame(minWidth: 260, idealWidth: 320, maxWidth: 440)

            VSplitView {
                DiffViewer(
                    title: store.focusedFilePath ?? "",
                    diff: store.currentDiff,
                    isLoading: store.isLoadingDiff,
                    mode: $store.diffViewMode
                )
                .frame(minHeight: 220)

                commitComposerPanel
                    .frame(minHeight: 135, idealHeight: 160, maxHeight: 240)
            }
        }
        .confirmationDialog(
            "确定要还原选中的 \(pendingRevertPaths.count) 项更改吗？",
            isPresented: $showRevertConfirm,
            titleVisibility: .visible
        ) {
            Button("还原更改（未纳入版本的文件将移至废纸篓）", role: .destructive) {
                let paths = pendingRevertPaths
                Task { await store.revertFiles(paths) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var fileListPanel: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索变更文件...", text: $store.fileSearchQuery)
                        .textFieldStyle(.plain)
                    if !store.fileSearchQuery.isEmpty {
                        Button {
                            store.fileSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))

                HStack {
                    Text("\(store.checkedPaths.count) / \(store.filteredStatusItems.count) 已选")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button("全选") { store.selectAllFiltered() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    Text("·").foregroundStyle(.quaternary)
                    Button("全不选") { store.deselectAllFiltered() }
                        .buttonStyle(.borderless)
                        .font(.caption)

                    if !store.checkedPaths.isEmpty {
                        Text("·").foregroundStyle(.quaternary)
                        Button("还原已选") {
                            pendingRevertPaths = Array(store.checkedPaths)
                            showRevertConfirm = true
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.red)
                    }
                }
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            if store.filteredStatusItems.isEmpty {
                ContentUnavailableView(
                    store.statusItems.isEmpty ? "工作副本干净" : "无匹配文件",
                    systemImage: store.statusItems.isEmpty ? "checkmark.seal" : "magnifyingglass",
                    description: Text(store.statusItems.isEmpty ? "当前没有未提交的本地修改。" : "尝试更换搜索关键词。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.filteredStatusItems, selection: Binding(
                    get: { store.focusedFilePath },
                    set: { newPath in
                        if let newPath {
                            Task { await store.loadDiff(for: newPath) }
                        }
                    }
                )) { item in
                    FileStatusRow(
                        item: item,
                        isChecked: store.checkedPaths.contains(item.path),
                        onToggleCheck: { store.toggleCheck(item.path) }
                    )
                    .tag(item.path)
                    .contextMenu {
                        fileContextMenu(for: item)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    @ViewBuilder
    private func fileContextMenu(for item: SVNStatusItem) -> some View {
        if item.effectiveStatus == .unversioned {
            Button(store.activeKind == .git ? "暂存此文件 (git add)" : "加入版本控制 (svn add)") {
                Task { await store.addFiles([item.path]) }
            }
            Button(store.activeKind == .git ? "添加到 .gitignore" : "忽略此文件 (svn:ignore)") {
                Task { await store.ignoreItem(item) }
            }
            Divider()
        }

        if item.effectiveStatus == .conflicted {
            Menu("解决冲突") {
                ForEach(SVNConflictResolution.allCases, id: \.self) { option in
                    Button(option.displayName) {
                        Task { await store.resolveConflicts(paths: [item.path], accept: option) }
                    }
                }
            }
            Divider()
        }

        Button("还原此文件更改", role: .destructive) {
            pendingRevertPaths = [item.path]
            showRevertConfirm = true
        }

        Divider()

        Button("在 Finder 中显示") {
            if let repoPath = store.selectedBookmark?.path {
                let full = (repoPath as NSString).appendingPathComponent(item.path)
                store.openInFinder(path: full)
            }
        }

        Button("复制相对路径") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.path, forType: .string)
            store.showToast("已复制路径")
        }
    }

    private var commitComposerPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $store.commitMessage)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                .overlay(alignment: .topLeading) {
                    if store.commitMessage.isEmpty {
                        Text("输入提交说明...")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }

            HStack {
                let checkedCount = store.checkedPaths.count
                let unversionedChecked = store.statusItems.filter {
                    store.checkedPaths.contains($0.path) && $0.effectiveStatus == .unversioned
                }.count

                if store.activeKind == .git {
                    Toggle("提交后自动 Push", isOn: $store.autoPushAfterGitCommit)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.caption)
                } else if unversionedChecked > 0 {
                    Text("提交时将自动 add \(unversionedChecked) 个新文件")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("⌘↩ 提交")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Button {
                    Task { await store.commitSelected() }
                } label: {
                    let actionTitle = (store.activeKind == .git && store.autoPushAfterGitCommit) ? "提交并 Push" : "提交"
                    Label("\(actionTitle) (\(checkedCount))", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(checkedCount == 0 || store.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isBusy)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct FileStatusRow: View {
    let item: SVNStatusItem
    let isChecked: Bool
    let onToggleCheck: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggleCheck) {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isChecked ? Color.accentColor : .secondary)
                    .font(.system(size: 14))
            }
            .buttonStyle(.plain)

            StatusBadge(status: item.effectiveStatus)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if item.directoryPath != "." {
                    Text(item.directoryPath)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.vertical, 2)
    }
}
