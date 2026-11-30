import Foundation

struct StoredConnections: Codable, Equatable {
    var connections: [PlatformConnection]
    var activeID: UUID?
}

/// Saves the list of Platform connections. Secrets are never stored here.
enum ConnectionStore {
    static let key = "BlueprintsExplorer.Connections"

    static func load(defaults: UserDefaults = .standard) -> StoredConnections? {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(StoredConnections.self, from: data),
              !stored.connections.isEmpty else { return nil }
        return stored
    }

    static func save(_ stored: StoredConnections, defaults: UserDefaults = .standard) throws {
        defaults.set(try JSONEncoder().encode(stored), forKey: key)
    }

    /// Returns the saved connections, or one empty connection on the first launch.
    static func loadOrCreate(defaults: UserDefaults = .standard) -> StoredConnections {
        if let stored = load(defaults: defaults) { return stored }
        var connection = PlatformConnection()
        connection.name = "Jamf Platform"
        let stored = StoredConnections(connections: [connection], activeID: connection.id)
        try? save(stored, defaults: defaults)
        return stored
    }
}
