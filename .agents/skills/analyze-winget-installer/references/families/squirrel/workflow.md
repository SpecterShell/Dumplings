# Squirrel and Velopack workflow

## When to use

Use `InstallerType: exe` with a family comment such as `# Squirrel` or `# Velopack` when WinGet invokes a Squirrel.Windows or Velopack setup EXE.

## Detection

Use a confirmed Squirrel or Velopack setup result. `Test-SquirrelInstaller` and `Get-SquirrelInfo -RequireSetupLauncher` require a supported launcher structure. A raw `Get-SquirrelInfo` call can also recover embedded package metadata without proving a launcher. Check `LauncherGeneration`, `DetectionRoute`, `Confidence`, and `UnresolvedFields` before choosing switches.

Do not route here from `--silent` alone; unrelated installers use the same switch.

## Static analysis

Select `Installer.Squirrel` and use [Squirrel and Velopack internals](../../internals/squirrel/overview.md) for launcher structures, generation boundaries, and extraction limits.

### Parse embedded package and feed evidence

Use `Get-WinGetInstallerAnalysis` for a first pass, then reuse its successful parser result. Call `Get-SquirrelInfo -RequireSetupLauncher` directly when the family is already known. Neither route needs an external executable parser.

```powershell
# Select WinGet.Analysis and Installer.Squirrel in the plugin preset before running this example.

$Analysis = Get-WinGetInstallerAnalysis -Path $InstallerPath
$ParserResult = $Analysis.ParserResults | Where-Object { $_.Name -eq 'Squirrel/Velopack' -and $_.Success } | Select-Object -First 1
$Info = $ParserResult.Result.Metadata
$Info | Select-Object Family, LauncherGeneration, DetectionRoute, Confidence, PackageId, PackageVersion, ProductCode, DisplayName, DisplayVersion, Publisher, Scope, DefaultInstallLocation, UninstallString, QuietUninstallString, DisplayIcon, Architecture, PayloadArchitectures, MinimumOSVersion, MainExecutable, PackageRid, Channel
$Info.AppsAndFeaturesEntries
$Info.ArpEntries
$Info.ArpDynamicFields
$Info.InstallModes
$Info.InstallerSwitches
$Info.PayloadArchitectureInfo
$Info.PayloadDependencyInfo
$Analysis.SuggestedManifestFields
$Analysis.SuggestedManifestVariants
```

A `RELEASES` feed supports update discovery only and cannot establish launcher classification. Follow the shared [feed functions](../../../../use-dumplings-functions/references/feeds.md) and task-authoring [update-feed recipes](../../../../author-dumplings-task/references/sources/update-feeds.md) for caller-owned retrieval and BOM-safe decoding.

If `LauncherGeneration` is unresolved, do not infer modern Velopack switches from `Family` or package metadata. A .NET bundle containing `Squirrel.dll` alone is not a setup. Preserve partial results and investigate the actual launcher; do not treat update-client libraries as installation evidence.

### Resolve package identity, scope, and ARP

Squirrel-style installers are usually user-scope and write HKCU ARP entries. Use parser-derived `.nuspec` `id`, title, version, and publisher values for ProductCode/display evidence. VM-check ARP and upgrade behavior when the parser cannot prove the embedded package identity.

The individual readers remain available when a task needs one pipeline-friendly atom, but each reparses the installer. Do not call all of them after `Get-SquirrelInfo`:

```powershell
$ProductCode = $InstallerPath | Read-ProductCodeFromSquirrel
$Version = $InstallerPath | Read-ProductVersionFromSquirrel
$Name = $InstallerPath | Read-ProductNameFromSquirrel
$Publisher = $InstallerPath | Read-PublisherFromSquirrel
```

## Manifest shape

Use the silent-only shape when `LauncherGeneration` is `Squirrel.Windows`, `Clowd.Squirrel.Resource`, or `Clowd.Squirrel.Bundle`. The example below shows Squirrel.Windows. Retain the parser's detected family comment for Clowd media:

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # Squirrel
  Scope: user
  InstallerUrl: https://example.com/ProductSetup-1.2.3.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  InstallerSwitches:
    Silent: --silent
    SilentWithProgress: --silent
  UpgradeBehavior: install
  ProductCode: <ProductCode>
```

Use the modern Velopack shape only when `Family` is `Velopack`, `DetectionRoute` is `VelopackBundle`, and `LauncherGeneration` is `Velopack`:

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # Velopack
  Scope: user
  InstallerUrl: https://example.com/ProductSetup-1.2.3.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  InstallerSwitches:
    Silent: --silent
    SilentWithProgress: --silent
    InstallLocation: --installto "<INSTALLPATH>"
    Log: --log "<LOGPATH>"
  UpgradeBehavior: install
  ProductCode: <ProductCode>
```

Do not copy either shape from a `Squirrel/Velopack` fallback result. Its `PackageId` and nuspec metadata identify the embedded package, but they do not prove an outer ARP `ProductCode`, scope, installation root, or command line. Those fields require stronger static evidence or VM validation.

## WinGet defaults and overrides

WinGet supplies no Squirrel or Velopack defaults for generic `InstallerType: exe`. Confirmed Squirrel.Windows, Clowd.Squirrel, and Rust Velopack launchers map `Silent` and `SilentWithProgress` to `--silent`. Only a source-identified Rust Velopack setup receives `InstallLocation: --installto "<INSTALLPATH>"` and `Log: --log "<LOGPATH>"`. Do not infer those switches from the shared signed locator.

## Apps & Features

Use structured parser evidence to identify the visible Apps & Features owner. Confirmed setup routes return the per-user uninstall key, default install location, uninstall commands, and schema-safe `AppsAndFeaturesEntries`. Rust Velopack writes only `major.minor.patch` to ARP even when `PackageVersion` contains prerelease or build metadata. Squirrel.Windows and Clowd.Squirrel retain the complete package version. Do not substitute metadata from a hidden or nested payload unless that payload writes the visible uninstall entry.

Legacy Squirrel and Clowd setup chooses `DisplayIcon` at installation time from a packaged `app.ico` or an installed executable, so an empty parser `DisplayIcon` is intentional. Rust Velopack derives it from `current\<mainExe>`. `InstallDate` and `EstimatedSize` are runtime values and remain in `ArpDynamicFields`.

## Scope and architecture

Use explicit parser evidence for scope and installed payload architecture. Velopack `machineArchitecture` and an architecture-bearing Windows RID are normalized to WinGet architecture when recognized. For Rust Velopack packages, the parser also locates the declared `lib/app/<mainExe>` entry and reads its PE machine without extracting or executing it. Conflicting metadata and PE values leave `Architecture` unresolved. A valid `osMinVersion` can populate `MinimumOSVersion`; non-Windows `os` values remain diagnostic evidence. Preserve existing manifest intent and use VM validation when a value is conditional or unresolved.

## VM validation

Complete the [VM validation workflow](../../workflows/vm-validation.md) for the selected setup, including HKCU ARP registration, `--silent`, upgrade behavior, and first-run launch. Use a fresh installation for the checks below.

### Validate launch after silent installation

Do not stop after the silent installer exits successfully and writes an ARP entry. From a restored VM checkpoint with no prior application state:

Use the canonical before-install, after-install, and after-first-run captures. Launch through the generated shortcut, `Update.exe --processStart`, or the installed application executable without adding lifecycle switches. Confirm that a usable main window opens and remains running. If normal launch fails, save setup and application logs before testing a lifecycle invocation separately.

This check is required because both families intentionally suppress the post-install application launch in silent mode:

- Squirrel.Windows still invokes each Squirrel-aware executable with `--squirrel-install <version>`, but it skips the final launch with `--squirrel-firstrun` when `silentInstall` is true. The missing lifecycle invocation is therefore `--squirrel-firstrun` (while `--squirrel-install` still runs).
- Velopack still invokes its install hook with `--veloapp-install`, but a non-silent setup is what launches the application with the `VELOPACK_FIRSTRUN` environment variable. Do not translate this environment marker into a manifest command-line switch.

Treat lifecycle invocation as diagnostic evidence only (never as an outer installer switch). Do not add `--squirrel-firstrun`, `--squirrel-install`, `--veloapp-install`, or a Velopack environment marker to `InstallerSwitches`: WinGet passes installer switches to the setup bootstrapper, while these lifecycle values belong to the installed application.

### Discord fresh-install caveat

`Discord.Discord` is a known case where a fresh silent installation can leave Discord unable to complete a later normal launch because the suppressed `--squirrel-firstrun` run did not create all Discord-specific first-run state. Community package validation has reproduced a fatal JavaScript `InconsistentInstallerState` failure and uses the versioned `Discord.exe --squirrel-firstrun` invocation as the recovery/diagnostic route. Test the current Discord build; do not assume the behavior is fixed or universal.

In the VM, first prove that a normal Discord launch fails after silent setup. Preserve the logs and `AfterInstall` snapshot, invoke the latest installed `app-*\Discord.exe` once with `--squirrel-firstrun`, and then retry a normal launch. Capture the resulting `AfterFirstRun` state. If that sequence fixes launch, report the exact created or modified files from the comparison. Do not label them as a version database unless the observed file format or Discord logs prove that identity.

## Known examples

- `Atlassian.Sourcetree`: nested `SourceTree-<version>-full.nupkg` inside the setup EXE; `ProductCode` is `SourceTree`.
- `Dialpad.Dialpad`: nested `dialpad-<version>-full.nupkg` inside the setup EXE; `ProductCode` is `dialpad`.
- `Element.Element`: nested `element-desktop-<version>-full.nupkg` inside the setup EXE; `ProductCode` is `element-desktop`.
- `Sogelink.Appeee`: signed Clowd.Squirrel bundle with a direct nuspec-style package payload; `ProductCode` is `Appeee`, and only the silent setup policy is source-backed.
- `SaaSGroup.Tower`: Rust Velopack signed bundle with direct nuspec-style package payload; `ProductCode` is `Tower`, and the modern install-location and log switches are source-backed.
- `Amazon.Chime`: Squirrel.Windows setup resource ZIP with nested `AmazonChime-<version>-full.nupkg`; `ProductCode` is `AmazonChime`.
- `Toggl.TogglTrack`: Squirrel.Windows setup resource ZIP with nested `TogglTrack-<version>-full.nupkg`; `ProductCode` is `TogglTrack`.
- `SlackTechnologies.Slack`: nested `slack-<version>-full.nupkg` inside the setup EXE; `ProductCode` is `slack`.
- `Figma.Figma`: nested `Figma-<version>-full.nupkg` inside the setup EXE; `ProductCode` is `Figma`.
- `Discord.Discord`: nested `Discord-<version>-full.nupkg` inside the setup EXE; `ProductCode` is `Discord`. Fresh silent installs require the launch validation and `--squirrel-firstrun` diagnostic described above.
