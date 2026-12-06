# Component ownership inventory

This snapshot supports the [ownership plan](../ownership.md). Dumplings.Plugins owns the production plugins. Each owner's `Plugin.psd1` identifies its source in checkout and standalone exports. Consumers include Core, task scripts and configs, repository utilities, CI adapters and tests. The snapshot includes unreleased working-tree changes.

## Reproduce

Run from the repository root with Git and PowerShell 7.4 or later:

```powershell
pwsh -NoProfile -File Utilities/Testing/Get-ComponentInventory.ps1
pwsh -NoProfile -File Utilities/Testing/Get-ComponentInventory.ps1 -Check
$config = New-PesterConfiguration
$config.Run.Path = './Utilities/Testing/Get-ComponentInventory.Tests.ps1'
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

Generation reads local files and metadata. It does not import the inventoried modules, compile their sources, restore packages or launch the parser. Run it against the same checkout and working-tree contents to reproduce the snapshot. Submodule HEADs and root index gitlinks are recorded separately. Text hashes are SHA-256 of UTF-8 text without a BOM and with line endings normalized to LF. Assembly hashes cover the exact bytes; the assembly version comes from PE metadata, not the filename, the file hash or the notice version.

## Read the data

| File | Contents |
| --- | --- |
| [owners.json](owners.json) | Rules for distribution files outside owner directories, context defaults and file-specific license evidence. Within `Plugins/<id>/`, the common descriptor identifies the source owner. Store-wide installer legal files live in `Licenses/Installers/` and are distribution metadata, not a selectable plugin. |
| `files.jsonl` | One record per production or distribution file. Includes Git state, license evidence, declared exports and aliases, task model members, lifecycle roles, C# public types, assembly identities and references, project build inputs and runtime pins where available. Exports inherit the file owner. |
| `edges.jsonl` | Consumer-to-dependency graph. `static` means the source names a command, type, file, action or module reference. `dynamic` means source evidence identifies a runtime route, such as hook discovery, schema selection or a child process. `unresolved` marks sites with no provable target. A literal file reference is weaker than a proved import; conditional edges need not execute. |
| `task-consumers.jsonl` | Task edges grouped by relative script or config path. Join commands case-insensitively to plugin exports and types to `summary.taskTypeTargets`. Config rows record model names and recognized source providers. |
| [summary.json](summary.json) | Revisions, counts, preset-selected owners and their import order, PowerShell module lock, consumer fingerprints, top-level task config key counts and parse diagnostics. |

The inventory includes modified tracked sources and unignored production files. It excludes build output under `bin` and `obj`. Tests appear as consumers. Under `Tasks`, it scans every Git-selected `.ps1` and `Config.yaml`, including shared metadata readers that are never scheduled on their own. Persisted state and logs are excluded. The task corpus fingerprint covers the ordered paths and normalized text hashes, including files without consumer rows.

The host and the opt-in parser families share [Installer.Toolkit](../../../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit). Its `Libraries/ParserSupport/FileSystem.psm1` supplies the MIT path helpers. The separate `Libraries/Infrastructure/FileSystem.psm1` also exposes task download and temporary-file commands.

## Limits

The graph is based on source and metadata. It does not show which implementation wins after user overrides, what splatted or reflected calls dispatch to, or whether an exported plugin loads in isolation. Computed task invocations are counted without resolving individual targets. Literal export patterns, native command names and C# namespace imports do not establish which dependencies are present on a particular host.

A null license retains a pointer to the evidence instead of assigning an SPDX expression to composite or unmarked material. The inventory does not resolve every third-party transitive license, implicit SDK reference or external consumer. Use the compatibility gates in the owner map and the [rollout plan](../flat-plugins.md#rollout-gates) before retiring a loader path or public command.
