import Foundation
import Security

public struct SVNCredentials: Sendable, Hashable {
    public let username: String
    public let password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public enum KeychainCredentialStore {
    private static let service = "com.bunnylab.BunnyTree.credentials"
    private static let legacyServices = [
        "com.bunnylab.BunnySVN.credentials",
        "com.emobunny.SwiftSVN.credentials"
    ]

    public static func hostKey(from repoURL: String) -> String {
        guard let url = URL(string: repoURL), let host = url.host else {
            return repoURL
        }
        let scheme = url.scheme ?? "http"
        if let port = url.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    public static func save(_ credentials: SVNCredentials, forKey key: String) throws {
        let payload = "\(credentials.username)\n\(credentials.password)"
        guard let data = payload.data(using: .utf8) else { return }

        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw SVNError.commandFailed(command: "keychain save", exitCode: status, stderr: "保存凭据到钥匙串失败 (OSStatus \(status))")
        }
    }

    public static func load(forKey key: String) -> SVNCredentials? {
        if let current = load(forKey: key, service: service) {
            return current
        }
        for legacy in legacyServices {
            if let found = load(forKey: key, service: legacy) {
                return found
            }
        }
        return nil
    }

    private static func load(forKey key: String, service: String) -> SVNCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let text = String(data: data, encoding: .utf8),
              let newlineIndex = text.firstIndex(of: "\n") else {
            return nil
        }
        let username = String(text[..<newlineIndex])
        let password = String(text[text.index(after: newlineIndex)...])
        return SVNCredentials(username: username, password: password)
    }

    public static func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func deleteAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Best-effort lookup of the previously used SVN username from ~/.subversion/auth/svn.simple
    /// (never reads passwords).
    public static func detectCachedSVNUsername(matchingHost hostKey: String) -> String? {
        let simpleDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".subversion/auth/svn.simple")
        guard let files = try? FileManager.default.contentsOfDirectory(at: simpleDir, includingPropertiesForKeys: nil) else {
            return nil
        }
        for file in files {
            guard let content = try? String(contentsOf: file, encoding: .utf8),
                  content.contains(hostKey) else { continue }
            let lines = content.components(separatedBy: .newlines)
            for idx in 0..<lines.count where lines[idx] == "username" {
                if idx + 2 < lines.count {
                    return lines[idx + 2]
                }
            }
        }
        return nil
    }
}
