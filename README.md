# 🗂️ Blueprints Explorer

Blueprints Explorer is a macOS application for browsing and editing the Jamf Platform Blueprints that already exist in your environment, including components that Jamf's own Blueprint page shows only as "Access this content through the blueprints API."

It is a standalone companion to [Blueprint Conversion Utility](https://github.com/jawheelr/Blueprint-Conversion-Utility), which converts Configuration Profiles into Blueprints. Use Blueprints Explorer when you want to review, adjust, deploy, or undeploy Blueprints that are already there.

---

## 👀 Overview

- 📋 Browse and search every Blueprint with Deployed, Not deployed, and Out of date badges
- 🌳 Walk a Blueprint's details, scope, steps, and components in an outline
- 🎛️ Edit component settings with typed controls driven by Apple's Device Management schema
- 🧾 Fall back to a Raw JSON editor for components the schema does not describe
- ➕ Add steps, components, payloads, declarations and settings, pre-filled from Jamf's and Apple's documentation, and move or remove them
- 🛡️ See errors and warnings as you edit. Errors are things Jamf's documentation says it will refuse and stop Save; everything less certain is a warning
- 👥 Add or remove scope groups
- ⚡ Edit activation conditions with a visual editor
- 🚀 Deploy, Redeploy, Undeploy, or Save and Deploy, each with a confirmation and a read-back of the result
- 🌐 Save several Jamf environments and switch between them
- ✅ See exactly which API permission is missing, in plain language
- 📚 Browse Apple's Device Management schema for every key

---

## 💾 Backups

Before you can edit, Blueprints Explorer asks you to choose a backup folder. Editing stays locked until you do, and there is no default folder. In the same screen you can turn on **Automatic backup before my first edit**, which saves the untouched copy from Jamf the first time you change an opened blueprint.

- **Back Up** in the bottom bar saves the open blueprint as Jamf holds it.
- **Blueprints > Back Up All Blueprints...** saves every blueprint on the connection into one timestamped folder.
- **Blueprints > Back Up Selected Blueprint**, **Backup Settings...** and **Show Backups in Finder** are in the same menu.

Files are pretty-printed JSON, saved in a subfolder for each connection and named like `Blueprint name - 2026-12-29 14-05-12.json`.

**Versions.** Each backup is a new version, so earlier ones are kept. In the backup settings, **Versions to keep** sets how many copies of each blueprint are kept (1, 3, 5, 10, 25, 50 or all; the default is 10). When a new copy is made, older extras are moved to the Trash, not deleted for good. The same number applies to the Back Up All Blueprints folders.

**Restore.** **Restore** in the bottom bar lists the saved copies of the open blueprint, newest first. Choose one and **Load Into Editor**: it appears as unsaved edits, and Jamf is not changed until you save. **Choose a File…** loads any backup file for that blueprint.

## 🔍 Review before saving

**Save Changes** and **Save and Deploy** first open a **Review your changes** window. It lists every addition, change and removal compared with what Jamf holds, with the old and new values, for example `Step 1 › Component 2 (Passcode) › minLength  6 → 8`. Nothing is sent to Jamf until you approve it there.

---

## 📋 Requirements

- macOS 26 or later (tested on macOS 26 and macOS 27)
- A Jamf Platform API client (see [PlatformAPISetup.md](PlatformAPISetup.md))

---

## 🚀 Getting Started

1. Download the latest installer or app from the [Releases](https://github.com/jawheelr/Blueprints-Explorer/releases/latest) page.
2. Open **Connections** and enter the Platform API URL, Client ID, Client Secret, and Environment ID.
3. Choose **Test Platform API**, then **Save and Close**.
4. Pick a Blueprint from the list.

The client secret is stored in the macOS Keychain.

Already use Blueprint Conversion Utility? In **Connections**, choose **Import from Blueprint Conversion Utility** to copy its connections and client secrets. macOS asks for permission to read its Keychain items, and nothing in that app is changed.

---

## ✅ Permission Checks

**Test Platform API** signs in and runs read-only checks of device groups and Blueprints. The **Permissions** list in Connections shows what passed and, for anything missing, which permission to grant.

- 🟢 **API Ready**: sign-in and Blueprint access work.
- 🟠 **Limited access**: the connection works, but a read permission such as device groups is missing. Hover the status for details.
- 🔴 **Check connection**: Jamf did not issue a token or Blueprints cannot be read.
- ⏳ Update and deploy permissions show **Checked when used**, because they cannot be checked without changing something. If Jamf refuses one, the app names the permission to grant.

The test never changes anything in Jamf.

---

## 🛡️ Safeguards

- 💾 Nothing is sent to Jamf until you confirm, and the confirmation lists what changed.
- 🛑 If a Blueprint changed in Jamf after you opened it, the app asks you to reload instead of overwriting it.
- ✅ The app checks for an empty name, an empty scope, missing steps or components, and over-long activation conditions before saving.
- 🔄 A deployed Blueprint shows **Out of date** after an edit until it is deployed again.
- 🔁 Switching environments clears everything that was loaded.

> ⚠️ Jamf validates component settings loosely. Review edits carefully, and test on a non-production Blueprint first.

---

## 🔐 Credential Security

Treat Jamf API credentials as privileged administrative credentials. Use a dedicated client with only the permissions you need, and rotate it on a schedule. See [SECURITY.md](SECURITY.md) to report a vulnerability.

---

## 🔄 Updating

The app checks GitHub Releases at launch and then at most weekly. **Help > Check for Updates...** runs a manual check. Nothing is installed without your confirmation.

---

## 📄 License

See [LICENSE](LICENSE).
