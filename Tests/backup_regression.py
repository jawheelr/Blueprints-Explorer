from pathlib import Path

src = Path('Sources/BlueprintsExplorer')
backup = (src / 'BackupService.swift').read_text()
model = (src / 'AppModel+Explorer.swift').read_text()
app = (src / 'BlueprintsExplorerApp.swift').read_text()
main = (src / 'AppModel.swift').read_text()
view = (src / 'BlueprintExplorerView.swift').read_text()
content = (src / 'ContentView.swift').read_text()
conn = (src / 'ConnectionsView.swift').read_text()
readme = Path('README.md').read_text()
checks = {
    'menu items': all(t in app for t in ['Back Up All Blueprints...', 'Back Up Selected Blueprint', 'Backup Settings...', 'Show Backups in Finder']),
    'first edit hook': 'autoBackupBeforeFirstEdit()' in main and 'func autoBackupBeforeFirstEdit' in backup,
    'backs up the untouched copy': 'write(original' in backup,
    'edits are gated on a backup folder': model.count('guard backupConfigured') >= 3,
    'setup sheet shown': 'BackupSetupView()' in content and 'showBackupSetup' in model,
    'no default folder': 'backupFolderPath: String? = UserDefaults' in main,
    'automatic toggle': 'Automatic backup before my first edit' in backup,
    'footer button': 'Back Up' in view and 'backUpSelectedBlueprint' in view,
    'connections colour': 'sectionHeader(' in conn and 'statusBadge' in conn,
    'readme minimum and tested': 'macOS 26 or later' in readme and 'macOS 26 and macOS 27' in readme,
}
diff = (src / 'BlueprintDiff.swift').read_text()
checks.update({
    'diff review sheet': 'struct ChangeReviewView' in diff and 'ChangeReviewView(action' in view and 'Review your changes' in diff,
    'save uses review, deploy keeps dialog': 'explorerPendingAction == .save || model.explorerPendingAction == .saveAndDeploy' in view,
    'restore button and sheet': 'RestoreBackupView()' in view and 'struct RestoreBackupView' in backup and 'func restoreBackup' in backup,
    'restore does not call Jamf': 'updateBlueprint' not in backup,
    'versions kept setting': 'Versions to keep' in backup and 'backupKeep' in main and 'func prune(' in backup,
    'pruning goes to trash': 'trashItem' in backup,
    'readme versions restore review': all(t in readme for t in ['Versions to keep', 'Load Into Editor', 'Review your changes']),
})
failed = [name for name, ok in checks.items() if not ok]
if failed:
    raise SystemExit('FAILED: ' + ', '.join(failed))
print('backup regression passed')
