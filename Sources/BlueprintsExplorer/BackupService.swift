import SwiftUI
import AppKit

/// Writes copies of blueprints to a folder the user chose, so a bad edit can always be undone by hand.
enum BlueprintBackup {
    static let folderKey = "backupFolderPath"
    static let automaticKey = "backupAutomatic"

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
}

extension AppModel {
    /// Backups are ready: a usable folder has been chosen.
    var backupConfigured: Bool { BlueprintBackup.isUsable(backupFolderPath) }

    func saveBackupSettings(folder: String, automatic: Bool) {
        backupFolderPath = folder
        backupAutomatic = automatic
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
            explorerMessage = "Backed up the original to \(file.path) before your first edit."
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
            explorerMessage = "Backed up \((original["name"] as? String) ?? "the blueprint") to \(file.path)."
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
            explorerMessage = "Backed up \(saved) of \(list.count) blueprints to \(target.path)."
                + (failed.isEmpty ? "" : " These could not be backed up: " + failed.joined(separator: ", ") + ".")
            AppLogger.blueprint.notice("Explorer backed up \(saved) blueprint(s), \(failed.count) failed")
        } catch {
            guard generation == explorerGeneration else { return }
            explorerMessage = "Back up failed: \(error.localizedDescription)"
        }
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
            Text("Editing is turned off until a backup folder is set.").font(.callout).foregroundStyle(.orange)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save and Continue") { save() }.buttonStyle(.borderedProminent).disabled(!usable).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 600)
        .onAppear { path = model.backupFolderPath ?? ""; automatic = model.backupAutomatic; if !path.isEmpty { validate() } }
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
        model.saveBackupSettings(folder: path, automatic: automatic)
        dismiss()
    }
}
