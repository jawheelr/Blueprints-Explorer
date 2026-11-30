from pathlib import Path

src = Path('Sources/BlueprintsExplorer')
app = (src / 'AppModel.swift').read_text()
models = (src / 'Models.swift').read_text()
store = (src / 'ConnectionStore.swift').read_text()
kc = (src / 'KeychainStore.swift').read_text()
cv = (src / 'ContentView.swift').read_text()
cn = (src / 'ConnectionsView.swift').read_text()
checks = {
    'connection model': 'struct PlatformConnection: Codable, Identifiable' in models and 'var environmentID' in models and 'func applied() -> AppSettings' in models,
    'no secret field on model': 'clientSecret' not in models.split('struct PlatformConnection')[1].split('enum PlatformCredentialHealth')[0],
    'own store key': 'BlueprintsExplorer.Connections' in store and 'BlueprintCreator' not in store,
    'own keychain service': 'com.jawheelr.blueprintsexplorer' in kc and 'blueprintcreator' not in kc,
    'per-connection keychain accounts': 'func saveSecret(_ platform: String, for id: UUID)' in kc and 'uuidString.lowercased()' in kc and 'func deleteSecret(for id: UUID)' in kc,
    'model state': 'private(set) var connections' in app and 'private(set) var activeConnectionID' in app,
    'init loads active connection': 'ConnectionStore.loadOrCreate()' in app and 'KeychainStore.readSecret(for: active.id)' in app,
    'save persists connection': 'try persistActiveConnection()' in app,
    'switch guards busy': 'guard id != activeConnectionID, !busy' in app,
    'switch resets workspace': 'resetWorkspaceForConnectionChange()' in app and 'resetExplorer()' in app.split('func resetWorkspaceForConnectionChange')[1][:600],
    'switch revalidates': 'await launch()' in app.split('func selectConnection')[1][:900],
    'add and delete': 'func addConnection()' in app and 'func deleteActiveConnection()' in app and 'KeychainStore.deleteSecret(for: id)' in app,
    'delete keeps one': 'connections.count > 1' in app,
    'header menu only for several': 'model.connections.count > 1' in cv and 'Switch environment' in cv and 'Manage Connections...' in cv,
    'header status states': 'API Ready' in cv and 'Check connection' in cv and 'Checking...' in cv,
    'connections view has no cli tab': 'jamf-cli' not in cn and 'AdvisorSettingsForm' not in cn,
    'bcu import reads only': 'CFPreferencesCopyAppValue' in Path('Sources/BlueprintsExplorer/BCUImport.swift').read_text() and 'SecItemAdd' not in Path('Sources/BlueprintsExplorer/BCUImport.swift').read_text() and 'SecItemDelete' not in Path('Sources/BlueprintsExplorer/BCUImport.swift').read_text(),
    'bcu import skips duplicates': 'known.insert(key(original)).inserted' in app and 'func importFromBCU()' in app,
    'bcu import new ids and own keychain': 'copy.id = UUID()' in app and 'KeychainStore.saveSecret(secret, for: copy.id)' in app,
    'bcu import asks first': 'macOS will ask you to allow access to the Keychain' in cn,
    'bcu import never logs secrets': 'AppLogger' not in Path('Sources/BlueprintsExplorer/BCUImport.swift').read_text(),
    'remove confirms': 'Its saved client secret is deleted from the Keychain.' in cn,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: connections regression')
