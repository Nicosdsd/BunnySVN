import Foundation
import Testing
@testable import SVNCore

@Test func testDiffParserUnifiedAndSideBySide() {
    let rawDiff = """
    Index: hello.txt
    ===================================================================
    --- hello.txt\t(revision 1)
    +++ hello.txt\t(working copy)
    @@ -1,3 +1,4 @@
     line1
    -line2
    +line2 modified
    +line3 added
     line4
    """

    let parsed = DiffParser.parse(rawDiff)
    #expect(parsed.additions == 2)
    #expect(parsed.deletions == 1)
    #expect(!parsed.isBinary)
    #expect(parsed.lines.contains { $0.kind == .hunkHeader })
    #expect(parsed.sideBySideRows.contains { $0.left?.text == "line2" && $0.right?.text == "line2 modified" })
    #expect(parsed.sideBySideRows.contains { $0.left == nil && $0.right?.text == "line3 added" })
}

@Test func testStatusXMLParser() throws {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <status>
      <target path=".">
        <entry path="src/main.swift">
          <wc-status item="modified" props="none" revision="12"></wc-status>
        </entry>
        <entry path="README 中文.md">
          <wc-status item="unversioned" props="none"></wc-status>
        </entry>
        <entry path="conflict.txt">
          <wc-status item="conflicted" props="none" revision="12"></wc-status>
        </entry>
        <entry path="Client">
          <wc-status item="normal" props="none" revision="22553" switched="true"></wc-status>
        </entry>
      </target>
    </status>
    """
    let items = try SVNXMLParsers.parseStatus(xmlData: Data(xml.utf8))
    #expect(items.count == 4)
    #expect(items[0].path == "src/main.swift")
    #expect(items[0].effectiveStatus == .modified)
    #expect(items[1].path == "README 中文.md")
    #expect(items[1].effectiveStatus == .unversioned)
    #expect(items[2].effectiveStatus == .conflicted)
    #expect(items[3].path == "Client")
    #expect(items[3].isSwitched == true)
}

@Test func testInfoAndLogXMLParsersAndRealSVNVersion() async throws {
    let infoXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <info>
      <entry kind="dir" path="." revision="42">
        <url>https://svn.example.com/project/trunk</url>
        <relative-url>^/trunk</relative-url>
        <repository>
          <root>https://svn.example.com/project</root>
        </repository>
        <wc-info>
          <wcroot-abspath>/Users/emobunny/MyProject</wcroot-abspath>
        </wc-info>
        <commit revision="41">
          <author>alice</author>
          <date>2026-12-20T10:15:30.123456Z</date>
        </commit>
      </entry>
    </info>
    """
    let info = try SVNXMLParsers.parseInfo(xmlData: Data(infoXML.utf8))
    #expect(info.revision == 42)
    #expect(info.lastChangedRevision == 41)
    #expect(info.lastChangedAuthor == "alice")
    #expect(info.branchDisplayName == "trunk")
    #expect(info.workingCopyRoot == "/Users/emobunny/MyProject")

    let logXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <log>
      <logentry revision="42">
        <author>bob</author>
        <date>2026-12-24T08:00:00.000000Z</date>
        <paths>
          <path action="M">/trunk/Sources/App.swift</path>
          <path action="A">/trunk/README.md</path>
        </paths>
        <msg>feat: 支持并排 Diff 查看</msg>
      </logentry>
    </log>
    """
    let logs = try SVNXMLParsers.parseLog(xmlData: Data(logXML.utf8))
    #expect(logs.count == 1)
    #expect(logs[0].revision == 42)
    #expect(logs[0].author == "bob")
    #expect(logs[0].date != nil)
    #expect(logs[0].changedPaths.count == 2)
    #expect(logs[0].titleLine == "feat: 支持并排 Diff 查看")

    if let svnPath = SVNClient.detectSVNExecutable() {
        let client = SVNClient(svnPath: svnPath)
        let ver = try await client.version()
        #expect(!ver.isEmpty)
    }
}

@Test func testRealSVNWorkflowIntegration() async throws {
    guard let svnPath = SVNClient.detectSVNExecutable() else {
        return
    }
    let svnadminPath = (svnPath as NSString).deletingLastPathComponent + "/svnadmin"
    guard FileManager.default.isExecutableFile(atPath: svnadminPath) else {
        return
    }

    let tmpRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("SwiftSVNTest-\(UUID().uuidString)")
    let repoDir = tmpRoot.appendingPathComponent("repo")
    let wcDir = tmpRoot.appendingPathComponent("wc")

    try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpRoot) }

    // Create local SVN repository via svnadmin
    let admin = Process()
    admin.executableURL = URL(fileURLWithPath: svnadminPath)
    admin.arguments = ["create", repoDir.path]
    try admin.run()
    admin.waitUntilExit()
    #expect(admin.terminationStatus == 0)

    let client = SVNClient(svnPath: svnPath)
    let repoURL = "file://\(repoDir.path)"

    // 1. Checkout
    _ = try await client.checkout(url: repoURL, to: wcDir.path)

    // 2. Info
    let info = try await client.info(at: wcDir.path)
    #expect(info.revision == 0)
    #expect(info.url == repoURL)

    // 3. Create unversioned file with Chinese filename
    let fileURL = wcDir.appendingPathComponent("测试文件.txt")
    try "第一行\n第二行\n".write(to: fileURL, atomically: true, encoding: .utf8)

    let statusBeforeAdd = try await client.status(at: wcDir.path)
    #expect(statusBeforeAdd.count == 1)
    #expect(statusBeforeAdd[0].effectiveStatus == .unversioned)

    // 4. Add & Commit
    _ = try await client.add(paths: ["测试文件.txt"], at: wcDir.path)
    _ = try await client.commit(paths: ["测试文件.txt"], message: "feat: 初始提交", at: wcDir.path)

    let statusAfterCommit = try await client.status(at: wcDir.path)
    #expect(statusAfterCommit.isEmpty)

    // 5. Modify & Diff
    try "第一行\n第二行已修改\n第三行新增\n".write(to: fileURL, atomically: true, encoding: .utf8)
    let rawDiff = try await client.diff(at: wcDir.path, filePath: "测试文件.txt")
    let parsedDiff = DiffParser.parse(rawDiff)
    #expect(parsedDiff.additions == 2)
    #expect(parsedDiff.deletions == 1)

    // 6. Commit #2 & Log
    _ = try await client.commit(paths: ["测试文件.txt"], message: "fix: 更新内容", at: wcDir.path)
    let logs = try await client.log(at: wcDir.path, limit: 10)
    #expect(logs.count == 2)
    #expect(logs[0].revision == 2)
    #expect(logs[0].titleLine == "fix: 更新内容")
    #expect(logs[0].changedPaths.count == 1)

    // 7. Revision diff
    let revDiff = try await client.diffRevision(at: wcDir.path, revision: 2)
    let parsedRevDiff = DiffParser.parse(revDiff)
    #expect(parsedRevDiff.additions == 2)
    #expect(parsedRevDiff.deletions == 1)
}

@Test func testRealGitWorkflowIntegration() async throws {
    guard let gitPath = GitClient.detectGitExecutable() else {
        return
    }
    let client = GitClient(gitPath: gitPath)
    let ver = try await client.version()
    #expect(!ver.isEmpty)

    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("BunnySVNGitTest-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    _ = try await client.run(["init", "-b", "main"], in: tmpDir.path)
    _ = try await client.run(["config", "user.name", "TestBunny"], in: tmpDir.path)
    _ = try await client.run(["config", "user.email", "test@bunnylab.dev"], in: tmpDir.path)

    // Create file with Chinese filename
    let fileURL = tmpDir.appendingPathComponent("测试.txt")
    try "第一行\n第二行\n".write(to: fileURL, atomically: true, encoding: .utf8)

    let status1 = try await client.status(at: tmpDir.path)
    #expect(status1.count == 1)
    #expect(status1[0].path == "测试.txt")
    #expect(status1[0].effectiveStatus == .unversioned)

    // Commit #1 with Chinese message
    _ = try await client.commit(paths: ["测试.txt"], message: "#100 初始化提交", at: tmpDir.path)
    let statusAfter1 = try await client.status(at: tmpDir.path)
    #expect(statusAfter1.isEmpty)

    // Modify & diff
    try "第一行\n第二行修改\n第三行新增\n".write(to: fileURL, atomically: true, encoding: .utf8)
    let rawDiff = try await client.diff(at: tmpDir.path, filePath: "测试.txt")
    let parsedDiff = DiffParser.parse(rawDiff)
    #expect(parsedDiff.additions == 2)
    #expect(parsedDiff.deletions == 1)

    // Commit #2 & log
    _ = try await client.commit(paths: ["测试.txt"], message: "fix: 更新内容", at: tmpDir.path)
    let info = try await client.info(at: tmpDir.path)
    #expect(info.kind == .git)
    #expect(info.branchDisplayName == "main")
    #expect(!info.commitHash.isEmpty)

    let logs = try await client.log(at: tmpDir.path, limit: 10)
    #expect(logs.count == 2)
    #expect(logs[0].titleLine == "fix: 更新内容")
    #expect(logs[0].changedPaths.count == 1)

    let commitDiff = try await client.diffCommit(at: tmpDir.path, commitID: logs[0].commitID)
    let parsedCommitDiff = DiffParser.parse(commitDiff)
    #expect(parsedCommitDiff.additions == 2)
    #expect(parsedCommitDiff.deletions == 1)

    // Create & switch branch
    _ = try await client.createBranch(name: "dev", at: tmpDir.path)
    let branches = try await client.listBranches(at: tmpDir.path)
    #expect(branches.contains("main"))
    #expect(branches.contains("dev"))
    _ = try await client.switchBranch(to: "main", at: tmpDir.path)
    let infoBack = try await client.info(at: tmpDir.path)
    #expect(infoBack.branchDisplayName == "main")
}
