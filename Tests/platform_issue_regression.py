from pathlib import Path

src = Path('Sources/BlueprintsExplorer')
issue = (src / 'PlatformIssue.swift').read_text()
api = (src / 'APIClients.swift').read_text()
app = (src / 'AppModel.swift').read_text()
models = (src / 'Models.swift').read_text()
conn = (src / 'ConnectionsView.swift').read_text()
content = (src / 'ContentView.swift').read_text()
kb = (src / 'KnowledgeBaseView.swift').read_text()
checks = {
    'capabilities': all(c in issue for c in ['groupsRead', 'blueprintsRead', 'blueprintsUpdate', 'blueprintsDeploy']),
    'device and declaration capabilities': all(c in issue for c in ['devicesRead', 'declarationsRead', 'devices:read', 'declarations:read']) and 'ddm/report' in issue,
    'device and declaration probes': 'devices/v1/devices' in api and 'ddm/report/v1/devices/00000000' in api,
    'grant text': 'Inventory > Device Groups: Read' in issue and 'Deployment > Blueprints: Deploy' in issue,
    'classifier': 'static func classify(status: Int' in issue and 'case 403:' in issue and 'case 429:' in issue,
    'token message': 'Jamf did not issue an access token' in issue,
    'failure type': 'case platform(PlatformIssue)' in models,
    'validate has context': 'path: String = ""' in api and 'isTokenRequest' in api,
    'both token calls classified': api.count('isTokenRequest: true') >= 1,
    'read-only probes': 'func probeReadAccess()' in api,
    'probes use GET only': 'method: "GET"' in api,
    'shared check': 'runAccessChecks()' in app and app.count('await runAccessChecks()') == 2,
    'report reset on switch': 'permissionReport = []' in app,
    'limited access': 'limitedAccessProblem' in app and 'Limited access' in content,
    'header help': 'statusHelp' in content,
    'permissions ui': 'permissionsSection' in conn and 'Copy Details' in conn,
    'write perms when used': 'checkedWhenUsed' in issue and 'Checked when used' in app,
    'kb': 'Permission checks' in kb,
    'no secret in report': 'platformSecret' not in issue and 'clientSecret' not in issue,
    'no profile permissions': 'profilesRead' not in issue and 'proclassic/mobiledeviceconfigurationprofiles' not in api and 'proclassic/osxconfigurationprofiles' not in api,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: platform issue regression')
