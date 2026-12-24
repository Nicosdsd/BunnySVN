import AppKit
import Foundation

@MainActor
final class FinderServicesProvider: NSObject {
    weak var store: AppStore?

    init(store: AppStore) {
        self.store = store
    }

    private func extractFilePaths(from pasteboard: NSPasteboard) -> [String] {
        var paths: [String] = []
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            paths = urls.map(\.path)
        }
        if paths.isEmpty, let legacy = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            paths = legacy
        }
        return paths.map { ($0 as NSString).standardizingPath }
    }

    private func bringAppToFront() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @objc func openInBunnySVN(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths = extractFilePaths(from: pboard)
        guard !paths.isEmpty else { return }
        bringAppToFront()
        Task { await store?.handleFinderOpen(paths: paths) }
    }

    @objc func svnUpdateFromFinder(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths = extractFilePaths(from: pboard)
        guard !paths.isEmpty else { return }
        bringAppToFront()
        Task { await store?.handleFinderUpdate(paths: paths) }
    }

    @objc func svnCommitFromFinder(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths = extractFilePaths(from: pboard)
        guard !paths.isEmpty else { return }
        bringAppToFront()
        Task { await store?.handleFinderCommit(paths: paths) }
    }

    @objc func svnRevertFromFinder(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths = extractFilePaths(from: pboard)
        guard !paths.isEmpty else { return }
        bringAppToFront()
        Task { await store?.handleFinderRevert(paths: paths) }
    }

    @objc func svnLogFromFinder(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths = extractFilePaths(from: pboard)
        guard !paths.isEmpty else { return }
        bringAppToFront()
        Task { await store?.handleFinderLog(paths: paths) }
    }
}
