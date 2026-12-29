import SwiftUI

/// One difference between the blueprint as Jamf holds it and the edited draft.
struct BlueprintChange: Identifiable {
    enum Kind { case added, removed, changed }
    let id = UUID()
    let kind: Kind
    /// Where it is, in words, for example "Step 1 › Component 2 (Passcode) › minimumLength".
    let location: String
    let before: String?
    let after: String?
}

/// Compares two blueprints and describes the differences in plain language. Only the parts that are
/// sent to Jamf on save (name, description, scope and steps) are compared.
enum BlueprintDiff {
    static let comparedKeys = ["name", "description", "scope", "steps"]

    static func changes(from old: [String: Any], to new: [String: Any]) -> [BlueprintChange] {
        var found: [BlueprintChange] = []
        for key in comparedKeys {
            compare(old[key], new[key], path: [.key(key)], old: old, new: new, into: &found)
        }
        return found
    }

    private static func compare(_ a: Any?, _ b: Any?, path: [JSONPathStep], old: [String: Any], new: [String: Any], into found: inout [BlueprintChange]) {
        switch (a, b) {
        case (nil, nil): return
        case (nil, .some(let value)):
            found.append(BlueprintChange(kind: .added, location: location(path, old: old, new: new), before: nil, after: display(value)))
        case (.some(let value), nil):
            found.append(BlueprintChange(kind: .removed, location: location(path, old: old, new: new), before: display(value), after: nil))
        case (.some(let x), .some(let y)):
            if let dx = x as? [String: Any], let dy = y as? [String: Any] {
                for key in Set(dx.keys).union(dy.keys).sorted() {
                    compare(dx[key], dy[key], path: path + [.key(key)], old: old, new: new, into: &found)
                }
            } else if let ax = x as? [Any], let ay = y as? [Any] {
                for index in 0..<max(ax.count, ay.count) {
                    compare(index < ax.count ? ax[index] : nil, index < ay.count ? ay[index] : nil, path: path + [.index(index)], old: old, new: new, into: &found)
                }
            } else if !JSONTree.equal(x, y) {
                found.append(BlueprintChange(kind: .changed, location: location(path, old: old, new: new), before: display(x), after: display(y)))
            }
        }
    }

    /// "Step 2 (Name) › Component 1 (Passcode) › setting".
    static func location(_ path: [JSONPathStep], old: [String: Any], new: [String: Any]) -> String {
        var parts: [String] = []
        var index = 0
        func lookup(_ upTo: Int, _ field: String) -> String? {
            let full = Array(path[0..<upTo]) + [.key(field)]
            return (JSONTree.value(in: new, at: full) as? String) ?? (JSONTree.value(in: old, at: full) as? String)
        }
        while index < path.count {
            switch path[index] {
            case .key("steps") where index + 1 < path.count:
                if case .index(let n) = path[index + 1] {
                    let name = lookup(index + 2, "name").flatMap { $0.isEmpty ? nil : $0 }
                    parts.append("Step \(n + 1)" + (name.map { " (\($0))" } ?? ""))
                    index += 2; continue
                }
                parts.append("steps")
            case .key("components") where index + 1 < path.count:
                if case .index(let n) = path[index + 1] {
                    let type = lookup(index + 2, "identifier").map { BlueprintExplorerView.friendly($0) }
                    parts.append("Component \(n + 1)" + (type.map { " (\($0))" } ?? ""))
                    index += 2; continue
                }
                parts.append("components")
            case .key("deviceGroups"): parts.append("Scope: device groups")
            case .key(let key): parts.append(key)
            case .index(let n): parts.append("item \(n + 1)")
            }
            index += 1
        }
        return parts.joined(separator: " › ")
    }

    static func display(_ value: Any) -> String {
        if let text = value as? String { return text.isEmpty ? "(empty)" : text }
        if JSONTree.isBool(value) { return (value as? Bool) == true ? "true" : "false" }
        if let number = value as? NSNumber { return number.stringValue }
        let compact = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\(value)"
        return compact.count > 240 ? String(compact.prefix(240)) + "…" : compact
    }
}

/// Shown when the user chooses Save: lists exactly what will change in Jamf and waits for approval.
struct ChangeReviewView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let action: ExplorerAction
    @State private var changes: [BlueprintChange] = []

    private var added: Int { changes.filter { $0.kind == .added }.count }
    private var removed: Int { changes.filter { $0.kind == .removed }.count }
    private var edited: Int { changes.filter { $0.kind == .changed }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "doc.badge.gearshape").font(.largeTitle).foregroundStyle(.indigo)
                VStack(alignment: .leading) {
                    Text("Review your changes").font(.title2.bold())
                    Text((model.explorerDraft?["name"] as? String) ?? "Blueprint").foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    pill("\(added) added", .green); pill("\(edited) changed", .orange); pill("\(removed) removed", .red)
                }
            }
            Text(action.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.explorerSelectedState == "DEPLOYED" && action == .save {
                Label("This blueprint is deployed. After saving it shows Out of date until it is deployed again.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
            let warnings = model.explorerIssues.filter { $0.severity == .warning }
            if !warnings.isEmpty {
                Label("Warnings (you can still save): " + warnings.prefix(4).map(\.message).joined(separator: " "), systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if changes.isEmpty {
                Text("Nothing in the name, description, scope or steps differs from Jamf.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) { ForEach(changes) { row($0) } }.padding(2)
                }
                .frame(minHeight: 220, maxHeight: 420)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
            }
            HStack {
                Text("Nothing is sent to Jamf until you approve.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { model.explorerPendingAction = nil; dismiss() }.keyboardShortcut(.cancelAction)
                Button(action.title) {
                    let chosen = action
                    dismiss()
                    Task { await model.confirmExplorerAction(chosen) }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(changes.isEmpty)
            }
        }
        .padding(22).frame(width: 720)
        .onAppear {
            if let old = model.explorerOriginal, let new = model.explorerDraft { changes = BlueprintDiff.changes(from: old, to: new) }
        }
    }

    private func pill(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.18))).foregroundStyle(color)
    }

    private func row(_ change: BlueprintChange) -> some View {
        let (symbol, color): (String, Color) = {
            switch change.kind {
            case .added: return ("plus.circle.fill", .green)
            case .removed: return ("minus.circle.fill", .red)
            case .changed: return ("pencil.circle.fill", .orange)
            }
        }()
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 3) {
                Text(change.location).font(.callout.bold())
                if let before = change.before {
                    Text("− " + before).font(.caption.monospaced()).foregroundStyle(.red)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.red.opacity(0.08)).textSelection(.enabled)
                }
                if let after = change.after {
                    Text("+ " + after).font(.caption.monospaced()).foregroundStyle(.green)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.green.opacity(0.08)).textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.05)))
    }
}
