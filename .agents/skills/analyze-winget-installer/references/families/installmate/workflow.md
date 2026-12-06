# InstallMate workflow

## When to use

Use `InstallerType: exe` for a structurally confirmed Tarma InstallMate package. Product strings such as `InstallMate`, `Tarma Installer`, or `Tarma Software` are routing hints only and do not suffice as detection evidence.

## Detection

Start with `Get-InstallMateInfo` for authoritative fields. `Test-InstallMate` can accept a lone bounded TIZ header without decoding its database. With multiple candidates it probes for a unique package record. A positive test does not rule out `InstallMate.Database.DecodeFailed`; review `DatabaseInfo`, `CanExpand`, and diagnostics. See the [InstallMate detection invariants](../../internals/installmate/overview.md#detection-invariants).

<a id="static-parsing"></a>

## Static analysis

<a id="1-parse-the-installer-once"></a>

### Parse the installer once

Select `Installer.InstallMate`, then call `Get-InstallMateInfo` once and reuse the result:

```powershell
# Select Installer.InstallMate in the plugin preset before running this example.
$Info = Get-InstallMateInfo -Path $InstallerPath
$Info | Select-Object DisplayName, DisplayVersion, Publisher, ProductCode, ProductCodeEvidence, PackageCode, PackageDownloadUrl, Scope, DefaultScope, SupportedScopes, SupportsDualScope, InstallLevel, InstallLevelName, DefaultInstallLocation, InstallerSwitches, InstallModes, AppsAndFeaturesEntries, CanExpand, Diagnostics
$Info.ArchiveInfo
$Info.DatabaseInfo
$Info | Select-Object Components, Folders, RegistryWrites, EnvironmentChanges, Shortcuts, ExecutionActions, Prerequisites, Services
```

`ArchiveInfo.FormatVersion` preserves the two physical TIZ version words. `ArchiveInfo.BuilderFormatVersion` exposes their observed release order. Neither value establishes the application version. Use decoded package identity first, named PE metadata as a fallback, and installed-state evidence where they disagree.

<a id="4-expand-only-when-needed"></a>

### Expand only when needed

Omitting `-Name` expands all cataloged files. Supply a wildcard for selective extraction and use `Rename` for non-interactive internal calls:

```powershell
if ($Info.CanExpand) {
  [IO.FileInfo[]]$Files = Expand-InstallMateInstaller -Path $InstallerPath -DestinationPath $DestinationPath -CollisionAction Rename
  [IO.FileInfo[]]$MsiFiles = Expand-InstallMateInstaller -Path $InstallerPath -DestinationPath $DestinationPath -Name '*.msi' -CollisionAction Rename
}
```

Expansion returns the written `FileInfo` objects. `CanExpand` means the database and file-record route are understood; it does not mean every payload segment has passed validation. Selective extraction drains preceding segments and can leave earlier files or a partial copy on error. Files whose folder is unresolved use `Payload/<record-key>/<leaf-name>` as an extraction identity (never as an installed path). See [extraction bounds](../../internals/installmate/overview.md#bounds-and-malformed-input).

<a id="5-review-diagnostics-and-system-effects"></a>

### Review diagnostics and system effects

Inspect `Diagnostics`, `UnresolvedFields`, and the relevant operation tables. Only complete, unconditional registry writes with resolved component references feed authoritative ARP or association evidence. Prerequisite `RequiresAdministrator` is a compiled option only and does not settle manifest elevation: validate whether the handler runs and how elevation behaves. Use the [current record reference](../../internals/installmate/overview.md#current-system-effect-records) for the environment, service, prerequisite, and shortcut fields. A reported `PackageDownloadUrl` is source evidence; follow the [wrapper workflow](../../workflows/wrapper-installers.md) when the package is not embedded.

## Manifest shape

For an artifact that accepts the documented modes, switches, and return-code mapping:

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # InstallMate
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: /q2 /b0
    SilentWithProgress: /q1 /b0
    InstallLocation: '"INSTALLDIR=<INSTALLPATH>"'
    Log: /log:"<LOGPATH>"
  ExpectedReturnCodes:
  - InstallerReturnCode: 5
    ReturnResponse: cancelledByUser
  - InstallerReturnCode: 9
    ReturnResponse: invalidParameter
  - InstallerReturnCode: 11
    ReturnResponse: systemNotSupported
  - InstallerReturnCode: 12
    ReturnResponse: rebootRequiredToFinish
  - InstallerReturnCode: 13
    ReturnResponse: packageInUse
  - InstallerReturnCode: 14
    ReturnResponse: alreadyInstalled
  - InstallerReturnCode: 16
    ReturnResponse: diskFull
  - InstallerReturnCode: 20
    ReturnResponse: installInProgress
  ProductCode: <ProductCode>
```

## WinGet defaults and overrides

<a id="6-apply-winget-projection"></a>

### Apply WinGet projection

Generic EXE has no InstallMate switch, mode, or return-code defaults. Use the artifact's `Get-WinGetInstallerAnalysis` suggestions as review input and keep only fields supported by the generation and package behavior. The table above is advisory until verified for the exact artifact.

## Apps & Features

<a id="2-establish-product-and-arp-identity"></a>

### Establish product and ARP identity

Prefer a resolved legacy `Setup.ini` key or typed `tin` uninstall identity to the named PE `StringFileInfo.ProductCode` fallback. Neither a PE field nor an arbitrary payload GUID proves a visible entry. Review complete literal registry overrides and leave conditional or incomplete entries unresolved. Use the [installed-state matching model](../../workflows/installed-state.md#winget-matching-model) to decide which overrides the manifest needs.

For `Tarma.PublishOrPerish` 8.19.5300.9483, isolated VM evidence found a machine-wide EXE ARP entry keyed `{D7808C1C-93A9-4369-8385-A789888ED9D7}`, with no `WindowsInstaller` value.

## Scope and architecture

<a id="3-interpret-scope-conservatively"></a>

### Interpret scope conservatively

Prefer the compiled uninstall hive or mapped install level. Without a mapped level, the parser falls back to the PE execution level; its scope suggestion from `requireAdministrator`, `asInvoker`, or `highestAvailable` is weaker than installed-state evidence. Levels 2 and 3 allow elevation-dependent fallback; neither proves a scope selector. Do not duplicate entries unless each selectable route and its visible ARP identity are validated. See [scope and ARP evidence](../../internals/installmate/overview.md#scope-and-arp-evidence).

For Loader + Download media, apply the [wrapper architecture checks](../../workflows/wrapper-installers.md#resolve-the-execution-chain) to the selected package (ignore the loader).

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For InstallMate, verify the `/q1`, `/q2`, `/b0`, `INSTALLDIR`, and log syntax retained in the manifest. For install level 3, test silent behavior when all-users installation is unavailable because silent mode cannot answer the interactive current-user fallback.

## Known examples

- `Tarma.PublishOrPerish`
- `WaveMetrics.IgorPro`

### Validation notes

See [representative fixtures](../../internals/installmate/overview.md#representative-fixtures) and [remaining gaps](../../internals/installmate/overview.md#remaining-gaps) for the tested record layouts and unmapped revisions.

### Source references

- [InstallMate setup command line](https://tarma.com/support/im9/setup/cmdline.htm)
- [InstallMate advanced build settings](https://tarma.com/support/im9/using/dialogs/build-advanced.htm)
- [InstallMate packaging](https://tarma.com/support/im11/using/packaging.htm)
- InstallMate 11 shipped help and builder data files
- [Tarma InstallMate](https://tarma.com/)
