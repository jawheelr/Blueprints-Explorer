import SwiftUI

/// Every deployed blueprint with how many devices succeeded, are pending or failed, and a list of the ones with failures.
struct DeploymentStatusView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// Opens a blueprint in the editor.
    let onOpen: (String) -> Void
    @State private var filter = Filter.all
    @State private var devicesFor: ExplorerBlueprintSummary?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All deployed", failures = "Failures", pending = "Pending"
        var id: String { rawValue }
    }

    private var rows: [ExplorerBlueprintSummary] {
        model.explorerReportable.filter { item in
            let report = model.explorerReports[item.id]
            switch filter {
            case .all: return true
            case .failures: return (report?.failed ?? 0) > 0 || model.explorerReportErrors[item.id] != nil
            case .pending: return (report?.pending ?? 0) > 0
            }
        }
        .sorted {
            let a = model.explorerReports[$0.id]?.failed ?? 0, b = model.explorerReports[$1.id]?.failed ?? 0
            return a != b ? a > b : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var totals: DeploymentReport {
        let all = model.explorerReports.values
        return DeploymentReport(succeeded: all.map(\.succeeded).reduce(0, +), pending: all.map(\.pending).reduce(0, +), failed: all.map(\.failed).reduce(0, +))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Deployment Status").font(.title2.bold())
                Spacer()
                if model.explorerReportsLoading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await model.loadExplorerList(); await model.loadDeploymentReports() } }.disabled(model.explorerReportsLoading || model.explorerLoading)
            }
            HStack(spacing: 18) {
                tile("Succeeded", totals.succeeded, .green, "checkmark.circle.fill")
                tile("Pending", totals.pending, .orange, "clock.fill")
                tile("Failed", totals.failed, .red, "xmark.octagon.fill")
                Spacer()
            }
            Picker("", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().frame(width: 340)
            if rows.isEmpty {
                Text(emptyText).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                List(rows) { item in
                    Button { dismiss(); onOpen(item.id) } label: { row(item) }.buttonStyle(.plain)
                }
            }
            Text("The counts come from Jamf's blueprint report. Devices names the devices behind them and Jamf's reasons for failures; it checks each scoped device, so large groups take a moment.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if let updated = model.explorerReportsUpdated { Text("Updated \(updated.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 640, height: 560)
        .task { if model.explorerReports.isEmpty { await model.loadDeploymentReports() } }
        .sheet(item: $devicesFor) { DeviceResultsView(blueprint: $0).environmentObject(model) }
    }

    private var emptyText: String {
        if model.explorerReportsLoading { return "Loading status..." }
        if model.explorerReportable.isEmpty { return "No blueprint is deployed." }
        switch filter {
        case .all: return "No status yet. Use Refresh."
        case .failures: return "No failures reported."
        case .pending: return "Nothing is pending."
        }
    }

    private func tile(_ title: String, _ value: Int, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).font(.title2)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(value)").font(.title3.bold())
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ item: ExplorerBlueprintSummary) -> some View {
        let report = model.explorerReports[item.id]
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.headline).lineLimit(1)
                Text(item.stateTitle + (item.state.uppercased() == "OUT_OF_DATE" ? " — redeploy to apply your latest changes" : "")).font(.caption).foregroundStyle(.secondary)
                if let problem = model.explorerReportErrors[item.id] {
                    Text("Could not read status: \(problem)").font(.caption).foregroundStyle(.red).lineLimit(2)
                }
            }
            Spacer()
            Button("Devices") { devicesFor = item }.buttonStyle(.bordered).controlSize(.small)
                .help("Name the devices that succeeded, are pending or failed")
            if let report {
                counts(report)
            } else if model.explorerReportErrors[item.id] == nil {
                Text(model.explorerReportsLoading ? "Loading..." : "—").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 3).contentShape(Rectangle())
    }

    /// Succeeded, pending and failed counts as three small badges. Colour is never the only signal.
    func counts(_ report: DeploymentReport) -> some View {
        HStack(spacing: 10) {
            Label("\(report.succeeded)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            Label("\(report.pending)", systemImage: "clock.fill").foregroundStyle(report.pending > 0 ? .orange : .secondary)
            Label("\(report.failed)", systemImage: "xmark.octagon.fill").foregroundStyle(report.failed > 0 ? .red : .secondary)
        }.font(.caption.bold()).labelStyle(.titleAndIcon)
    }
}
