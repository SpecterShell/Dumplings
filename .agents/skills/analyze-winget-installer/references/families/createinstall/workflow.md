# CreateInstall workflow

## When to use

Use this workflow for CreateInstall-generated setup EXEs, including projects with no packaged files. The older Gentee Installer media distributed as `ci2000.exe`, `setupgen.exe`, and `sgpro.exe` belong to a separate, unsupported family.

## Detection

`Test-CreateInstall` checks for a validated GE program in the PE's `.gentee` section and a referenced `MAINVAR` table. GEA is optional. Publisher strings, `.ciq` names, and standalone GEA data do not establish installer identity. See the [detection invariants](../../internals/createinstall/parser-implementation.md#detection-invariants) and [fixture coverage](../../internals/createinstall/parser-implementation.md#coverage) for the tested layouts.

## Static analysis

Select `Installer.CreateInstall` and retain one result. See [CreateInstall internals](../../internals/createinstall/overview.md) for the GE, GEA, and compiled-operation models.

```powershell
$Info = Get-CreateInstallInfo -Path $InstallerPath
$Info | Select-Object ProductCode, Scope, SupportsSilentInstallation, InstallerSwitches, CanExpand, GEA, InstalledFiles, Diagnostics, UnresolvedFields
```

`ExtractedFiles` lists physical GEA paths (not necessarily files written to disk). `InstalledFiles` maps compiled install groups to destinations and retains conditions. An absent GEA yields no physical catalog and `CanExpand=false`, but the compiled project can still register entries, download content, or launch children.

Review `GenteeExpressions` and `ConditionalRegistryWrites` before using condition-dependent metadata. The bounded evaluator resolves literals and known project macros without executing `@function` code. Use the [condition model](../../internals/createinstall/metadata-model.md#condition-expressions) to interpret retained commands and variable evidence. Review `PrerequisiteChecks`, `ExecutedPayloads`, `Downloads`, and `ArchiveOperations` for child execution and content not represented in the GEA catalog. A decoded check or copy route does not establish that it runs, and nested archive entries are not recursively projected into `InstalledFiles`. Use the [wrapper workflow](../../workflows/wrapper-installers.md) when a child can own installation or ARP.

### Extract files when needed

```powershell
$Files = @(Expand-CreateInstallInstaller -Path $InstallerPath -DestinationPath $DestinationPath -Name 'bin\Product.exe' -CollisionAction Rename)
```

The command returns `FileInfo` objects under the requested destination. Omitting `-Name` selects the full physical archive (it does not simulate an installation). If companions are elsewhere, pass their directory with `-VolumePath` to both inspection and extraction. `GEA.MissingVolumes` and `GEA.AllVolumesAvailable` describe availability. A missing companion blocks expansion even if inspection can return the catalog. Password protection and unknown compression remain unsupported. The caller owns extracted files, and a failed selection can leave earlier completed outputs. See [extraction bounds](../../internals/createinstall/parser-implementation.md#archive-discovery-and-extraction).

## Manifest shape

Use `InstallerType: exe`. Add `Scope` and `ProductCode` only when the evidence below resolves them. This fragment applies to a project whose compiled silent parameter resolves to `-silent`:

```yaml
InstallerType: exe # CreateInstall
InstallModes:
- interactive
- silent
- silentWithProgress
InstallerSwitches:
  Silent: -silent
  SilentWithProgress: -silent
```

Use the [manifest installer-field guidance](../../../../author-winget-manifest/references/manifest/installer-fields.md) for placement and compaction.

## WinGet defaults and overrides

WinGet has no CreateInstall-specific defaults. The parser uses the exact resolved `MAINVAR.silentpar` for both silent switch slots. An empty value gives interactive only. An unresolved value also withholds silent switches, sets `SupportsSilentInstallation` to null, and reports `CreateInstall.Silent.Dynamic`. Neither the builder release nor another project's `-silent` spelling can resolve that case. Do not infer upgrade behavior, elevation overrides, or success codes from the family.

## Apps & Features

Check whether deterministic custom registry writes override matching built-in Add/Remove values. Use `ArpEntries` for the merged candidate and `ConditionalRegistryWrites` for alternate branches. [Add/Remove profiles](../../internals/createinstall/metadata-model.md#built-in-addremove-profiles) explain which values each routine can supply. Use [installed-state collection](../../workflows/installed-state.md#arp-collection) for the final visible identity.

## Scope and architecture

Use the compiled Add/Remove hive and registry view to select the scope cases to test. Without a known hive, the parser may suggest machine scope from `requireAdministrator`. Treat that as a test lead only; it does not establish installed scope or elevation behavior. Use `PayloadArchitectures` and the selected application binaries (ignore the stub). `PayloadDependencyInfo` and prerequisite candidates are advisory and do not establish manifest dependencies.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every behaviorally distinct installer route before submission, even when static analysis resolves the route. Check the exact compiled silent parameter, exit code, effective scope and elevation, and the uninstall tuple after registry overrides. Test conditions that change file selection or child execution. For no-payload projects, verify the actual effects; do not treat an empty GEA catalog as portability evidence.

## Known examples

- `CrossPlusA.Balabolka`
- `Novostrim.CreateInstall`, `Novostrim.CreateInstall.Free`, and `Novostrim.CreateInstall.Lite`

See the [source references](../../internals/createinstall/overview.md#source-references) for the builder and Gentee sources.
