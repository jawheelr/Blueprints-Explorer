from pathlib import Path

src = Path('Sources/BlueprintsExplorer')
upd = (src / 'AppUpdateService.swift').read_text()
app = (src / 'AppModel.swift').read_text()
build = Path('build.sh').read_text()
checks = {
    'own repository': 'jawheelr/Blueprints-Explorer' in upd and 'Blueprint-Conversion-Utility' not in upd,
    'package name matches build': 'Blueprints-Explorer-\\(latest).pkg' in upd and 'dist/Blueprints-Explorer-$VERSION.pkg' in build,
    'https github only': 'host?.lowercased() == "github.com"' in upd,
    'tag validated': 'rawTag.allSatisfy' in upd,
    'xar header checked': '0x78, 0x61, 0x72, 0x21' in upd,
    'relaunch script is raw string': 'let script = #"""\n' in app and '\n        """#' in app,
    'no silent install': 'NSWorkspace.shared.open(packageURL)' in app,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: update service regression')
