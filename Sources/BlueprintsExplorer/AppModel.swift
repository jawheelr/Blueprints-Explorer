import Foundation
import AppKit

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var platformSecret: String
    @Published private(set) var connections: [PlatformConnection] = []
    @Published private(set) var activeConnectionID: UUID?
    @Published var platformTested = false
    /// True only while the Platform connection is being tested or its workspace loaded.
    @Published private(set) var checkingConnection = false
    @Published var platformAuthenticationFailed = false
    @Published var platformCredentialHealth: PlatformCredentialHealth = .notConfigured
    @Published private(set) var allGroups: [DeviceGroup] = []
    @Published var status = "Platform API connection is required."
    @Published var busy = false
    @Published var alert: String?
    @Published var showConnections = false
    @Published var showAbout = false
    @Published var showKB = false
    @Published var showAppleSchema = false
    @Published var showLogs = false
    @Published var showUpdateAvailable = false
    @Published var permissionReport: [PermissionCheck] = []
    @Published var explorerBlueprints: [ExplorerBlueprintSummary] = []
    @Published var explorerSelectedID: String?
    @Published var explorerDraft: [String: Any]? { didSet { explorerRevalidate(); autoBackupBeforeFirstEdit() } }
    /// Where blueprint backups are saved. Nil until the user chooses a folder, and editing is locked until then.
    @Published var backupFolderPath: String? = UserDefaults.standard.string(forKey: BlueprintBackup.folderKey)
    @Published var backupAutomatic: Bool = UserDefaults.standard.object(forKey: BlueprintBackup.automaticKey) as? Bool ?? true
    /// Saved copies kept per blueprint. Zero keeps all of them.
    @Published var backupKeep: Int = UserDefaults.standard.object(forKey: BlueprintBackup.keepKey) as? Int ?? BlueprintBackup.defaultKeep
    @Published var showBackupSetup = false
    /// "id|updated" of the blueprint version that was last backed up automatically, so one version is saved once.
    var explorerBackedUpKey: String?
    var backupPromptShown = false
    @Published var explorerIssues: [BlueprintIssue] = []
    @Published var jamfCatalog: JamfComponentCatalog? { didSet { explorerRevalidate() } }
    /// Component identifiers the tenant offers, once loaded. Nil means not known yet.
    @Published var availableComponentIDs: Set<String>? { didSet { explorerRevalidate() } }
    @Published var deviceResults: [DeviceDeployment] = []
    @Published var deviceResultsBlueprintID: String?
    @Published var deviceResultsLoading = false
    @Published var deviceResultsProgress: String?
    @Published var deviceResultsNote: String?
    @Published var deviceResultsTotal = 0
    @Published var deviceResultsDenied: Set<PlatformCapability> = []
    var deviceResultsQueue: [String] = []
    var deviceResultsStop = false
    /// Identifies the latest device check, so one that was superseded by another blueprint never writes its results.
    var deviceResultsRun = UUID()
    @Published var showDeploymentStatus = false
    @Published var explorerReports: [String: DeploymentReport] = [:]
    @Published var explorerReportErrors: [String: String] = [:]
    @Published var explorerReportsLoading = false
    @Published var explorerReportsUpdated: Date?
    @Published var homeScreenApps: [HomeScreenApp] = []
    @Published var homeScreenAppsLoading = false
    @Published var homeScreenAppsNote: String?
    var homeScreenAppsLoaded = false
    @Published var explorerSchemaVersion = 0
    @Published var explorerOriginal: [String: Any]?
    @Published var explorerLoading = false
    @Published var explorerWorking = false
    @Published var explorerMessage: String?
    @Published var explorerSchema: AppleSchemaCatalog? { didSet { explorerRevalidate() } }
    @Published var explorerPendingAction: ExplorerAction?
    var explorerGeneration = 0
    @Published var availableUpdate: AppUpdate?
    @Published var updateDownloadInProgress = false
    @Published var updateDownloadStatus = ""
    private let appUpdateService = AppUpdateService()
    private let groupPageSize = 100

    var complete: Bool {
        !settings.platformURL.isEmpty &&
        !settings.platformClientID.isEmpty &&
        !platformSecret.isEmpty &&
        !settings.environmentID.isEmpty
    }
    var ready: Bool { complete && platformTested }

    init() {
        let stored = ConnectionStore.loadOrCreate()
        let active = stored.connections.first { $0.id == stored.activeID } ?? stored.connections[0]
        connections = stored.connections
        activeConnectionID = active.id
        settings = active.applied()
        platformSecret = KeychainStore.readSecret(for: active.id) ?? ""
        refreshPlatformCredentialHealth()
    }

    // MARK: - Platform connections

    var activeConnectionName: String {
        connections.first { $0.id == activeConnectionID }?.displayName ?? "Platform"
    }

    var activeConnectionDraftName: String {
        connections.first { $0.id == activeConnectionID }?.name ?? ""
    }

    func setActiveConnectionName(_ name: String) {
        guard let index = connections.firstIndex(where: { $0.id == activeConnectionID }) else { return }
        connections[index].name = name
    }

    /// Writes the edited settings into the active connection.
    private func persistActiveConnection() throws {
        guard let id = activeConnectionID, let index = connections.firstIndex(where: { $0.id == id }) else { return }
        let name = connections[index].name
        connections[index] = PlatformConnection(id: id, name: name, settings: settings)
        if !platformSecret.isEmpty { try KeychainStore.saveSecret(platformSecret, for: id) }
        try ConnectionStore.save(StoredConnections(connections: connections, activeID: id))
    }

    private func applyConnection(_ connection: PlatformConnection) {
        activeConnectionID = connection.id
        settings = connection.applied()
        platformSecret = KeychainStore.readSecret(for: connection.id) ?? ""
        try? ConnectionStore.save(StoredConnections(connections: connections, activeID: connection.id))
        refreshPlatformCredentialHealth()
    }

    /// Clears everything loaded from the previous environment so no Blueprint or group
    /// from another tenant can remain on screen.
    private func resetWorkspaceForConnectionChange() {
        allGroups = []
        platformTested = false
        platformAuthenticationFailed = false
        alert = nil
        permissionReport = []
        resetExplorer()
    }

    /// Switches the active environment. From the header (`validate: true`) the new
    /// connection is tested and its workspace loaded; from the Connections window the
    /// connection is only selected for editing and tested with the Test button.
    func selectConnection(_ id: UUID, validate: Bool = true) async {
        guard id != activeConnectionID, !busy,
              let target = connections.first(where: { $0.id == id }) else { return }
        try? persistActiveConnection()
        resetWorkspaceForConnectionChange()
        applyConnection(target)
        AppLogger.connections.info("Switched Platform connection")
        if validate && complete {
            status = "Switching to \(target.displayName)..."
            await launch()
        } else {
            status = complete ? "Test the Platform API for \(target.displayName)." : "Enter the Platform API details for \(target.displayName)."
        }
    }

    func addConnection() {
        guard !busy else { return }
        try? persistActiveConnection()
        resetWorkspaceForConnectionChange()
        var connection = PlatformConnection()
        connection.name = "New connection"
        connections.append(connection)
        applyConnection(connection)
        status = "Enter the Platform API details for the new connection."
    }

    func deleteActiveConnection() async {
        guard !busy, connections.count > 1, let id = activeConnectionID else { return }
        connections.removeAll { $0.id == id }
        KeychainStore.deleteSecret(for: id)
        resetWorkspaceForConnectionChange()
        applyConnection(connections[0])
        AppLogger.connections.info("Removed a Platform connection")
        if complete { status = "Switching to \(activeConnectionName)..."; await launch() }
        else { status = "Enter the Platform API details for \(activeConnectionName)." }
    }

    var bcuImportAvailable: Bool { BCUImport.isAvailable }

    /// Copies the connections saved by Blueprint Conversion Utility, including their client
    /// secrets from the Keychain. Connections already present (same URL, Client ID and
    /// Environment ID) are skipped. Nothing in Blueprint Conversion Utility is changed.
    @discardableResult
    func importFromBCU() -> String {
        guard !busy else { return "Wait for the current operation to finish." }
        let found = BCUImport.connections()
        guard !found.isEmpty else { return "No Blueprint Conversion Utility connections were found on this Mac." }
        func key(_ c: PlatformConnection) -> String {
            [c.platformURL, c.platformClientID, c.environmentID].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.joined(separator: "|")
        }
        try? persistActiveConnection()
        var known = Set(connections.map(key))
        var imported: [PlatformConnection] = []
        var missingSecret = 0
        var skipped = 0
        for original in found {
            guard known.insert(key(original)).inserted else { skipped += 1; continue }
            var copy = original
            copy.id = UUID()
            if let secret = BCUImport.secret(for: original.id) {
                do { try KeychainStore.saveSecret(secret, for: copy.id) } catch { missingSecret += 1 }
            } else {
                missingSecret += 1
            }
            imported.append(copy)
        }
        guard !imported.isEmpty else {
            return skipped > 0 ? "Those connections are already here." : "Nothing was imported."
        }
        // Replace the empty placeholder a first launch starts with.
        if connections.count == 1, let only = connections.first, only.platformClientID.isEmpty, only.environmentID.isEmpty {
            KeychainStore.deleteSecret(for: only.id)
            connections = []
        }
        resetWorkspaceForConnectionChange()
        connections.append(contentsOf: imported)
        applyConnection(imported[0])
        try? ConnectionStore.save(StoredConnections(connections: connections, activeID: imported[0].id))
        AppLogger.connections.info("Imported \(imported.count) connection(s) from Blueprint Conversion Utility")
        status = "Test the Platform API for \(imported[0].displayName)."
        var text = "Imported \(imported.count) connection\(imported.count == 1 ? "" : "s")."
        if missingSecret > 0 { text += " \(missingSecret) need the client secret entered again, because it could not be read from the Keychain." }
        if skipped > 0 { text += " \(skipped) already existed." }
        return text + " Choose Test Platform API next."
    }

    func launch() async {
        status = "Validating saved Platform API connection..."
        guard complete else {
            status = "Platform API configuration is incomplete."
            showConnections = true
            return
        }

        busy = true
        checkingConnection = true
        alert = nil
        platformTested = false
        defer { busy = false; checkingConnection = false }
        let usable = await runAccessChecks()
        if usable {
            platformTested = true
            platformAuthenticationFailed = false
            refreshPlatformCredentialHealth()
            showConnections = false
            status = "Platform API ready. Loading Blueprints..."
            await load()
        } else {
            status = "Platform API connection test failed."
            platformAuthenticationFailed = true
            refreshPlatformCredentialHealth()
            alert = connectionProblem ?? "The Platform API connection test failed."
            showConnections = true
        }
    }

    func save() throws {
        guard complete else {
            throw AppFailure.message(
                "Complete the Platform API URL, Client ID, Client Secret, and Platform Environment ID."
            )
        }
        try persistActiveConnection()
        status = ready ? "Platform API connection passed." : "Saved. Test the Platform API."
        AppLogger.connections.info("Platform API connection settings saved")
    }

    func testPlatform() async {
        busy = true
        checkingConnection = true
        status = "Testing Platform API..."
        alert = nil
        defer { busy = false; checkingConnection = false }
        let usable = await runAccessChecks()
        if usable {
            platformTested = true
            platformAuthenticationFailed = false
            refreshPlatformCredentialHealth()
            if let problem = limitedAccessProblem {
                status = "Connected with limited access: \(problem)"
            } else {
                status = "Platform API connection and Blueprint access passed."
            }
            AppLogger.connections.info("Platform API test passed; limitedAccess=\(self.limitedAccessProblem != nil)")
        } else {
            platformTested = false
            platformAuthenticationFailed = true
            refreshPlatformCredentialHealth()
            alert = connectionProblem ?? "The Platform API connection test failed."
            status = "Platform API connection test failed."
            AppLogger.connections.error("Platform API test failed: \(self.connectionProblem ?? "unknown", privacy: .private)")
        }
    }

    /// Read-only checks of the token, device groups and Blueprints. Changes nothing in Jamf.
    /// Returns true when the token and Blueprint read access work, the minimum the app needs.
    private func runAccessChecks() async -> Bool {
        let platform: PlatformClient
        do {
            platform = try makePlatform()
        } catch {
            permissionReport = [PermissionCheck(capability: .token, state: .failed(error.localizedDescription))]
            return false
        }
        var checks = await platform.probeReadAccess()
        for capability in PlatformCapability.allCases where capability.checkedWhenUsed {
            checks.append(PermissionCheck(capability: capability, state: .notChecked("Checked when used. If Jamf refuses it, the app tells you to grant \(capability.grant).")))
        }
        let order = PlatformCapability.allCases
        permissionReport = checks.sorted { (order.firstIndex(of: $0.capability) ?? 0) < (order.firstIndex(of: $1.capability) ?? 0) }
        let tokenOK = permissionReport.first { $0.capability == .token }?.isOK == true
        let blueprintsOK = permissionReport.first { $0.capability == .blueprintsRead }?.isOK == true
        return tokenOK && blueprintsOK
    }

    /// First problem found by the last test, in plain language.
    var connectionProblem: String? {
        permissionReport.compactMap { $0.problem }.first
    }

    /// A read capability that is missing even though the connection works.
    var limitedAccessProblem: String? {
        guard platformTested else { return nil }
        return permissionReport.first { !$0.isOK && !$0.capability.checkedWhenUsed && $0.problem != nil }?.problem
    }

    var permissionReportText: String {
        permissionReport.map { check in
            let state: String
            switch check.state {
            case .ok: state = "OK"
            case .denied(let issue): state = "Denied: \(issue.details)"
            case .failed(let text): state = "Failed: \(text)"
            case .notChecked(let text): state = "Not checked: \(text)"
            }
            return "\(check.capability.title): \(state)"
        }.joined(separator: "\n")
    }

    /// Loads the device groups (for the scope editor) and the Blueprint list.
    func load() async {
        guard ready else { showConnections = true; return }
        // Device groups are only needed by the scope editor, so they load alongside the blueprint list
        // instead of holding it up.
        let groups = Task { await loadGroups() }
        await loadExplorerList()
        _ = groups
        if explorerMessage == nil {
            status = "Loaded \(explorerBlueprints.count) Blueprint(s) from \(activeConnectionName)."
        }
    }

    private func loadGroups() async {
        var loaded: [DeviceGroup] = []
        var page = 0
        let connection = activeConnectionID
        do {
            let platform = try makePlatform()
            while page < 50 {
                let result = try await platform.groups(page: page, pageSize: groupPageSize)
                let known = Set(loaded.map(\.id))
                let additions = result.groups.filter { !known.contains($0.id) }
                loaded += additions
                page += 1
                if !result.hasMore || additions.isEmpty { break }
            }
            guard connection == activeConnectionID else { return }
            allGroups = loaded
            AppLogger.groups.info("Loaded \(loaded.count) Platform groups")
        } catch {
            // The scope editor then shows groups by ID; the header explains the missing permission.
            AppLogger.errors.error("Device groups failed to load: \(error.localizedDescription, privacy: .private)")
        }
    }

    func makePlatform() throws -> PlatformClient {
        try PlatformClient(
            url: settings.platformURL,
            clientID: settings.platformClientID,
            clientSecret: platformSecret,
            environmentID: settings.environmentID
        )
    }

    func refreshPlatformCredentialHealth(now: Date = Date()) {
        platformCredentialHealth = PlatformCredentialEvaluator.evaluate(
            expirationDate: settings.integrationExpirationDate,
            warningDays: settings.expiryWarningDays,
            authenticationPassed: platformTested,
            authenticationFailed: platformAuthenticationFailed,
            now: now
        )
    }

    var credentialHealthText: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        switch platformCredentialHealth {
        case .notConfigured:
            return settings.integrationExpirationDate == nil
                ? "Credential expiration date not configured"
                : "Credential expiration configured; test Platform API"
        case let .valid(days, date):
            return "Platform credentials expire \(formatter.string(from: date)) · \(days) days remaining"
        case let .expiringSoon(days, date):
            return "Platform credentials expire soon · \(formatter.string(from: date)) · \(days) days remaining"
        case let .expired(_, date):
            return "Platform credentials expired · \(formatter.string(from: date))"
        case .authenticationFailed:
            return "Platform credentials invalid · Authentication failed"
        }
    }

    func checkForAppUpdatesIfDue() async {
        let defaults = UserDefaults.standard
        let now = Date()
        let lastSuccess = defaults.object(
            forKey: "BlueprintsExplorer.LastSuccessfulAppUpdateCheck"
        ) as? Date
        let lastAttempt = defaults.object(
            forKey: "BlueprintsExplorer.LastAppUpdateCheckAttempt"
        ) as? Date
        let successInterval: TimeInterval = 7 * 24 * 60 * 60
        let failureInterval: TimeInterval = 24 * 60 * 60

        if let lastSuccess,
           now.timeIntervalSince(lastSuccess) < successInterval {
            return
        }
        if let lastAttempt,
           now.timeIntervalSince(lastAttempt) < failureInterval {
            return
        }
        await checkForAppUpdates(manual: false)
    }

    func checkForAppUpdates(manual: Bool) async {
        let defaults = UserDefaults.standard
        let attemptKey = "BlueprintsExplorer.LastAppUpdateCheckAttempt"
        let successKey = "BlueprintsExplorer.LastSuccessfulAppUpdateCheck"
        defaults.set(Date(), forKey: attemptKey)

        let current = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0.0.0"
        do {
            let update = try await appUpdateService.check(currentVersion: current)
            defaults.set(Date(), forKey: successKey)
            if let update {
                availableUpdate = update
                showUpdateAvailable = true
                AppLogger.connections.notice(
                    "Application update available: current=\(current, privacy: .public), latest=\(update.latestVersion, privacy: .public)"
                )
            } else if manual {
                alert = "Blueprints Explorer \(current) is up to date."
            }
        } catch {
            AppLogger.connections.error(
                "Application update check failed: \(error.localizedDescription, privacy: .private)"
            )
            if manual {
                alert = "Unable to check for updates right now.\n\nThe GitHub Releases page or network connection may be unavailable. Please try again later."
            }
        }
    }

    func downloadAndInstallAvailableUpdate() async {
        guard let update = availableUpdate else { return }
        updateDownloadInProgress = true
        updateDownloadStatus = "Downloading \(update.packageURL.lastPathComponent)..."
        defer { updateDownloadInProgress = false }

        do {
            let packageURL = try await appUpdateService.downloadPackage(for: update)
            updateDownloadStatus = "Opening macOS Installer..."
            let opened = NSWorkspace.shared.open(packageURL)
            guard opened else {
                throw AppFailure.message(
                    "The package was downloaded, but macOS Installer could not be opened. Package: \(packageURL.path)"
                )
            }
            try launchUpdateRelaunchMonitor(
                applicationURL: Bundle.main.bundleURL,
                installedVersion: update.currentVersion
            )
            AppLogger.connections.notice(
                "Downloaded update package to \(packageURL.path, privacy: .public), opened macOS Installer, and started the relaunch monitor"
            )
            showUpdateAvailable = false
            updateDownloadStatus = "Installer opened. The app will close and relaunch after the update is applied."

            // Give SwiftUI enough time to commit the final status and start the
            // detached monitor before terminating the current application.
            try? await Task.sleep(nanoseconds: 400_000_000)
            NSApplication.shared.terminate(nil)
        } catch {
            updateDownloadStatus = "Update download failed."
            alert = error.localizedDescription
            AppLogger.connections.error(
                "Application update download failed: \(error.localizedDescription, privacy: .private)"
            )
        }
    }

    private func launchUpdateRelaunchMonitor(
        applicationURL: URL,
        installedVersion: String
    ) throws {
        let script = #"""
        app="$1"
        old_version="$2"
        deadline=$(( $(date +%s) + 1800 ))

        while [ "$(date +%s)" -lt "$deadline" ]; do
            if [ -d "$app" ]; then
                new_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
                if [ -n "$new_version" ] && [ "$new_version" != "$old_version" ]; then
                    /usr/bin/open "$app"
                    exit 0
                fi
            fi
            /bin/sleep 2
        done
        exit 1
        """#

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", script, "update-relaunch-monitor",
            applicationURL.path, installedVersion
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
