import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.ready {
                BlueprintExplorerView().environmentObject(model)
            } else {
                notReady
            }
            statusBar
        }
        .sheet(isPresented: $model.showConnections) {
            ConnectionsView().environmentObject(model)
        }
        .sheet(isPresented: $model.showBackupSetup) { BackupSetupView().environmentObject(model) }
        .sheet(isPresented: $model.showAbout) { AboutView() }
        .sheet(isPresented: $model.showKB) { KnowledgeBaseView().environmentObject(model) }
        .sheet(isPresented: $model.showAppleSchema) { AppleSchemaBrowserView() }
        .sheet(isPresented: $model.showLogs) { LogsView() }
        .sheet(isPresented: $model.showUpdateAvailable) {
            UpdateAvailableView().environmentObject(model)
        }
        .alert(
            "Blueprints Explorer",
            isPresented: Binding(
                get: { model.alert != nil },
                set: { if !$0 { model.alert = nil } }
            )
        ) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(model.alert ?? "")
        }
        .task {
            await model.launch()
            await model.checkForAppUpdatesIfDue()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_600_000_000_000)
                model.refreshPlatformCredentialHealth()
            }
        }
    }

    private var notReady: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up").font(.system(size: 44)).foregroundStyle(.secondary)
            Text(model.checkingConnection ? "Connecting to Jamf..." : "Connect to Jamf Platform to browse Blueprints.")
                .font(.title3).foregroundStyle(.secondary)
            if !model.checkingConnection {
                Button("Open Connections") { model.showConnections = true }.buttonStyle(.borderedProminent)
                if model.bcuImportAvailable {
                    Text("Blueprint Conversion Utility connections were found. Use Import in Connections to copy them.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 14) {
            AppIconView().frame(width: 52, height: 52)
            VStack(alignment: .leading) {
                Text("Blueprints Explorer").font(.title.bold())
                Text("Inspect and edit Jamf Platform Blueprints on \(model.activeConnectionName). Changes are saved to Jamf only when you choose Save.")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            environmentStatus
            Button { Task { await model.load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .disabled(!model.ready || model.busy || model.explorerLoading || model.explorerWorking)
            Button("Connections") { model.showConnections = true }
        }
        .padding(18)
    }

    /// Green when the connection passed its test, yellow while it is being checked or when access is limited, red otherwise.
    private var statusText: String {
        if model.checkingConnection { return "Checking..." }
        if !model.ready { return "Check connection" }
        return model.limitedAccessProblem == nil ? "API Ready" : "Limited access"
    }
    private var statusColor: Color {
        if model.checkingConnection { return .yellow }
        if !model.ready { return .red }
        return model.limitedAccessProblem == nil ? .green : .orange
    }
    private var statusIcon: String {
        if !model.ready { return "xmark.octagon.fill" }
        return model.limitedAccessProblem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
    }
    private var statusHelp: String {
        if model.checkingConnection { return "Checking the Platform API connection." }
        if let problem = model.limitedAccessProblem ?? model.connectionProblem { return problem + "\n\nClick to open Connections." }
        return model.ready ? "The Platform API connection passed its test." : "Open Connections and test the Platform API."
    }

    private var statusLabel: some View {
        HStack(spacing: 6) {
            if model.checkingConnection { ProgressView().controlSize(.small) }
            else { Image(systemName: statusIcon) }
            Text(statusText)
        }
        .foregroundStyle(statusColor)
        .help(statusHelp)
        .onTapGesture { if !model.checkingConnection && (!model.ready || model.limitedAccessProblem != nil) { model.showConnections = true } }
    }

    /// One connection: the status alone. Several: the status on the left and a name menu
    /// on the right to switch environment.
    @ViewBuilder private var environmentStatus: some View {
        if model.connections.count > 1 {
            HStack(spacing: 10) {
                statusLabel
                Menu {
                    Section("Switch environment") {
                        ForEach(model.connections) { connection in
                            Button {
                                Task { await model.selectConnection(connection.id) }
                            } label: {
                                if connection.id == model.activeConnectionID {
                                    Label("\(connection.displayName) — \(connection.menuDetail)", systemImage: "checkmark")
                                } else {
                                    Text("\(connection.displayName) — \(connection.menuDetail)")
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Manage Connections...") { model.showConnections = true }
                } label: {
                    Text(model.activeConnectionName).lineLimit(1)
                }
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .fixedSize()
                .disabled(model.busy)
                .help("Switch the Jamf Platform environment")
            }
        } else {
            statusLabel
        }
    }

    private var credentialHealthColor: Color {
        switch model.platformCredentialHealth {
        case .valid: return .green
        case .expiringSoon: return .yellow
        case .expired, .authenticationFailed: return .red
        case .notConfigured: return .secondary
        }
    }

    private var credentialHealthIcon: String {
        switch model.platformCredentialHealth {
        case .valid: return "checkmark.circle.fill"
        case .expiringSoon: return "exclamationmark.triangle.fill"
        case .expired, .authenticationFailed: return "xmark.octagon.fill"
        case .notConfigured: return "questionmark.circle.fill"
        }
    }

    private var statusBar: some View {
        HStack {
            if model.busy { ProgressView().controlSize(.small) }
            Text(model.status).font(.caption)
            Spacer(minLength: 20)
            Label(model.credentialHealthText, systemImage: credentialHealthIcon)
                .font(.caption)
                .foregroundStyle(credentialHealthColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .help(model.credentialHealthText)
        }
        .padding(.horizontal, 18)
        .frame(height: 36)
        .background(.bar)
    }
}

struct AppIconView: View {
    var body: some View {
        if let url = Bundle.main.url(forResource: "AppMark", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: "ruler").resizable().scaledToFit().foregroundStyle(.blue)
        }
    }
}
