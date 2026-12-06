# Repository change scope

`Validation.Repository` checks a proposed winget-pkgs diff offline. Pass the merge base and reviewed head so an unrelated change to the base branch is not attributed to the proposal.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Plugin Validation.Repository -Destination "Sandbox/policy-$([guid]::NewGuid())"
$null = & (Join-Path $stage.FullName 'Import-Plugins.ps1')
$scope = Get-WinGetRepositoryChange -Repository ../winget-pkgs -Base $mergeBase -Head $head
if (!$scope.IsValid) { $scope.Diagnostics }
```

The operation returns resolved tree IDs, touched version directories and diagnostics. One add, remove or modification is allowed, as is one addition paired with one removal for the same package. Adding or deleting a locale in a surviving directory counts as modifying that version. Renames are examined as deletions and additions. Symlinks and nonmanifest paths are rejected even if their targets would resolve to YAML. Diffs spanning more than two version directories fail without inspecting those directories individually and leave their actions null.

The proposed version directories and their package ancestors cannot contain both YAML manifests and subdirectories. Removing the offending file or directory is allowed. This check does not read YAML fields, establish completeness of a version, or scan unrelated packages. An invalid diff returns `IsValid = $false`. An inaccessible Git repository or revision throws because no decision could be made. [Offline tests](RepositoryChange.Tests.ps1) construct Git trees without credentials, a configured author, or a working copy of winget-pkgs.

Supply a repository containing the reviewed objects. The check ignores repository environment overrides and replacement refs. In a partial clone it reports a missing object rather than fetching it or modifying the object database.
