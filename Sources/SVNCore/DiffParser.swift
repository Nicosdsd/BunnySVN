import Foundation

public enum DiffLineKind: Sendable, Hashable {
    case fileHeader
    case hunkHeader
    case addition
    case deletion
    case context
    case note
}

public struct DiffLine: Identifiable, Sendable, Hashable {
    public let id: Int
    public let kind: DiffLineKind
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let text: String

    public init(id: Int, kind: DiffLineKind, oldLineNumber: Int?, newLineNumber: Int?, text: String) {
        self.id = id
        self.kind = kind
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.text = text
    }
}

public struct SideBySideDiffRow: Identifiable, Sendable, Hashable {
    public let id: Int
    public let left: DiffLine?
    public let right: DiffLine?
    public let isHeader: Bool
    public let headerText: String?

    public init(id: Int, left: DiffLine?, right: DiffLine?, isHeader: Bool = false, headerText: String? = nil) {
        self.id = id
        self.left = left
        self.right = right
        self.isHeader = isHeader
        self.headerText = headerText
    }
}

public struct ParsedDiff: Sendable, Hashable {
    public let lines: [DiffLine]
    public let sideBySideRows: [SideBySideDiffRow]
    public let additions: Int
    public let deletions: Int
    public let isBinary: Bool

    public init(
        lines: [DiffLine],
        sideBySideRows: [SideBySideDiffRow],
        additions: Int,
        deletions: Int,
        isBinary: Bool
    ) {
        self.lines = lines
        self.sideBySideRows = sideBySideRows
        self.additions = additions
        self.deletions = deletions
        self.isBinary = isBinary
    }

    public static let empty = ParsedDiff(lines: [], sideBySideRows: [], additions: 0, deletions: 0, isBinary: false)
}

public enum DiffParser {
    private static let hunkRegex = try! NSRegularExpression(
        pattern: #"^@@\s+-(\d+)(?:,\d+)?\s+\+(\d+)(?:,\d+)?\s+@@"#
    )

    public static func parse(_ rawDiff: String) -> ParsedDiff {
        if rawDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .empty
        }

        let rawLines = rawDiff.components(separatedBy: .newlines)
        var parsedLines: [DiffLine] = []
        parsedLines.reserveCapacity(rawLines.count)

        var oldLine = 0
        var newLine = 0
        var additions = 0
        var deletions = 0
        var isBinary = false
        var lineId = 0

        for raw in rawLines {
            if raw.hasPrefix("Cannot display: file marked as a binary type.") ||
                raw.hasPrefix("Binary files ") {
                isBinary = true
            }

            if raw.hasPrefix("Index: ") ||
                raw.hasPrefix("diff --git ") ||
                raw.hasPrefix("index ") ||
                raw.hasPrefix("new file mode ") ||
                raw.hasPrefix("deleted file mode ") ||
                raw.hasPrefix("old mode ") ||
                raw.hasPrefix("new mode ") ||
                raw.hasPrefix("rename from ") ||
                raw.hasPrefix("rename to ") ||
                raw.hasPrefix("similarity index ") ||
                raw.hasPrefix("===================================================================") ||
                raw.hasPrefix("--- ") ||
                raw.hasPrefix("+++ ") ||
                raw.hasPrefix("Property changes on:") ||
                raw.hasPrefix("___________________________________________________________________") {
                parsedLines.append(DiffLine(id: lineId, kind: .fileHeader, oldLineNumber: nil, newLineNumber: nil, text: raw))
            } else if raw.hasPrefix("@@") {
                let ns = raw as NSString
                let range = NSRange(location: 0, length: ns.length)
                if let match = hunkRegex.firstMatch(in: raw, range: range), match.numberOfRanges >= 3 {
                    oldLine = Int(ns.substring(with: match.range(at: 1))) ?? 0
                    newLine = Int(ns.substring(with: match.range(at: 2))) ?? 0
                }
                parsedLines.append(DiffLine(id: lineId, kind: .hunkHeader, oldLineNumber: nil, newLineNumber: nil, text: raw))
            } else if raw.hasPrefix("+") {
                additions += 1
                let content = String(raw.dropFirst())
                parsedLines.append(DiffLine(id: lineId, kind: .addition, oldLineNumber: nil, newLineNumber: newLine, text: content))
                newLine += 1
            } else if raw.hasPrefix("-") {
                deletions += 1
                let content = String(raw.dropFirst())
                parsedLines.append(DiffLine(id: lineId, kind: .deletion, oldLineNumber: oldLine, newLineNumber: nil, text: content))
                oldLine += 1
            } else if raw.hasPrefix(" ") {
                let content = String(raw.dropFirst())
                parsedLines.append(DiffLine(id: lineId, kind: .context, oldLineNumber: oldLine, newLineNumber: newLine, text: content))
                oldLine += 1
                newLine += 1
            } else if raw.hasPrefix("\\ ") {
                parsedLines.append(DiffLine(id: lineId, kind: .note, oldLineNumber: nil, newLineNumber: nil, text: raw))
            } else if !raw.isEmpty {
                parsedLines.append(DiffLine(id: lineId, kind: .note, oldLineNumber: nil, newLineNumber: nil, text: raw))
            }

            lineId += 1
        }

        let sideRows = buildSideBySide(from: parsedLines)
        return ParsedDiff(
            lines: parsedLines,
            sideBySideRows: sideRows,
            additions: additions,
            deletions: deletions,
            isBinary: isBinary
        )
    }

    public static func fromNewFileContent(_ content: String, fileName: String) -> ParsedDiff {
        let rawLines = content.components(separatedBy: .newlines)
        var parsedLines: [DiffLine] = [
            DiffLine(id: 0, kind: .fileHeader, oldLineNumber: nil, newLineNumber: nil, text: "新文件预览: \(fileName)")
        ]
        var sideRows: [SideBySideDiffRow] = [
            SideBySideDiffRow(id: 0, left: nil, right: nil, isHeader: true, headerText: "新文件预览: \(fileName)")
        ]

        for (idx, line) in rawLines.enumerated() {
            let diffLine = DiffLine(id: idx + 1, kind: .addition, oldLineNumber: nil, newLineNumber: idx + 1, text: line)
            parsedLines.append(diffLine)
            sideRows.append(SideBySideDiffRow(id: idx + 1, left: nil, right: diffLine))
        }

        return ParsedDiff(
            lines: parsedLines,
            sideBySideRows: sideRows,
            additions: rawLines.count,
            deletions: 0,
            isBinary: false
        )
    }

    private static func buildSideBySide(from lines: [DiffLine]) -> [SideBySideDiffRow] {
        var rows: [SideBySideDiffRow] = []
        var rowId = 0
        var i = 0

        while i < lines.count {
            let line = lines[i]
            switch line.kind {
            case .fileHeader, .hunkHeader, .note:
                rows.append(SideBySideDiffRow(id: rowId, left: nil, right: nil, isHeader: true, headerText: line.text))
                rowId += 1
                i += 1
            case .context:
                rows.append(SideBySideDiffRow(id: rowId, left: line, right: line))
                rowId += 1
                i += 1
            case .deletion, .addition:
                var dels: [DiffLine] = []
                var adds: [DiffLine] = []
                while i < lines.count && lines[i].kind == .deletion {
                    dels.append(lines[i])
                    i += 1
                }
                while i < lines.count && lines[i].kind == .addition {
                    adds.append(lines[i])
                    i += 1
                }
                let pairCount = max(dels.count, adds.count)
                for p in 0..<pairCount {
                    let left = p < dels.count ? dels[p] : nil
                    let right = p < adds.count ? adds[p] : nil
                    rows.append(SideBySideDiffRow(id: rowId, left: left, right: right))
                    rowId += 1
                }
            }
        }
        return rows
    }
}
