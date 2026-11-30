import Foundation
import Security

/// Reads the Jamf connections saved by Blueprint Conversion Utility so they can be
/// copied into this app. Blueprint Conversion Utility's own data is only read, never
/// changed. Client secrets live in the Keychain, so macOS asks the user to allow access.
enum BCUImport {
    static let defaultsDomain = "com.jawheelr.blueprintcreator"
    private static let connectionsKey = "BlueprintCreator.Connections"
    private static let settingsKey = "BlueprintCreator.Settings"
    private static let service = "com.jawheelr.blueprintcreator"
    private static let account = "platform-api-client-secret"

    private struct StoredSecret: Codable { let platformClientSecret: String }

    /// Connections saved by Blueprint Conversion Utility. Does not touch the Keychain.
    static func connections() -> [PlatformConnection] {
        if let data = CFPreferencesCopyAppValue(connectionsKey as CFString, defaultsDomain as CFString) as? Data,
           let stored = try? JSONDecoder().decode(StoredConnections.self, from: data),
           !stored.connections.isEmpty {
            return stored.connections.filter { !$0.platformClientID.isEmpty && !$0.environmentID.isEmpty }
        }
        // Older versions saved a single connection.
        if let data = CFPreferencesCopyAppValue(settingsKey as CFString, defaultsDomain as CFString) as? Data,
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data),
           !settings.platformClientID.isEmpty, !settings.environmentID.isEmpty {
            return [PlatformConnection(name: "Jamf Platform", settings: settings)]
        }
        return []
    }

    static var isAvailable: Bool { !connections().isEmpty }

    /// The client secret for one connection. This is where macOS shows its Keychain prompt.
    static func secret(for id: UUID) -> String? {
        if let value = read(account: "\(account).\(id.uuidString.lowercased())") { return value }
        // The single-connection layout used before several environments were supported.
        return read(account: account)
    }

    private static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let stored = try? JSONDecoder().decode(StoredSecret.self, from: data),
              !stored.platformClientSecret.isEmpty else { return nil }
        return stored.platformClientSecret
    }
}
