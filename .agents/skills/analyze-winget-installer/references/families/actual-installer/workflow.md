# Actual Installer workflow

## When to use

Use `InstallerType: exe` for a structurally confirmed Actual Installer package. A comment such as `InstallerType: exe # Actual Installer` records the family for reviewers without changing the WinGet enum.

## Detection

Start with [static installer analysis](../../workflows/installer-analysis.md#2-run-static-analysis). `Test-ActualInstaller` validates the PE, container route, setup identity, and logical payload mapping. Product strings or a loose `aisetup.ini` marker are insufficient.

A supported executable may contain only metadata and declare `DataFileName`. A positive probe does not locate that companion or prove that every installed file is embedded. See the [detection route](../../internals/actual-installer/parser-implementation.md#detection-route).

<a id="binary-structure"></a>
<a id="static-parsing"></a>

## Static analysis

<a id="1-parse-once"></a>

### Parse once

Use `Get-ActualInstallerInfo` once per artifact. The [Actual Installer internals](../../internals/actual-installer/overview.md#binary-structure) describe the container layouts and indexed payload routes.

```powershell
$Info = Get-ActualInstallerInfo -Path C:\Path\To\Installer.exe
$Info = Get-ActualInstallerInfo -Path C:\Path\To\Installer.exe -CompanionFile C:\Path\To\Payload.7z
$Info | Select-Object FormatGeneration, BuilderVersion, DisplayName, DisplayVersion, Publisher, ProductCode, Scope, SupportedScopes, DefaultInstallLocation, AppsAndFeaturesEntries, InstallerSwitches, InstallModes, Diagnostics
```

For Setup EXE + Data media, `-CompanionFile` adds the local 7z tree to `InstalledPayloadCatalog` and can supply the main executable for architecture and dependency analysis. Inspect `Diagnostics`, `GeneratedOutputs`, and `ExternalArchivePlans` before treating the catalog as complete. A value such as `AppVersion=<V>` remains unresolved.

<a id="2-inspect-scope-and-elevation"></a>

### Inspect scope and elevation

Use `InstallLevel`, `SupportedScopes`, `DefaultScope`, and `ScopeSwitches` together. See [scope and architecture](#scope-and-architecture) before treating the parser's default or elevation fallback as an installed-state result.

<a id="3-review-apps--features-evidence"></a>

### Review Apps & Features evidence

The Product GUID is the uninstall-key identity only when uninstallation and the Programs and Features entry are both enabled. Cabinet4 instead uses literal `AppName` as the uninstall-key identity and `AppName AppVersion` as its visible display name, as verified against the 4.8 runtime. Cabinet3 can enable a visible entry without exposing a Product GUID, but its key identity remains unresolved.

`UninstallerCommandEvidence` separates the registered `UninstallString` from a proposed quoted `/S` invocation. Do not report a registered `QuietUninstallString` from the invocation alone. Inspect literal custom uninstall rows when built-in registration is disabled. Multiple custom keys remain ambiguous unless installed state identifies the visible owner.

<a id="4-extract-installed-payloads"></a>

### Extract installed payloads

The extractor returns the written `FileInfo` objects. Without `-Name`, it selects mapped payloads and reconstructable helper copies. If the setup declares `DataFileName`, normal extraction needs the local `-CompanionFile`, even when the selector matches an embedded file. Raw and metadata modes do not accept a companion.

```powershell
[IO.FileInfo[]]$Files = Expand-ActualInstallerInstaller -Path C:\Path\To\Installer.exe -DestinationPath C:\Path\To\Output -CollisionAction Rename
[IO.FileInfo[]]$RawFiles = Expand-ActualInstallerInstaller -Path C:\Path\To\Installer.exe -DestinationPath C:\Path\To\Raw -RawEntries -CollisionAction Rename
[IO.FileInfo[]]$FilesWithCompanion = Expand-ActualInstallerInstaller -Path C:\Path\To\Installer.exe -CompanionFile C:\Path\To\Payload.7z -DestinationPath C:\Path\To\Output -CollisionAction Rename
[IO.FileInfo[]]$MetadataFiles = Expand-ActualInstallerInstaller -Path C:\Path\To\Installer.exe -DestinationPath C:\Path\To\Metadata -MetadataEntries -Name '*Uninstall.exe' -CollisionAction Rename
```

`-MetadataEntries` exports source resources under `_actual\metadata`. Those resources are not installed-file evidence. Normal extraction includes generated uninstallers only when mapped as ordinary files or marked `ExactCopy`. Use a fresh destination: a late companion failure can leave earlier writes in place. See [extraction routes](../../internals/actual-installer/parser-implementation.md#extraction-route).

## Manifest shape

For a machine-only artifact with validated elevation and unattended behavior:

```yaml
InstallerType: exe # Actual Installer
Scope: machine
ElevationRequirement: elevatesSelf
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /S
  SilentWithProgress: /S
  InstallLocation: /D "<INSTALLPATH>"
ProductCode: '{PRODUCT-GUID}'
```

If both compiled scope routes work unattended, use two installer entries with the same URL and hash. Put `Custom: /CU` on the user entry and `Custom: /RUNAS /ALL` on the machine entry.

## WinGet defaults and overrides

<a id="5-compose-switches-and-modes"></a>

### Compose switches and modes

Actual Installer is a generic EXE family, so WinGet provides no family defaults. `/S` is the silent switch and `/D "<INSTALLPATH>"` overrides the destination. Compiled `-nosilent` policy and a User Information dialog without `-silentinstalluserinfo` remove the silent route. When `SetupParameterInfo.AllowsSilent` is true and the exact artifact works unattended, put `/S` in both silent switch slots and keep `InstallModes: [interactive, silent]`.

The `/L` switch writes `%TEMP%\AISETUPLOG.TXT` to a fixed location. It neither accepts WinGet's `<LOGPATH>` token nor selects an installation mode, so do not add it as `Interactive`, `Silent`, `SilentWithProgress`, or `Log`.

Exit code `0` is success. `ExitCodeEvidence` contains the complete documented runtime table, including elevation handoff, cancellation, prerequisite, architecture, silent-policy, external-data, and initialization failures. Map nonzero results under `ExpectedReturnCodes` only when the package and tested builder generation exhibit the same behavior. Do not add them to `InstallerSuccessCodes`.

## Apps & Features

Apply the [WinGet matching model](../../workflows/installed-state.md#winget-matching-model) to the built-in or custom row identified above. The 5.2 builder installer was validated at `HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\{318020E9-4E14-DAB0-1CE4-2EE91C6FF5D0}` with `DisplayName=Actual Installer`, `DisplayVersion=5.2`, `Publisher=Softeza Development`, `%ProgramFiles(x86)%\Actual Installer`, and `Uninstall.exe`.

## Scope and architecture

`InstallLevel` 0 is user-only and 1 is machine-only. Levels 2 and 3 expose both, defaulting to machine and user respectively. Without a recognized level, the parser derives a fallback from the administrator setting and PE execution level. Its `elevatesSelf` suggestion for a machine route with `requireAdministrator` does not prove a silent handoff or the final ARP hive.

Use the [compiled filesystem and registry policy](../../internals/actual-installer/setup-runtime.md#architecture-and-registry-view) for the installed layout. An x86 setup stub can install a 64-bit layout. Scalar `Architecture` can fall back to the stub, so check `PayloadArchitectures` and `PayloadDependencyInfo` when installed binaries matter.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For Actual Installer, test the selected `/CU` or `/RUNAS /ALL` route and any `/D` override, and inspect the fixed-location log when using `/L`. The machine-only 8.0 sample stayed machine scope under `/CU`. The archived 3.8 setup did not progress past initialization on the Windows 11 validation VM; its documented `/S` and static ARP intent do not establish installability.

## Known examples

- `Softeza.ActualInstaller`
- Actual Updater Free 5.0 is a separate product built with the same `Zip6Plus` route. The parser recovers `ProductCode={FCB1CDDE-F768-4D43-B1A1-BC019502DBC5}` from the artifact's own configuration without hardcoding the builder product.

### Source references

- [Actual Installer command-line parameters](https://www.actualinstaller.com/help/command-line.html)
- [Actual Installer variables](https://www.actualinstaller.com/help/installer-variables.html)
- [Actual Installer setup parameters](https://www.actualinstaller.com/help/setup-parameters.html)
- [Actual Installer commands](https://www.actualinstaller.com/help/commands.html)
- [Actual Installer 64-bit installations](https://www.actualinstaller.com/help/64-bit-installation.html)
- [Files and folders](https://www.actualinstaller.com/help/files-and-folders.html)
- [Registry](https://www.actualinstaller.com/help/registry.html)
- [Creating update installers and Product GUID behavior](https://www.actualinstaller.com/articles/how-to-create-update-installer.html)
- [Internet Archive captures of aisetup.exe](https://web.archive.org/web/*/http://www.actualinstaller.com/download/aisetup.exe)
