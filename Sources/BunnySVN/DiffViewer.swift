import SVNCore
import SwiftUI

struct DiffViewer: View {
    let title: String
    let diff: ParsedDiff
    let isLoading: Bool
    @Binding var mode: DiffViewMode

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            contentBody
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .foregroundStyle(.secondary)
            Text(title.isEmpty ? "未选择文件" : title)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)

            if diff.additions > 0 || diff.deletions > 0 {
                HStack(spacing: 6) {
                    if diff.additions > 0 {
                        Text("+\(diff.additions)")
                            .foregroundStyle(.green)
                    }
                    if diff.deletions > 0 {
                        Text("-\(diff.deletions)")
                            .foregroundStyle(.red)
                    }
                }
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary.opacity(0.5), in: Capsule())
            }

            Spacer()

            Picker("", selection: $mode) {
                ForEach(DiffViewMode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var contentBody: some View {
        if isLoading {
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在加载差异...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if diff.isBinary {
            ContentUnavailableView(
                "二进制或超大文件",
                systemImage: "doc.zipper",
                description: Text("无法直接以文本形式预览差异，可在 Finder 中查看原文件。")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if diff.lines.isEmpty {
            ContentUnavailableView(
                "暂无文本差异",
                systemImage: "checkmark.circle",
                description: Text("选择一个已修改的文件或提交记录查看代码对比。")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch mode {
            case .unified:
                unifiedView
            case .sideBySide:
                sideBySideView
            }
        }
    }

    private var unifiedView: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(diff.lines) { line in
                    UnifiedDiffLineRow(line: line)
                }
            }
            .frame(minWidth: 680, alignment: .leading)
            .textSelection(.enabled)
        }
    }

    private var sideBySideView: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(diff.sideBySideRows) { row in
                    if row.isHeader {
                        Text(row.headerText ?? "")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.accentColor.opacity(0.08))
                    } else {
                        HStack(spacing: 0) {
                            SideDiffCell(line: row.left, isRight: false)
                            Divider()
                            SideDiffCell(line: row.right, isRight: true)
                        }
                    }
                }
            }
            .frame(minWidth: 880, alignment: .leading)
            .textSelection(.enabled)
        }
    }
}

private struct UnifiedDiffLineRow: View {
    let line: DiffLine

    var body: some View {
        HStack(spacing: 0) {
            if line.kind == .fileHeader || line.kind == .hunkHeader || line.kind == .note {
                Text(line.text)
                    .font(.system(size: 11.5, weight: line.kind == .fileHeader ? .semibold : .regular, design: .monospaced))
                    .foregroundStyle(line.kind == .hunkHeader ? Color.accentColor : .secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(line.oldLineNumber.map(String.init) ?? "")
                    .frame(width: 44, alignment: .trailing)
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 6)

                Text(line.newLineNumber.map(String.init) ?? "")
                    .frame(width: 44, alignment: .trailing)
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 8)

                Text(prefixSymbol)
                    .frame(width: 14, alignment: .center)
                    .foregroundStyle(prefixColor)

                Text(line.text)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 12)
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.vertical, 1)
        .background(rowBackground)
    }

    private var prefixSymbol: String {
        switch line.kind {
        case .addition: return "+"
        case .deletion: return "-"
        default: return " "
        }
    }

    private var prefixColor: Color {
        switch line.kind {
        case .addition: return .green
        case .deletion: return .red
        default: return .secondary
        }
    }

    private var rowBackground: Color {
        switch line.kind {
        case .addition: return Color.green.opacity(0.13)
        case .deletion: return Color.red.opacity(0.13)
        case .hunkHeader: return Color.accentColor.opacity(0.08)
        case .fileHeader: return Color(nsColor: .controlBackgroundColor)
        default: return .clear
        }
    }
}

private struct SideDiffCell: View {
    let line: DiffLine?
    let isRight: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(lineNumberText)
                .frame(width: 42, alignment: .trailing)
                .foregroundStyle(.tertiary)
                .padding(.trailing, 8)

            Text(line?.text ?? "")
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 8)
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.vertical, 1)
        .frame(minWidth: 430, maxWidth: .infinity, alignment: .leading)
        .background(backgroundColor)
    }

    private var lineNumberText: String {
        guard let line else { return "" }
        let num = isRight ? line.newLineNumber : line.oldLineNumber
        return num.map(String.init) ?? ""
    }

    private var backgroundColor: Color {
        guard let line else { return Color.secondary.opacity(0.04) }
        switch line.kind {
        case .addition: return Color.green.opacity(0.13)
        case .deletion: return Color.red.opacity(0.13)
        default: return .clear
        }
    }
}
