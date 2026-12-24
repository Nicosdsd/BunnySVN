import Foundation

public enum SVNXMLParsers {
    public static func parseStatus(xmlData: Data) throws -> [SVNStatusItem] {
        let delegate = StatusParserDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? SVNError.parseFailure("无法解析 svn status XML 输出")
        }
        return delegate.items
    }

    public static func parseInfo(xmlData: Data) throws -> SVNRepoInfo {
        let delegate = InfoParserDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        guard parser.parse(), let info = delegate.buildInfo() else {
            throw parser.parserError ?? SVNError.parseFailure("无法解析 svn info XML 输出")
        }
        return info
    }

    public static func parseLog(xmlData: Data) throws -> [SVNLogEntry] {
        let delegate = LogParserDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? SVNError.parseFailure("无法解析 svn log XML 输出")
        }
        return delegate.entries
    }
}

private final class StatusParserDelegate: NSObject, XMLParserDelegate {
    var items: [SVNStatusItem] = []

    private var currentPath: String?
    private var currentItemStatus: SVNFileStatusKind = .normal
    private var currentPropsStatus: SVNFileStatusKind = .normal
    private var currentRevision: Int?
    private var currentTreeConflicted = false
    private var currentSwitched = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "entry":
            currentPath = attributeDict["path"]
            currentItemStatus = .normal
            currentPropsStatus = .normal
            currentRevision = nil
            currentTreeConflicted = false
            currentSwitched = false
        case "wc-status":
            if let item = attributeDict["item"] {
                currentItemStatus = SVNFileStatusKind.fromXML(item)
            }
            if let props = attributeDict["props"] {
                currentPropsStatus = SVNFileStatusKind.fromXML(props)
            }
            if let revStr = attributeDict["revision"], let rev = Int(revStr) {
                currentRevision = rev
            }
            if attributeDict["tree-conflicted"] == "true" {
                currentTreeConflicted = true
            }
            if attributeDict["switched"] == "true" {
                currentSwitched = true
            }
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "entry", let path = currentPath {
            let item = SVNStatusItem(
                path: path,
                itemStatus: currentItemStatus,
                propsStatus: currentPropsStatus,
                revision: currentRevision,
                isTreeConflicted: currentTreeConflicted,
                isSwitched: currentSwitched
            )
            if item.effectiveStatus != .normal || item.isSwitched {
                items.append(item)
            }
            currentPath = nil
        }
    }
}

private final class InfoParserDelegate: NSObject, XMLParserDelegate {
    private var url = ""
    private var relativeURL = ""
    private var repositoryRoot = ""
    private var workingCopyRoot = ""
    private var revision = 0
    private var lastChangedRevision = 0
    private var lastChangedAuthor = ""
    private var lastChangedDate = ""

    private var currentElement = ""
    private var inRepository = false
    private var inCommit = false
    private var textBuffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        textBuffer = ""

        switch elementName {
        case "entry":
            if let revStr = attributeDict["revision"], let rev = Int(revStr) {
                revision = rev
            }
        case "repository":
            inRepository = true
        case "commit":
            inCommit = true
            if let revStr = attributeDict["revision"], let rev = Int(revStr) {
                lastChangedRevision = rev
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "url":
            if url.isEmpty { url = value }
        case "relative-url":
            relativeURL = value
        case "root":
            if inRepository { repositoryRoot = value }
        case "wcroot-abspath":
            workingCopyRoot = value
        case "author":
            if inCommit { lastChangedAuthor = value }
        case "date":
            if inCommit { lastChangedDate = value }
        case "repository":
            inRepository = false
        case "commit":
            inCommit = false
        default:
            break
        }
        textBuffer = ""
    }

    func buildInfo() -> SVNRepoInfo? {
        guard !url.isEmpty else { return nil }
        return SVNRepoInfo(
            url: url,
            relativeURL: relativeURL,
            repositoryRoot: repositoryRoot,
            workingCopyRoot: workingCopyRoot,
            revision: revision,
            lastChangedRevision: lastChangedRevision,
            lastChangedAuthor: lastChangedAuthor,
            lastChangedDate: lastChangedDate
        )
    }
}

private final class LogParserDelegate: NSObject, XMLParserDelegate {
    var entries: [SVNLogEntry] = []

    private var currentRevision = 0
    private var currentAuthor = ""
    private var currentRawDate = ""
    private var currentMessage = ""
    private var currentPaths: [SVNChangedPath] = []

    private var currentPathAction = ""
    private var currentCopyFromPath: String?
    private var currentCopyFromRev: Int?

    private var textBuffer = ""

    private let isoFormatterWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let isoFormatterStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        textBuffer = ""
        switch elementName {
        case "logentry":
            currentRevision = Int(attributeDict["revision"] ?? "0") ?? 0
            currentAuthor = ""
            currentRawDate = ""
            currentMessage = ""
            currentPaths = []
        case "path":
            currentPathAction = attributeDict["action"] ?? ""
            currentCopyFromPath = attributeDict["copyfrom-path"]
            if let revStr = attributeDict["copyfrom-rev"] {
                currentCopyFromRev = Int(revStr)
            } else {
                currentCopyFromRev = nil
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        switch elementName {
        case "author":
            currentAuthor = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        case "date":
            currentRawDate = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        case "msg":
            currentMessage = textBuffer
        case "path":
            let pathStr = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            currentPaths.append(
                SVNChangedPath(
                    action: currentPathAction,
                    path: pathStr,
                    copyFromPath: currentCopyFromPath,
                    copyFromRev: currentCopyFromRev
                )
            )
        case "logentry":
            let parsedDate = isoFormatterWithFractional.date(from: currentRawDate)
                ?? isoFormatterStandard.date(from: currentRawDate)
            entries.append(
                SVNLogEntry(
                    revision: currentRevision,
                    author: currentAuthor.isEmpty ? "unknown" : currentAuthor,
                    date: parsedDate,
                    rawDate: currentRawDate,
                    message: currentMessage,
                    changedPaths: currentPaths
                )
            )
        default:
            break
        }
        textBuffer = ""
    }
}
