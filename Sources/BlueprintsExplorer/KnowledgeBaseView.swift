import SwiftUI
import AppKit

private enum KBTopic: String, CaseIterable, Identifiable {
    case explorer = "Blueprints Explorer"
    case platform = "Platform API"
    case troubleshooting = "Troubleshooting"
    case updates = "Updates and Support"
    var id: String { rawValue }
}

struct KnowledgeBaseView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: KBTopic? = .explorer

    var body: some View {
        NavigationSplitView {
            List(KBTopic.allCases, selection: $selection) { topic in
                Label(topic.rawValue, systemImage: icon(for: topic)).tag(topic)
            }
            .navigationTitle("Knowledge Base")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    article(selection ?? .explorer)
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(28)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Project on GitHub") {
                    NSWorkspace.shared.open(AppUpdateService.repositoryURL)
                }
                Button("Check for Updates") { Task { await model.checkForAppUpdates(manual: true) } }
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(14)
            .background(.bar)
        }
        .frame(width: 980, height: 700)
    }

    @ViewBuilder
    private func article(_ topic: KBTopic) -> some View {
        switch topic {
        case .explorer:
            heading("Blueprints Explorer", "Inspect and edit Blueprints that already exist in Jamf")
            paragraph("Blueprints Explorer works on the Blueprints already on the active connection, however they were created. Use it to review what a Blueprint contains, fix a setting, change its scope, or deploy and undeploy it. It is especially useful for components that Jamf's own Blueprint page shows only as \"Access this content through the blueprints API.\"")
            subsection("Opening the Explorer")
            bullets([
                "Blueprints Explorer is the main window. It opens on the active connection and loads its Blueprints.",
                "It needs a working Platform connection. Until the header shows API Ready, open Connections to set one up.",
                "Switching environments clears everything that was loaded, so nothing from another tenant stays on screen."
            ])
            subsection("Finding a Blueprint")
            paragraph("The left list shows every Blueprint with a state badge: Deployed, Not deployed, or Out of date. Search matches the name and description. Refresh (Command-R) reloads the list from Jamf. Selecting a Blueprint opens it in the outline and editor.")
            subsection("The outline")
            bullets([
                "Details: name, description, Blueprint ID, last updated, and deployment state.",
                "Scope: the device groups the Blueprint applies to.",
                "Each Step: its name and activation conditions.",
                "Each Component under a step: its settings."
            ])
            subsection("Editing scope")
            paragraph("Scope lists the groups by name and ID. Remove a group with the minus button, or choose Add group to pick from the groups loaded for this connection. A Blueprint must keep at least one group. A group this app cannot name is shown by ID and is kept, never dropped silently.")
            subsection("Editing activation conditions")
            paragraph("Each step has the same visual condition editor used when creating a Blueprint: add conditions, choose Match all or Match any, and see the predicate below. Switch to Text for syntax the visual editor cannot show; the text is saved exactly as written. Removing every condition makes the step always active.")
            subsection("Editing component settings")
            bullets([
                "Settings tab: each key shows a control that fits its type. Toggles for true/false, number fields for numbers, pickers where Apple defines the allowed choices, and text fields for everything else.",
                "Descriptions, ranges and Apple's friendly names appear under each setting when this app can match the component to Apple's Device Management schema.",
                "Add setting lists the schema keys the component does not have yet. The minus button removes a key from the component.",
                "Lists and nested dictionaries expand in place. Add Item appends an entry shaped like the existing ones.",
                "Raw JSON tab: edit the component's whole configuration as JSON for components or keys with no schema match. Choose Apply JSON to bring the edit into the form. Apply stays disabled while the text is not a valid JSON object.",
                "Whole numbers stay whole numbers, and true/false values stay true/false."
            ])
            note("Jamf validates component settings loosely, so a value can be accepted by the API and still not do what you expect. Check the Apple description and test on a non-production Blueprint first.")
            subsection("Adding steps, components and settings")
            bullets([
                "Add step with... and Add component to... in the outline offer every component Jamf documents and your tenant supports. A new one is created already filled in with the documented defaults and required settings.",
                "Apple configuration profile payload... and Apple declaration... open a searchable list of Apple's definitions. Jamf does not accept com.apple.font or com.apple.webClip.managed payloads, so they are left out.",
                "In a component, Add setting lists the settings that are not set yet, required ones first. Add all required settings fills in every missing required one. Add Item on a list creates an item with its required parts filled in.",
                "Add custom setting... lets you add a name and value that no documentation describes. It is flagged because nothing can check it.",
                "The ... menu beside a step or component moves it up or down, or removes it. Removing only changes the draft until you save, and Revert brings it back.",
                "A blueprint can have at most 10 steps, and a step 1 to 100 components. Autofill never overwrites a value you typed."
            ])
            subsection("Deployment status and failures")
            bullets([
                "Deployment Status in the footer opens a list of every deployed blueprint with how many devices succeeded, are pending or failed. Failures sort first, and the Failures and Pending tabs narrow the list. Click a blueprint to open it.",
                "The blueprint list shows the same counts under each name, and they refresh after you deploy or undeploy.",
                "Devices (on each row, and in the footer for the open blueprint) names the devices that failed, are pending or succeeded. Filter by result, search by name, or copy the names or a CSV.",
                "Open Error details on a failed device for each failed setting: the step and component, Jamf's error code and message, the channel and the declaration identifier. Copy Error Report copies one device, and Copy Failed Report copies every failed device.",
                "Large groups load a page of 100 devices at a time. Check next 100 adds the next page, Check all remaining does the rest (Stop ends it early), and up to 20,000 devices in scope can be listed. Filters and search apply to the devices checked so far.",
                "Counts need blueprints:read. Devices also needs devices:read and declarations:read (and device-groups:read) on the API client. Test Platform API checks them, and the Devices window warns and names what to grant if one is missing."
            ])
            subsection("Home Screen Layout: apps and web clips")
            bullets([
                "In a Home Screen Layout payload, the Dock and each page have Add app or web clip... It opens a search over your Jamf Pro apps and Apple's built-in apps. Search by name or bundle ID, click several apps to select them, then add them together.",
                "If an app is not listed, type its bundle ID in the search box and choose Use this bundle ID as typed. The Web Clip tab takes a name and a web address that starts with https:// or http://.",
                "Add folder creates a folder you can fill the same way, and Add page adds a page. Apps already on the layout are marked Already on a page.",
                "Your Jamf Pro apps come from the Classic API, which needs the Read Mobile Device Apps privilege on the API client. Without it the list shows Apple's apps only and a note says why."
            ])
            subsection("Errors and warnings")
            paragraph("The editor checks your draft as you work, using Jamf's Blueprints API documentation and Apple's device-management schema. Problems show next to the field, as a count beside the step or component in the outline, and in the Problems list above the footer, where Show jumps to the place and a button applies the suggested fix.")
            bullets([
                "Errors (red) are things Jamf's documentation says it will refuse: a missing required setting, a wrong type, a value outside its range or choices, a payload with no payloadType, an unsupported payload type, a declaration key used twice, an asset reference that points at nothing, or a name, step or condition over its length limit. Save and Save and Deploy stay disabled until they are fixed.",
                "Warnings (orange) are less certain: a setting the documentation does not list, an unknown payload or declaration type, a deprecated or removed Apple key, or an Apple-required key that Jamf does not require. You can still save, and the confirmation lists them.",
                "A rule can be wrong or out of date. If Jamf refuses something these checks allowed, the message from Jamf is shown as it is. Tell us so the rule can be added."
            ])
            subsection("Saving")
            numbered([
                "Edit what you need. The footer counts unsaved changes.",
                "Choose Save Changes. this app checks the name, scope, steps, components and condition length first and lists any problem.",
                "Review the confirmation, which names the changed items, then confirm.",
                "this app confirms the Blueprint has not changed in Jamf since you opened it, saves it, and reads it back."
            ])
            bullets([
                "Revert discards your edits and restores what was loaded.",
                "Opening another Blueprint or switching environment with unsaved changes asks before discarding them.",
                "If someone changed the Blueprint in Jamf after you opened it, this app refuses to save. Reopen it and reapply your edits so nothing is overwritten.",
                "A Blueprint assigned to a division can be refused by Jamf. The message from Jamf is shown as is."
            ])
            subsection("Deploying and undeploying")
            bullets([
                "A deployed Blueprint shows Out of date after a save until it is deployed again.",
                "Deploy (or Redeploy) sends the saved Blueprint to its scoped groups. It is disabled while you have unsaved changes.",
                "Save and Deploy does both in one confirmed step.",
                "Undeploy removes the Blueprint from its scoped devices.",
                "After each action this app reads the state back from Jamf and updates the badge. A state that has not settled yet can take a short while to show; use Refresh to check again."
            ])
            warning("Deploying or undeploying changes what managed devices receive. Confirm the scope and the Blueprint's contents first.")
            subsection("What the Explorer does not do")
            bullets([
                "It does not delete, duplicate or export Blueprints.",
                "It does not convert Configuration Profiles. Use Blueprint Conversion Utility for that.",
                "It does not guarantee that Jamf's own Blueprint page can edit a component you changed here."
            ])


        case .platform:
            heading("Platform API", "Connection and permissions")
            paragraph("Connections requires the regional Platform URL, client ID, client secret, and Platform Environment ID. The client secret is stored in macOS Keychain.")
            paragraph("You can save several Platform connections, for example production and sandbox. Use Add in Connections, give each a name, then save and test it. With more than one connection, the status pill in the header becomes a menu: choose an environment to test it and load its Blueprints. Each connection keeps its own client secret in Keychain.")
            subsection("Importing from Blueprint Conversion Utility")
            paragraph("If Blueprint Conversion Utility is installed and has saved connections, Connections shows Import from Blueprint Conversion Utility. It copies each connection and its client secret into this app. macOS asks you to allow access to the Keychain items, and you can decline, in which case the connection is imported without its secret. Connections that already exist here are skipped, and Blueprint Conversion Utility's own data is never changed.")
            bullets([
                "OAuth token endpoint: /auth/token",
                "Platform groups: /device-groups/v1/device-groups",
                "Blueprint operations: /blueprints/v1/blueprints"
            ])
            subsection("Permissions to grant the API client")
            bullets([
                "Inventory > Device Groups: Read",
                "Deployment > Blueprints: Read, Update and Deploy"
            ])
            subsection("Permission checks")
            paragraph("Test Platform API signs in and then runs read-only checks. The Permissions list in Connections shows each result with what to do about anything missing, and Copy Details copies the report for support. The test never changes anything in Jamf.")
            bullets([
                "Access token: Jamf accepted the Client ID and Client Secret. If not, check both, that the API client is enabled, and that it has not expired.",
                "Device groups (read): needed to add groups to a Blueprint's scope. If missing, the header shows Limited access.",
                "Blueprints (read): needed to list and open Blueprints. Required for the connection to count as ready.",
                "Update and deploy permissions cannot be checked without changing something, so they show Checked when used. If Jamf refuses one, this app names the exact permission to grant.",
                "The header shows green API Ready, yellow Limited access, or red Check connection. Hover it to see the first problem, and click it to open Connections."
            ])
            note("After you change an API client's permissions in Jamf, choose Test Platform API again. A new token is needed for new permissions to apply.")
            subsection("Scope header")
            paragraph("The app sends X-Environment-Id for every scoped request using the configured Platform Environment ID.")

        case .troubleshooting:
            heading("Troubleshooting", "Common failures and next steps")
            subsection("The Blueprint list is empty")
            paragraph("Check the header status. A red or yellow status names the missing permission. Also confirm the Platform Environment ID belongs to the tenant that owns the Blueprints.")
            subsection("Save is refused")
            bullets([
                "Changed in Jamf after opening: reopen the Blueprint and reapply your edits.",
                "Assigned to a division: Jamf does not allow changing it here.",
                "Missing permission: the message names the permission to grant to the API client."
            ])
            subsection("Diagnostic information")
            bullets([
                "Open Logs from the Help menu.",
                "Use Copy Details in Connections to copy the permission report for support."
            ])

        case .updates:
            heading("Updates and Support", "GitHub release checks")
            paragraph("The app checks the latest release from github.com/jawheelr/Blueprints-Explorer on first launch and then no more than once every seven days. If a newer version exists, an Update Available window shows release notes and offers the installer package.")
            bullets([
                "No update is installed silently.",
                "No GitHub credentials are required for public releases.",
                "Use Help > Check for Updates to run a manual check.",
                "A failed background check is logged without blocking startup.",
                "Release notes describe what changed and why. They are read from the GitHub release; nothing about you or your Jamf tenant is sent."
            ])
            ReleaseNotesPanel()
        }
    }

    private func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.largeTitle.bold())
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
        }
    }
    private func subsection(_ value: String) -> some View { Text(value).font(.title2.bold()) }
    private func paragraph(_ value: String) -> some View { Text(value).textSelection(.enabled) }
    private func bullets(_ values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(values, id: \.self) { value in
                HStack(alignment: .top) { Text("•").bold(); Text(value).textSelection(.enabled) }
            }
        }
    }
    private func numbered(_ values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                HStack(alignment: .top) { Text("\(index + 1).").bold().frame(width: 24, alignment: .trailing); Text(value) }
            }
        }
    }
    private func note(_ value: String) -> some View {
        Label(value, systemImage: "info.circle.fill").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func warning(_ value: String) -> some View {
        Label(value, systemImage: "exclamationmark.triangle.fill").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func icon(for topic: KBTopic) -> String {
        switch topic {
        case .explorer: return "square.stack.3d.up"
        case .platform: return "network"
        case .troubleshooting: return "wrench.and.screwdriver"
        case .updates: return "arrow.down.circle"
        }
    }
}
