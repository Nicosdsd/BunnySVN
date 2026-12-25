import SVNCore
import SwiftUI

struct HistoryView: View {
    @Bindable var store: AppStore

    private var selectedLog: SVNLogEntry? {
        guard let id = store.focusedLogID else { return nil }
        return store.logEntries.first { $0.id == id }
    }

    var body: some View {
        HSplitView {
            logListPanel
                .frame(minWidth: 290, idealWidth: 350, maxWidth: 460)

            if let entry = selectedLog {
                VSplitView {
                    commitDetailPanel(entry)
                        .frame(minHeight: 145, idealHeight: 210, maxHeight: 320)

                    DiffViewer(
                        title: store.focusedLogChangedPath.map { "\(entry.shortID) · \($0)" } ?? "\(entry.shortID) 完整变更",
                        diff: store.historyDiff,
                        isLoading: store.isLoadingHistoryDiff,
                        mode: $store.diffViewMode
                    )
                    .frame(minHeight: 220)
                }
            } else {
                ContentUnavailableView(
                    "选择一条提交记录",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("点击左侧日志条目查看改动文件与代码差异。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if store.logEntries.isEmpty && !store.isLoadingLogs {
                Task { await store.refreshLogs(promptAuthOnFailure: true) }
            } else if let id = store.focusedLogID, store.historyDiff.lines.isEmpty && !store.isLoadingHistoryDiff {
                Task { await store.loadHistoryDiff(commitID: id, relativePath: store.focusedLogChangedPath) }
            }
        }
    }

    private var logListPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索日志 / 作者 / 版本号...", text: $store.logSearchQuery)
                    .textFieldStyle(.plain)
                if !store.logSearchQuery.isEmpty {
                    Button {
                        store.logSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            if store.isLoadingLogs && store.logEntries.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在拉取提交历史...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = store.logErrorMessage, store.logEntries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    Button("重新连接 / 登录") {
                        Task { await store.refreshLogs(promptAuthOnFailure: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: Binding(
                    get: { store.focusedLogID },
                    set: { newID in
                        if let newID {
                            Task { await store.loadHistoryDiff(commitID: newID, relativePath: nil) }
                        }
                    }
                )) {
                    ForEach(store.filteredLogEntries) { entry in
                        LogEntryRow(entry: entry)
                            .tag(entry.id)
                    }

                    if store.logEntries.count >= store.logLimit {
                        HStack {
                            Spacer()
                            Button("加载更多...") {
                                Task { await store.loadMoreLogs() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func commitDetailPanel(_ entry: SVNLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.shortID)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(Color.accentColor)

                Text(entry.author)
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                if let date = entry.date {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(entry.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(无提交说明)" : entry.message)
                .font(.system(size: 12.5))
                .textSelection(.enabled)
                .lineLimit(4)

            Divider()

            HStack {
                Text("改动文件 (\(entry.changedPaths.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if store.focusedLogChangedPath != nil {
                    Button("查看整次提交 Diff") {
                        Task { await store.loadHistoryDiff(commitID: entry.id, relativePath: nil) }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            List(entry.changedPaths) { changed in
                Button {
                    Task { await store.loadHistoryDiff(commitID: entry.id, relativePath: changed.path) }
                } label: {
                    HStack(spacing: 8) {
                        StatusBadge(action: changed.action)
                        Text(changed.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if store.focusedLogChangedPath == changed.path {
                            Image(systemName: "eye.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct LogEntryRow: View {
    let entry: SVNLogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(entry.shortID)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.accentColor)
                Text(entry.author)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if let date = entry.date {
                    Text(date, style: .relative)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }

            Text(entry.titleLine)
                .font(.system(size: 12.5))
                .lineLimit(2)

            if !entry.changedPaths.isEmpty {
                Text("\(entry.changedPaths.count) 个文件变更")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 3)
    }
}
