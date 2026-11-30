import Foundation

/// Validation for values that are interpolated into request paths or sent to
/// the Platform API.
enum Validators {
    /// Server-issued identifiers (blueprint IDs) must be a short token of
    /// letters, digits, `-` and `_`; anything else could alter a path.
    static func isSafeIdentifier(_ value: String) -> Bool {
        guard (1...128).contains(value.utf8.count) else { return false }
        return value.unicodeScalars.allSatisfy {
            ($0.value < 128) && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_")
        }
    }

    static func requireSafeIdentifier(_ value: String, label: String) throws -> String {
        guard isSafeIdentifier(value) else {
            throw AppFailure.message("\(label) is missing or has an unexpected format.")
        }
        return value
    }

    /// Returns an https base URL with a host and no embedded credentials,
    /// query or fragment.
    static func platformBaseURL(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              let url = components.url else {
            throw AppFailure.message("Platform API URL must be a valid HTTPS URL with a host name.")
        }
        return url
    }
}
