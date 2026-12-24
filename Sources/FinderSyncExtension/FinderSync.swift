import Cocoa
import FinderSync

@objc(FinderSync)
class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        switch menuKind {
        case .contextualMenuForItems, .contextualMenuForContainer, .contextualMenuForSidebar:
            break
        default:
            return nil
        }

        let rootMenu = NSMenu(title: "")
        let bunnyItem = NSMenuItem(title: "BunnySVN", action: nil, keyEquivalent: "")

        if let iconURL = Bundle.main.url(forResource: "MenuIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            icon.size = NSSize(width: 16, height: 16)
            bunnyItem.image = icon
        }

        let submenu = NSMenu(title: "BunnySVN")

        let actions: [(String, Selector, String)] = [
            ("SVN Update (更新)", #selector(actionUpdate(_:)), "arrow.down.circle"),
            ("SVN Commit (提交)...", #selector(actionCommit(_:)), "checkmark.circle"),
            ("SVN 查看变更", #selector(actionChanges(_:)), "doc.text.magnifyingglass"),
            ("SVN Revert (还原)...", #selector(actionRevert(_:)), "arrow.uturn.backward"),
            ("SVN 查看日志", #selector(actionLog(_:)), "clock.arrow.circlepath"),
            ("SVN 切换分支...", #selector(actionSwitch(_:)), "arrow.triangle.branch"),
            ("SVN Cleanup", #selector(actionCleanup(_:)), "wrench")
        ]

        for (index, entry) in actions.enumerated() {
            if index == 3 || index == 5 {
                submenu.addItem(.separator())
            }
            let item = NSMenuItem(title: entry.0, action: entry.1, keyEquivalent: "")
            item.target = self
            if let symbol = NSImage(systemSymbolName: entry.2, accessibilityDescription: nil) {
                symbol.size = NSSize(width: 14, height: 14)
                item.image = symbol
            }
            submenu.addItem(item)
        }

        bunnyItem.submenu = submenu
        rootMenu.addItem(bunnyItem)
        return rootMenu
    }

    private func selectedPaths() -> [String] {
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), !selected.isEmpty {
            return selected.map(\.path)
        }
        if let target = controller.targetedURL() {
            return [target.path]
        }
        return []
    }

    private func dispatch(command: String) {
        let paths = selectedPaths()
        guard !paths.isEmpty else { return }

        var components = URLComponents()
        components.scheme = "bunnysvn"
        components.host = "action"
        var items = [URLQueryItem(name: "cmd", value: command)]
        for path in paths {
            items.append(URLQueryItem(name: "path", value: path))
        }
        components.queryItems = items

        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func actionUpdate(_ sender: Any?) { dispatch(command: "update") }
    @objc private func actionCommit(_ sender: Any?) { dispatch(command: "commit") }
    @objc private func actionChanges(_ sender: Any?) { dispatch(command: "open") }
    @objc private func actionRevert(_ sender: Any?) { dispatch(command: "revert") }
    @objc private func actionLog(_ sender: Any?) { dispatch(command: "log") }
    @objc private func actionSwitch(_ sender: Any?) { dispatch(command: "switch") }
    @objc private func actionCleanup(_ sender: Any?) { dispatch(command: "cleanup") }
}
