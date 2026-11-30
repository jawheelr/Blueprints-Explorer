from pathlib import Path
import json

src = Path('Sources/BlueprintsExplorer')
models = (src / 'AppleSchemaModels.swift').read_text()
service = (src / 'AppleSchemaService.swift').read_text()
view = (src / 'AppleSchemaBrowserView.swift').read_text()
root = (src / 'BlueprintsExplorerApp.swift').read_text()
content = (src / 'ContentView.swift').read_text()
build = Path('build.sh').read_text()
catalog = json.loads(Path('Resources/AppleSchema/apple-device-management-catalog.json').read_text())
index = json.loads(Path('Resources/AppleSchema/apple-device-management-index.json').read_text())
checks = {
    'catalog objects': len(catalog['objects']) == 342,
    'catalog keys': index['keyCount'] == 4230,
    'bundle loader': 'Bundle.main.url' in service and 'subdirectory: "AppleSchema"' in service,
    'models': 'struct AppleSchemaCatalog' in models,
    'browser view': 'Search titles, identifiers, raw keys, descriptions, or paths' in view,
    'menu entry': 'Apple Schema Browser' in root,
    'sheet': '.sheet(isPresented: $model.showAppleSchema)' in content,
    'bundled by build': 'Resources/AppleSchema/*.json' in build,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: apple schema regression')
