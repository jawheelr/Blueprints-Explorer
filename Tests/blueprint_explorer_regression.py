from pathlib import Path

src = Path('Sources/BlueprintsExplorer')
api = (src / 'APIClients.swift').read_text()
app = (src / 'AppModel.swift').read_text()
ext = (src / 'AppModel+Explorer.swift').read_text()
view = (src / 'BlueprintExplorerView.swift').read_text()
comp = (src / 'ComponentSettingsEditor.swift').read_text()
content = (src / 'ContentView.swift').read_text()
root = (src / 'BlueprintsExplorerApp.swift').read_text()
models = (src / 'BlueprintExplorerModels.swift').read_text()
kb = (src / 'KnowledgeBaseView.swift').read_text()
checks = {
    'list client': 'func listBlueprints()' in api and 'if records.isEmpty { break }' in api,
    'detail client': 'func blueprintJSON(id: String)' in api,
    'merge patch': 'application/merge-patch+json' in api and 'method: "PATCH"' in api,
    'undeploy client': '/undeploy' in api,
    'ids validated': api.count('Validators.requireSafeIdentifier') >= 4,
    'main window': 'BlueprintExplorerView()' in content and 'sheet(isPresented: $model.showExplorer' not in content,
    'refresh menu': 'Refresh Blueprints' in root,
    'connection reset': 'resetExplorer()' in app,
    'stale guard': 'explorerGeneration' in ext and 'guard generation == explorerGeneration' in ext,
    'confirmation': 'explorerPendingAction' in ext and 'confirmationDialog' in view,
    'conflict check': 'changed in Jamf after you opened it' in ext,
    'validation': 'Scope needs at least one device group' in (Path('Sources/BlueprintsExplorer/BlueprintValidator.swift').read_text()) and 'The name cannot be empty' in (Path('Sources/BlueprintsExplorer/BlueprintValidator.swift').read_text()),
    'full arrays sent': 'body["steps"] = draft["steps"]' in ext and 'body["scope"] = draft["scope"]' in ext,
    'dirty discard': 'Discard unsaved changes' in view,
    'raw json fallback': 'Raw JSON' in comp and 'Apply JSON' in comp,
    'schema forms': 'ExplorerSchemaResolver' in comp and 'enumChoices' in comp,
    'number types kept': 'static func number(from' in models and 'Int64(trimmed)' in models,
    'knowledge base topic': 'case explorer = "Blueprints Explorer"' in kb,
    'no secrets logged': 'platformSecret' not in ext and 'clientSecret' not in ext,
    'no conversion code': not any((src / n).exists() for n in ['ProfileParser.swift', 'TakeoverImportService.swift', 'ProfileConvertService.swift']),
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: blueprint explorer regression')
