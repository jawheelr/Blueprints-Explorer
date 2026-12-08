import Foundation

private struct OAuthToken: Decodable {
    let accessToken: String
    let expiresIn: Int?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
    }
}

enum HTTPClient {
    static func formBody(_ values: [String: String]) -> Data {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")

        let body = values
            .sorted { $0.key < $1.key }
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
            .joined(separator: "&")

        return Data(body.utf8)
    }

    static func validate(_ response: URLResponse, data: Data, operation: String,
                         path: String = "", method: String = "GET", isTokenRequest: Bool = false) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AppFailure.message("\(operation) returned no HTTP response.")
        }
        guard (200...299).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? "No response details"
            let issue = PlatformIssue.classify(status: http.statusCode, body: detail, path: path, method: method, isTokenRequest: isTokenRequest)
            AppLogger.errors.error("\(operation, privacy: .public) failed with HTTP \(http.statusCode, privacy: .public); capability=\(issue.capability?.rawValue ?? "none", privacy: .public)")
            throw AppFailure.platform(issue)
        }
    }
}

actor PlatformClient {
    private let baseURL: URL
    private let clientID: String
    private let clientSecret: String
    private let environmentID: String
    private var accessToken = ""
    private var tokenExpiry = Date.distantPast

    init(url: String, clientID: String, clientSecret: String, environmentID: String) throws {
        let value = try Validators.platformBaseURL(url)
        guard !environmentID.isEmpty else {
            throw AppFailure.message("Platform API requires a Platform Environment ID.")
        }
        baseURL = value
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.environmentID = environmentID
    }

    func test() async throws {
        _ = try await authenticate()
    }

    /// Read-only checks: token, device groups, Blueprints. Nothing is changed in Jamf.
    func probeReadAccess() async -> [PermissionCheck] {
        var checks: [PermissionCheck] = []
        do {
            _ = try await authenticate()
            checks.append(PermissionCheck(capability: .token, state: .ok))
        } catch {
            checks.append(PermissionCheck.result(.token, error: error))
            for capability in [PlatformCapability.groupsRead, .blueprintsRead, .devicesRead, .declarationsRead] {
                checks.append(PermissionCheck(capability: capability, state: .notChecked("Needs a working access token first.")))
            }
            return checks
        }
        let one = [URLQueryItem(name: "page", value: "0"), URLQueryItem(name: "page-size", value: "1")]
        do {
            _ = try await request(path: "device-groups/v1/device-groups", method: "GET", body: nil, queryItems: one)
            checks.append(PermissionCheck(capability: .groupsRead, state: .ok))
        } catch { checks.append(PermissionCheck.result(.groupsRead, error: error)) }
        do {
            _ = try await request(path: "blueprints/v1/blueprints", method: "GET", body: nil, queryItems: one)
            checks.append(PermissionCheck(capability: .blueprintsRead, state: .ok))
        } catch { checks.append(PermissionCheck.result(.blueprintsRead, error: error)) }
        do {
            _ = try await request(path: "devices/v1/devices", method: "GET", body: nil, queryItems: one)
            checks.append(PermissionCheck(capability: .devicesRead, state: .ok))
        } catch { checks.append(PermissionCheck.result(.devicesRead, error: error)) }
        // A device that does not exist gives 404 when allowed and 403 when not, so this reads nothing real.
        do {
            _ = try await request(path: "ddm/report/v1/devices/00000000-0000-0000-0000-000000000000/declarations", method: "GET", body: nil,
                                  queryItems: [URLQueryItem(name: "size", value: "1")])
            checks.append(PermissionCheck(capability: .declarationsRead, state: .ok))
        } catch {
            if case AppFailure.platform(let issue) = error, issue.status != 401, issue.status != 403 {
                checks.append(PermissionCheck(capability: .declarationsRead, state: .ok))
            } else { checks.append(PermissionCheck.result(.declarationsRead, error: error)) }
        }
        return checks
    }

    struct DeviceGroupPage: Sendable {
        let groups: [DeviceGroup]
        let page: Int
        let pageSize: Int
        let totalCount: Int?
        let hasMore: Bool
    }

    func groups(page: Int = 0, pageSize: Int = 100) async throws -> DeviceGroupPage {
        let data = try await request(
            path: "device-groups/v1/device-groups",
            method: "GET",
            body: nil,
            queryItems: [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "page-size", value: String(pageSize))
            ]
        )
        let object = try JSONSerialization.jsonObject(with: data)
        let dictionary = object as? [String: Any]
        let records: [[String: Any]]
        if let dictionary {
            records = dictionary["results"] as? [[String: Any]]
                ?? dictionary["items"] as? [[String: Any]]
                ?? dictionary["data"] as? [[String: Any]]
                ?? []
        } else {
            records = object as? [[String: Any]] ?? []
        }

        let groups = records.compactMap(Self.deviceGroup(from:))
        let totalCount = Self.integerValue(
            dictionary?["totalCount"] ?? dictionary?["total"] ??
            (dictionary?["pagination"] as? [String: Any])?["totalCount"] ??
            (dictionary?["page"] as? [String: Any])?["totalElements"]
        )
        let loadedThrough = (page * pageSize) + records.count
        let hasMore = totalCount.map { loadedThrough < $0 } ?? (records.count == pageSize)
        return DeviceGroupPage(
            groups: groups,
            page: page,
            pageSize: pageSize,
            totalCount: totalCount,
            hasMore: hasMore
        )
    }

    private static func deviceGroup(from row: [String: Any]) -> DeviceGroup? {
        guard let rawID = row["id"] else { return nil }
        let id = String(describing: rawID)
        let name = row["name"] as? String ?? id
        let keys = [
            "deviceType", "deviceFamily", "platform", "type", "osType",
            "groupType", "memberType", "deviceGroupType", "objectType",
            "deviceCollectionType", "targetType"
        ]
        let metadata = keys.compactMap {
            row[$0].map { String(describing: $0).lowercased() }
        }.joined(separator: " ")
        let family: DeviceGroupFamily
        if metadata.contains("mobile") || metadata.contains("ios") ||
            metadata.contains("ipados") || metadata.contains("ipad") ||
            metadata.contains("iphone") || metadata.contains("tvos") {
            family = .mobile
        } else if metadata.contains("computer") ||
                    metadata.contains("macos") || metadata.contains("mac") {
            family = .computer
        } else {
            family = .unknown
        }
        return DeviceGroup(id: id, name: name, family: family)
    }

    private static func integerValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }

    func deployBlueprint(id: String) async throws {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        _ = try await request(
            path: "blueprints/v1/blueprints/\(safeID)/deploy",
            method: "POST",
            body: nil
        )
    }

    /// Lists every blueprint. Stops on an empty page because the server can clamp the page size.
    func listBlueprints() async throws -> [ExplorerBlueprintSummary] {
        var all: [ExplorerBlueprintSummary] = []
        var page = 0
        while page < 200 {
            let data = try await request(
                path: "blueprints/v1/blueprints", method: "GET", body: nil,
                queryItems: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page-size", value: "100")]
            )
            let object = try JSONSerialization.jsonObject(with: data)
            let dictionary = object as? [String: Any]
            let records = dictionary?["results"] as? [[String: Any]]
                ?? dictionary?["items"] as? [[String: Any]]
                ?? dictionary?["data"] as? [[String: Any]]
                ?? (object as? [[String: Any]]) ?? []
            if records.isEmpty { break }
            all += records.compactMap(ExplorerBlueprintSummary.init(json:))
            page += 1
        }
        return all
    }

    /// Full blueprint (scope and steps) as raw JSON.
    func blueprintJSON(id: String) async throws -> Data {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        return try await request(path: "blueprints/v1/blueprints/\(safeID)", method: "GET", body: nil)
    }

    /// Merge-patch update. Arrays are replaced, so callers send the complete steps and scope.
    func updateBlueprint(id: String, body: Data) async throws {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        _ = try await request(
            path: "blueprints/v1/blueprints/\(safeID)", method: "PATCH", body: body,
            contentType: "application/merge-patch+json"
        )
    }

    /// The component identifiers this tenant offers (GET blueprint-components).
    func listComponentIdentifiers() async throws -> Set<String> {
        var all = Set<String>()
        var page = 0
        while page < 20 {
            let data = try await request(
                path: "blueprints/v1/blueprint-components", method: "GET", body: nil,
                queryItems: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page-size", value: "100")]
            )
            let object = try JSONSerialization.jsonObject(with: data)
            let dictionary = object as? [String: Any]
            let records = dictionary?["results"] as? [[String: Any]]
                ?? dictionary?["items"] as? [[String: Any]]
                ?? (object as? [[String: Any]]) ?? []
            if records.isEmpty { break }
            for record in records { if let id = record["identifier"] as? String { all.insert(id) } }
            page += 1
        }
        return all
    }

    /// Apps Jamf Pro knows about for mobile devices, through the Classic API on the Platform gateway.
    func listMobileApps() async throws -> [HomeScreenApp] {
        let data = try await request(path: "proclassic/mobiledeviceapplications", method: "GET", body: nil)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let rows = object?["mobile_device_applications"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let bundle = (row["bundle_id"] as? String) ?? (row["bundleId"] as? String), !bundle.isEmpty else { return nil }
            let name = ((row["display_name"] as? String) ?? (row["name"] as? String) ?? bundle)
            return HomeScreenApp(name: name, bundleID: bundle, source: .jamf)
        }
    }

    /// How many devices succeeded, are pending or failed for a blueprint (needs blueprints:read).
    func blueprintReport(id: String) async throws -> DeploymentReport {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        let data = try await request(path: "blueprints/v1/blueprints/\(safeID)/report", method: "GET", body: nil)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let report = DeploymentReport(json: object) else {
            throw AppFailure.message("Jamf returned a status report in an unexpected format.")
        }
        return report
    }

    /// Every device ID in a device group.
    func deviceGroupMemberIDs(groupID: String, limit: Int, progress: (@Sendable (Int) -> Void)? = nil) async throws -> [String] {
        let safeID = try Validators.requireSafeIdentifier(groupID, label: "Device group ID")
        var ids: [String] = []
        var page = 0
        while ids.count < limit {
            let data = try await request(path: "device-groups/v1/device-groups/\(safeID)/members", method: "GET", body: nil,
                                         queryItems: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page-size", value: "100")])
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let results = object?["results"] as? [Any] ?? []
            for item in results {
                if let id = item as? String { ids.append(id) } else if let id = (item as? [String: Any])?["id"] as? String { ids.append(id) }
            }
            progress?(ids.count)
            if results.count < 100 { break }
            page += 1
        }
        return ids
    }

    func deviceName(id: String) async throws -> String? {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Device ID")
        let data = try await request(path: "devices/v1/devices/\(safeID)", method: "GET", body: nil)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["name"] as? String
    }

    /// The declarations a device reports for one blueprint, with their status and failure reasons (needs declarations:read).
    func blueprintDeclarations(deviceID: String, blueprintID: String) async throws -> [[String: Any]] {
        let safeDevice = try Validators.requireSafeIdentifier(deviceID, label: "Device ID")
        let safeBlueprint = try Validators.requireSafeIdentifier(blueprintID, label: "Blueprint ID")
        let prefix = "blueprint_\(safeBlueprint.lowercased())_"
        var found: [[String: Any]] = []
        var page = 0
        while page < 10 {
            let data = try await request(path: "ddm/report/v1/devices/\(safeDevice)/declarations", method: "GET", body: nil,
                                         queryItems: [URLQueryItem(name: "filter", value: "declarationIdentifier==Blueprint_\(safeBlueprint)_*"),
                                                      URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "size", value: "200")])
            let results = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] ?? []
            found += results.filter { (($0["declarationIdentifier"] as? String) ?? "").lowercased().hasPrefix(prefix) }
            if results.count < 200 { break }
            page += 1
        }
        return found
    }

    func undeployBlueprint(id: String) async throws {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        _ = try await request(path: "blueprints/v1/blueprints/\(safeID)/undeploy", method: "POST", body: nil)
    }

    private func authenticate() async throws -> String {
        if !accessToken.isEmpty && Date() < tokenExpiry { return accessToken }

        var request = URLRequest(url: baseURL.appendingPathComponent("auth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = HTTPClient.formBody([
            "grant_type": "client_credentials",
            "client_id": clientID,
            "client_secret": clientSecret
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        try HTTPClient.validate(response, data: data, operation: "Platform API authentication", path: "auth/token", method: "POST", isTokenRequest: true)
        let token = try JSONDecoder().decode(OAuthToken.self, from: data)
        accessToken = token.accessToken
        tokenExpiry = Date().addingTimeInterval(TimeInterval((token.expiresIn ?? 900) - 30))
        return accessToken
    }

    private func request(
        path: String,
        method: String,
        body: Data?,
        queryItems: [URLQueryItem] = [],
        contentType: String = "application/json"
    ) async throws -> Data {
        let token = try await authenticate()
        let endpoint = baseURL.appendingPathComponent(path)
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components?.url else {
            throw AppFailure.message("Unable to construct Platform API request URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        request.setValue(environmentID, forHTTPHeaderField: "X-Environment-Id")

        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        try HTTPClient.validate(response, data: data, operation: "Platform API request", path: path, method: method)
        return data
    }
}
