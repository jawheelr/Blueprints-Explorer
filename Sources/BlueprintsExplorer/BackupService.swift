import SwiftUI
import AppKit

/// Writes copies of blueprints to a folder the user chose, so a bad edit can always be undone by hand.
enum BlueprintBackup {
    static let folderKey = "backupFolderPath"
    static let automaticKey = "backupAutomatic"
    static let keepKey = "backupKeep"
    /// Versions kept per blueprint when the user has not chosen. Zero means keep everything.
    static let defaultKeep = 10
    static let keepChoices = [1, 3, 5, 10, 25, 50, 0]

    static func keepLabel(_ keep: Int) -> String { keep == 0 ? "Keep all" : (keep == 1 ? "1 version" : "\(keep) versions") }

    /// Where the folder picker starts. The user still has to confirm a folder.
    static var suggestedFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Blueprints Explorer Backups", isDirectory: true)
    }

    /// True when the folder exists and can be written to.
    static func isUsable(_ path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            && FileManager.default.isWritableFile(atPath: path)
    }

    /// Makes the folder if needed and proves it can be written, so a bad choice is caught at setup, not at the first edit.
    static func prepare(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let probe = url.appendingPathComponent(".write-test-\(UUID().uuidString)")
        try Data("ok".utf8).write(to: probe)
        try FileManager.default.removeItem(at: probe)
    }

    /// Replaces characters that cannot be in a file name and keeps names to a sensible length.
    static func safeName(_ text: String) -> String {
        let cleaned = text.components(separatedBy: CharacterSet(charactersIn: "/:\\\n\r\t")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = String(cleaned.prefix(80)).trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    static func stamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter.string(from: date)
    }

    /// Saves one blueprint as pretty JSON and returns the file. `directory` overrides the per-connection folder.
    @discardableResult
    static func write(_ blueprint: [String: Any], folder: String, connection: String, directory: URL? = nil, stamp: String = stamp()) throws -> URL {
        let target = directory ?? URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(safeName(connection), isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let name = safeName((blueprint["name"] as? String) ?? "Blueprint")
        var file = target.appendingPathComponent("\(name) - \(stamp).json")
        var copy = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = target.appendingPathComponent("\(name) - \(stamp) (\(copy)).json")
            copy += 1
        }
        let text = JSONTree.prettyString(blueprint)
        guard !text.isEmpty else { throw AppFailure.message("The blueprint could not be turned into JSON.") }
        try Data(text.utf8).write(to: file, options: .atomic)
        return file
    }
    // MARK: Versions

    struct Version: Identifiable {
        let url: URL
        let date: Date
        /// True when the file came from a Back Up All Blueprints folder.
        let fromFullBackup: Bool
        let name: String
        let stepCount: Int
        var id: URL { url }
    }

    private static let stampFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }()

    private static let stampPattern = try! NSRegularExpression(pattern: "(\\d{4}-\\d{2}-\\d{2} \\d{2}-\\d{2}-\\d{2})")
    private static let fullFolderPattern = try! NSRegularExpression(pattern: "^All blueprints \\d{4}-\\d{2}-\\d{2} \\d{2}-\\d{2}-\\d{2}( \\(\\d+\\))?$")

    static func date(inName name: String) -> Date? {
        let range = NSRange(name.startIndex..., in: name)
        guard let match = stampPattern.firstMatch(in: name, range: range), let r = Range(match.range(at: 1), in: name) else { return nil }
        return stampFormat.date(from: String(name[r]))
    }

    private static func connectionFolder(_ folder: String, _ connection: String) -> URL {
        URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(safeName(connection), isDirectory: true)
    }

    private static func isFullFolder(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return fullFolderPattern.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
    }

    private static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Every saved copy of one blueprint (matched by its id, not its name), newest first.
    static func versions(of id: String, folder: String, connection: String) -> [Version] {
        let fm = FileManager.default
        let base = connectionFolder(folder, connection)
        guard let entries = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey]) else { return [] }
        var found: [Version] = []
        func consider(_ url: URL, full: Bool, fallback: Date?) {
            guard url.pathExtension.lowercased() == "json", let object = read(url), object["id"] as? String == id else { return }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let date = date(inName: full ? url.deletingLastPathComponent().lastPathComponent : url.lastPathComponent) ?? fallback ?? modified ?? .distantPast
            found.append(Version(url: url, date: date, fromFullBackup: full, name: (object["name"] as? String) ?? url.deletingPathExtension().lastPathComponent,
                                 stepCount: (object["steps"] as? [Any])?.count ?? 0))
        }
        for entry in entries {
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            if isDirectory {
                guard isFullFolder(entry), let inner = try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil) else { continue }
                inner.forEach { consider($0, full: true, fallback: nil) }
            } else {
                consider(entry, full: false, fallback: nil)
            }
        }
        return found.sorted { $0.date > $1.date }
    }

    /// Moves the oldest saved copies of one blueprint to the Trash so only `keep` remain. Returns how many were removed.
    @discardableResult
    static func prune(id: String, folder: String, connection: String, keep: Int) -> Int {
        guard keep > 0 else { return 0 }
        let singles = versions(of: id, folder: folder, connection: connection).filter { !$0.fromFullBackup }
        guard singles.count > keep else { return 0 }
        var removed = 0
        for old in singles.dropFirst(keep) where (try? FileManager.default.trashItem(at: old.url, resultingItemURL: nil)) != nil { removed += 1 }
        return removed
    }

    /// Moves the oldest "All blueprints" folders to the Trash so only `keep` remain.
    @discardableResult
    static func pruneFullBackups(folder: String, connection: String, keep: Int) -> Int {
        guard keep > 0, let entries = try? FileManager.default.contentsOfDirectory(at: connectionFolder(folder, connection), includingPropertiesForKeys: nil) else { return 0 }
        let full = entries.filter(isFullFolder).sorted { $0.lastPathComponent > $1.lastPathComponent }
        var removed = 0
        for old in full.dropFirst(keep) where (try? FileManager.default.trashItem(at: old, resultingItemURL: nil)) != nil { removed += 1 }
        return removed
    }

    /// Reads a backup file for restoring.
    static func load(_ url: URL) throws -> [String: Any] {
        guard let object = read(url), object["steps"] != nil else { throw AppFailure.message("This file is not a blueprint backup.") }
        return object
    }
}

extension AppModel {
    /// Backups are ready: a usable folder has been chosen.
    var backupConfigured: Bool { BlueprintBackup.isUsable(backupFolderPath) }

    func saveBackupSettings(folder: String, automatic: Bool, keep: Int) {
        backupFolderPath = folder
        backupAutomatic = automatic
        backupKeep = keep
        UserDefaults.standard.set(keep, forKey: BlueprintBackup.keepKey)
        UserDefaults.standard.set(folder, forKey: BlueprintBackup.folderKey)
        UserDefaults.standard.set(automatic, forKey: BlueprintBackup.automaticKey)
    }

    /// Saves the untouched Jamf copy the first time an opened blueprint is edited, when automatic backup is on.
    func autoBackupBeforeFirstEdit() {
        guard backupAutomatic, let folder = backupFolderPath, let original = explorerOriginal,
              let id = original["id"] as? String, id == explorerSelectedID else { return }
        let key = "\(id)|\(original["updated"] as? String ?? "")"
        guard key != explorerBackedUpKey, explorerDirty else { return }
        explorerBackedUpKey = key
        do {
            let file = try BlueprintBackup.write(original, folder: folder, connection: activeConnectionName)
            let trimmed = BlueprintBackup.prune(id: id, folder: folder, connection: activeConnectionName, keep: backupKeep)
            explorerMessage = "Backed up the original to \(file.path) before your first edit." + pruneNote(trimmed)
            AppLogger.blueprint.notice("Explorer backed up a blueprint before editing")
        } catch {
            explorerMessage = "The automatic backup failed, so your edit is not backed up: \(error.localizedDescription)"
            AppLogger.errors.error("Explorer backup failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    /// Manual backup of the open blueprint as Jamf holds it, not including unsaved edits.
    func backUpSelectedBlueprint() {
        guard let folder = backupFolderPath, backupConfigured else { showBackupSetup = true; return }
        guard let original = explorerOriginal else { explorerMessage = "Open a blueprint first."; return }
        do {
            let file = try BlueprintBackup.write(original, folder: folder, connection: activeConnectionName)
            let trimmed = (original["id"] as? String).map { BlueprintBackup.prune(id: $0, folder: folder, connection: activeConnectionName, keep: backupKeep) } ?? 0
            explorerMessage = "Backed up \((original["name"] as? String) ?? "the blueprint") to \(file.path)." + pruneNote(trimmed)
        } catch {
            explorerMessage = "The backup failed: \(error.localizedDescription)"
        }
    }

    /// Backs up every blueprint on the connection into one new, timestamped folder.
    func backUpAllBlueprints() async {
        guard let folder = backupFolderPath, backupConfigured else { showBackupSetup = true; return }
        guard !explorerWorking else { explorerMessage = "Another action is still running. Wait for it to finish."; return }
        let generation = explorerGeneration
        explorerWorking = true
        defer { if generation == explorerGeneration { explorerWorking = false } }
        do {
            let platform = try makePlatform()
            explorerMessage = "Listing blueprints..."
            let list = try await platform.listBlueprints()
            let stamp = BlueprintBackup.stamp()
            let target = URL(fileURLWithPath: folder, isDirectory: true)
                .appendingPathComponent(BlueprintBackup.safeName(activeConnectionName), isDirectory: true)
                .appendingPathComponent("All blueprints \(stamp)", isDirectory: true)
            var saved = 0, failed: [String] = []
            for (index, item) in list.enumerated() {
                guard generation == explorerGeneration else { return }
                explorerMessage = "Backing up \(index + 1) of \(list.count): \(item.name)"
                do {
                    let data = try await platform.blueprintJSON(id: item.id)
                    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AppFailure.message("unexpected format") }
                    try BlueprintBackup.write(object, folder: folder, connection: activeConnectionName, directory: target, stamp: stamp)
                    saved += 1
                } catch { failed.append(item.name) }
            }
            let trimmed = BlueprintBackup.pruneFullBackups(folder: folder, connection: activeConnectionName, keep: backupKeep)
            explorerMessage = "Backed up \(saved) of \(list.count) blueprints to \(target.path)." + pruneNote(trimmed, noun: "full backup")
                + (failed.isEmpty ? "" : " These could not be backed up: " + failed.joined(separator: ", ") + ".")
            AppLogger.blueprint.notice("Explorer backed up \(saved) blueprint(s), \(failed.count) failed")
        } catch {
            guard generation == explorerGeneration else { return }
            explorerMessage = "Back up failed: \(error.localizedDescription)"
        }
    }

    private func pruneNote(_ count: Int, noun: String = "older version") -> String {
        count == 0 ? "" : " Moved \(count) \(noun)\(count == 1 ? "" : "s") to the Trash to keep the newest \(backupKeep)."
    }

    /// Puts a saved copy into the editor as unsaved edits. Jamf is not changed until the user saves.
    func restoreBackup(_ backup: [String: Any]) {
        guard backupConfigured else { showBackupSetup = true; return }
        guard let current = explorerDraft, let id = explorerSelectedID else { explorerMessage = "Open a blueprint first."; return }
        guard (backup["id"] as? String) == nil || (backup["id"] as? String) == id else {
            explorerMessage = "That backup belongs to a different blueprint, so it was not loaded."
            return
        }
        var restored = current
        for key in BlueprintDiff.comparedKeys { if let value = backup[key] { restored[key] = value } else { restored.removeValue(forKey: key) } }
        explorerDraft = restored
        explorerMessage = explorerDirty
            ? "Loaded the backup into the editor. Review it, then choose Save Changes to send it to Jamf (you will see every difference first)."
            : "That backup matches what Jamf holds now, so nothing changed."
    }

    func showBackupsInFinder() {
        guard let folder = backupFolderPath, backupConfigured else { showBackupSetup = true; return }
        NSWorkspace.shared.open(URL(fileURLWithPath: folder, isDirectory: true))
    }
}

/// Where backups go and whether they happen on their own. Editing stays locked until a folder is chosen.
struct BackupSetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var path = ""
    @State private var automatic = true
    @State private var keep = BlueprintBackup.defaultKeep
    @State private var problem: String?

    private var usable: Bool { BlueprintBackup.isUsable(path) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "externaldrive.badge.timemachine").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment: .leading) {
                    Text("Set up backups").font(.title2.bold())
                    Text("Keep a copy of a blueprint on this Mac before you change it.").foregroundStyle(.secondary)
                }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Backup folder").font(.headline)
                    HStack {
                        TextField("Choose a folder", text: $path).textFieldStyle(.roundedBorder).disabled(true)
                        Button("Choose Folder…") { choose() }
                        Button("Use Suggested") { path = BlueprintBackup.suggestedFolder.path; validate() }
                            .help(BlueprintBackup.suggestedFolder.path)
                    }
                    if let problem { Label(problem, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.caption) }
                    else if usable { Label("This folder can be used.", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption) }
                    else { Text("Backups go in a subfolder for each connection.").font(.caption).foregroundStyle(.secondary) }
                }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox {
                Toggle(isOn: $automatic) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automatic backup before my first edit").font(.headline)
                        Text("When you change a blueprint, the untouched copy from Jamf is saved first. You can also back up any time with the Back Up button or the Blueprints menu.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(6)
            }
            GroupBox {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Versions to keep").font(.headline)
                        Text("Each blueprint keeps this many saved copies. When a new one is made, the oldest extra copies are moved to the Trash. \"Keep all\" never removes anything.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Picker("Versions to keep", selection: $keep) {
                        ForEach(BlueprintBackup.keepChoices, id: \.self) { Text(BlueprintBackup.keepLabel($0)).tag($0) }
                    }.labelsHidden().frame(width: 130)
                }.padding(6)
            }
            Text("Editing is turned off until a backup folder is set.").font(.callout).foregroundStyle(.orange)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save and Continue") { save() }.buttonStyle(.borderedProminent).disabled(!usable).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 600)
        .onAppear { path = model.backupFolderPath ?? ""; automatic = model.backupAutomatic; keep = model.backupKeep; if !path.isEmpty { validate() } }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = "Choose"; panel.message = "Choose the folder where blueprint backups are saved."
        panel.directoryURL = path.isEmpty ? BlueprintBackup.suggestedFolder.deletingLastPathComponent() : URL(fileURLWithPath: path)
        if panel.runModal() == .OK, let url = panel.url { path = url.path; validate() }
    }

    private func validate() {
        do { try BlueprintBackup.prepare(URL(fileURLWithPath: path, isDirectory: true)); problem = nil }
        catch { problem = "Cannot write to this folder: \(error.localizedDescription)" }
    }

    private func save() {
        validate()
        guard problem == nil else { return }
        model.saveBackupSettings(folder: path, automatic: automatic, keep: keep)
        dismiss()
    }
}


/// Lists saved copies of the open blueprint and loads one into the editor.
struct RestoreBackupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [BlueprintBackup.Version] = []
    @State private var loading = true
    @State private var selected: URL?
    @State private var problem: String?

    private static let dateFormat: DateFormatter = {
        let formatter = DateFormatter(); formatter.dateStyle = .medium; formatter.timeStyle = .medium; return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.uturn.backward.circle.fill").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment: .leading) {
                    Text("Restore from a backup").font(.title2.bold())
                    Text((model.explorerDraft?["name"] as? String) ?? "Blueprint").foregroundStyle(.secondary)
                }
            }
            Text("The chosen copy is loaded into the editor as unsaved edits. Jamf is not changed until you choose Save Changes, and you will see every difference first.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.explorerDirty {
                Label("You have unsaved edits. Restoring replaces them.", systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
            }
            if !model.backupConfigured {
                Label("Choose a backup folder first.", systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(.orange)
            } else if loading {
                ProgressView("Looking for backups…").frame(maxWidth: .infinity, minHeight: 120)
            } else if versions.isEmpty {
                Text("No backups of this blueprint were found in the backup folder yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                List(versions, selection: $selected) { version in
                    HStack {
                        Image(systemName: version.fromFullBackup ? "square.stack.3d.up.fill" : "doc.text.fill").foregroundStyle(version.fromFullBackup ? .purple : .teal)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Self.dateFormat.string(from: version.date)).font(.body)
                            Text("\(version.stepCount) step\(version.stepCount == 1 ? "" : "s") · " + (version.fromFullBackup ? "From Back Up All Blueprints" : "Backup of this blueprint"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.tag(version.url)
                }.frame(minHeight: 200, maxHeight: 300)
            }
            if let problem { Label(problem, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.caption) }
            HStack {
                Button("Choose a File…") { chooseFile() }
                Button("Show in Finder") { model.showBackupsInFinder() }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Load Into Editor") { restore() }.buttonStyle(.borderedProminent)
                    .disabled(selected == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 600)
        .task {
            guard let id = model.explorerSelectedID, let folder = model.backupFolderPath else { loading = false; return }
            let connection = model.activeConnectionName
            versions = await Task.detached { BlueprintBackup.versions(of: id, folder: folder, connection: connection) }.value
            selected = versions.first?.url
            loading = false
        }
    }

    private func restore() {
        guard let url = selected else { return }
        load(url)
    }

    private func load(_ url: URL) {
        do {
            let backup = try BlueprintBackup.load(url)
            model.restoreBackup(backup)
            dismiss()
        } catch { problem = error.localizedDescription }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowedContentTypes = [.json]
        panel.message = "Choose a blueprint backup file."
        if let folder = model.backupFolderPath { panel.directoryURL = URL(fileURLWithPath: folder) }
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }
}
