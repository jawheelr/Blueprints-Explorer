# 🔑 Jamf Platform API Setup for Blueprints Explorer

Blueprints Explorer uses the **Jamf Platform API** to list, open, edit, deploy, and undeploy Blueprints, and to read Device Groups for the scope editor.

> 🔐 **Recommendation:** Create a dedicated Platform API client for Blueprints Explorer and grant only the permissions you need.

---

## 📋 Required Information

```text
Platform API URL
Client ID
Client Secret
Platform Environment ID
```

The Platform API URL is the regional URL shown for your Jamf Platform tenant, for example `https://us.api.jamfcloud.com`. A Tenant ID is not required.

---

## 🏗️ 1. Create the Platform API Client

1. Sign in to Jamf with an account that can create and manage Platform API clients.
2. Create a client named, for example, `Blueprints Explorer`.
3. Select the Platform Environment that contains the Blueprints you want to manage, and record its **Environment ID**.
4. Grant the permissions below.
5. Copy the **Client ID** and **Client Secret**. Jamf shows the secret only once, so create a new one if it is lost.
6. Note the client's expiration date. Blueprints Explorer can warn you before it expires.

---

## ✅ 2. Permissions

| Area | Permission | Needed for |
| --- | --- | --- |
| Inventory > Device groups | Read | Choosing groups in the scope editor |
| Deployment > Blueprints | Read | Listing and opening Blueprints (required) |
| Deployment > Blueprints | Update | Saving edits |
| Deployment > Blueprints | Deploy | Deploy, Redeploy, Undeploy, Save and Deploy |

For a **read-only** review, grant the two Read permissions. Add Update and Deploy only for administrators who should change Blueprints.

---

## 🖥️ 3. Configure the app

1. Open **Connections** (Command-comma).
2. Enter the Platform API URL, Client ID, Client Secret, and Environment ID.
3. Optionally set the client's expiration date and warning period.
4. Choose **Test Platform API**.
5. Choose **Save and Close**.

Already use Blueprint Conversion Utility? Choose **Import from Blueprint Conversion Utility** in Connections to copy its connections and secrets instead of typing them. macOS asks you to allow Keychain access.

The client secret is stored in the macOS Keychain, never in preferences. You can save several connections, for example production and sandbox, and switch between them from the header.

---

## 🔍 4. Reading the permission check

**Test Platform API** signs in and runs read-only checks. It never changes anything in Jamf.

- 🟢 **API Ready**: sign-in and Blueprint access work.
- 🟠 **Limited access**: the connection works but Device Groups cannot be read. The scope editor will show groups by ID only.
- 🔴 **Check connection**: Jamf did not issue a token, or Blueprints cannot be read.
- ⏳ **Checked when used**: Update and Deploy cannot be checked without changing something. If Jamf refuses one, the app names the permission to grant.

After changing an API client's permissions in Jamf, run **Test Platform API** again so a new token is issued.

---

## 🛠️ Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| Jamf did not issue an access token | Wrong Client ID or Secret, a disabled or expired client |
| The Platform URL looks wrong | Use the regional URL from your API client |
| Jamf could not find that resource | Wrong Platform Environment ID for this tenant |
| This API client is not allowed to... | Grant the permission the message names |
| Save refused: assigned to a division | Jamf does not allow changing it through the API |
