import SwiftUI
import AppKit

@main
struct BlueprintsExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(model).frame(minWidth: 1180, minHeight: 720)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Blueprints Explorer") { model.showAbout = true }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Connections...") { model.showConnections = true }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) { EmptyView() }
            CommandGroup(replacing: .help) {
                Button("Knowledge Base") { model.showKB = true }
                Button("Apple Schema Browser") { model.showAppleSchema = true }
                Button("View Logs") { model.showLogs = true }
                Divider()
                Button("Check for Updates...") { Task { await model.checkForAppUpdates(manual: true) } }
                Button("Blueprints Explorer on GitHub") { NSWorkspace.shared.open(AppUpdateService.repositoryURL) }
            }
            CommandMenu("Blueprints") {
                Button("Refresh Blueprints") { Task { await model.load() } }
                    .keyboardShortcut("r")
                    .disabled(!model.ready || model.busy)
                Divider()
                Button("Back Up All Blueprints...") { Task { await model.backUpAllBlueprints() } }
                    .disabled(!model.ready || model.busy || model.explorerWorking)
                Button("Back Up Selected Blueprint") { model.backUpSelectedBlueprint() }
                    .disabled(!model.ready || model.explorerOriginal == nil)
                Button("Backup Settings...") { model.showBackupSetup = true }
                Button("Show Backups in Finder") { model.showBackupsInFinder() }
            }
        }
    }
}
