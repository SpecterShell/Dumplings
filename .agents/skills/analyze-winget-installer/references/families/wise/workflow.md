# Wise workflow

## When to use

Use this workflow for WiseScript installs and Wise for Windows Installer wrappers. WinGet invokes the outer file as `InstallerType: exe`. The route and installed-state evidence determine which component to use for metadata and switches.

## Detection

```powershell
if (Test-WiseInstaller -Path $InstallerFile) {
  $Info = Get-WiseInfo -Path $InstallerFile
}
```

`Test-WiseInstaller` checks a validated direct MSI record or WiseScript overlay, including an overlay found through a nested PE. It does not parse MSI tables or guarantee that the script model or a nested MSI is available. The Wise 5 and 6 NE fixtures pass structural detection while their script state remains unresolved. See the [detection order](../../internals/wise/parser-implementation.md#detection-order).

<a id="binary-structure"></a>
<a id="step-1-parse-once"></a>

## Static analysis

Use one `Get-WiseInfo` result. See [Wise internals](../../internals/wise/overview.md) for the binary routes and state model.

```powershell
$Info = Get-WiseInfo -Path $InstallerFile

$Info.ContainerRoute
$Info.FormatProfile
$Info.WiseVariant
$Info.BuilderVersion
$Info.ProductCode
$Info.UpgradeCode
$Info.Scope
$Info.InstallModes
$Info.InstallerSwitches
$Info.AppsAndFeaturesEntries
$Info.Diagnostics
$Info.UnresolvedFields
```

<a id="step-5-inspect-files-and-system-effects"></a>

### Inspect files and system effects

```powershell
$Info.PayloadCatalog
$Info.RegistryWrites
$Info.ExecutedPrograms
$Info.OperationCounts
$Info.Protocols
$Info.FileExtensions
```

Treat `PayloadCatalog` and the operation tables as compiled evidence. Conditional records, runtime paths, and external DLL effects still need review. `Expand-WiseInstaller` exports only the selected MSI, returning a `FileInfo` or no result when the output collision is skipped. `DestinationPath` names a file (never a directory). The parser attempts to remove its internal scratch tree, but leaves the exported MSI, including a temporary-named output chosen when no destination is supplied.

```powershell
[IO.FileInfo]$Msi = Expand-WiseInstaller -Path $InstallerFile -DestinationPath (Join-Path $Scratch 'embedded.msi') -CollisionAction Rename
```

Use [bounded MSI reads](../../workflows/partial-reads.md) only for a direct uncompressed `.WISE` record. `Get-WisePartialMsiInfo` cannot provide a direct range for a compressed WiseScript payload. A supported range can still produce incomplete MSI metadata; see the [partial reader contract](../../internals/wise/parser-implementation.md#detection-versus-full-parsing).

<a id="step-2-follow-the-route"></a>

## Manifest shape

### Direct Wise MSI wrapper

Use the validated MSI's identity and the wrapper's verified switch handling. The outer entry stays `exe`:

```yaml
InstallerType: exe
InstallModes:
- interactive
- silent
- silentWithProgress
InstallerSwitches:
  Silent: /quiet /norestart
  SilentWithProgress: /passive /norestart
  InstallLocation: INSTALLDIR="<INSTALLPATH>"
  Log: /log "<LOGPATH>"
ProductCode: <NestedMsiProductCode>
AppsAndFeaturesEntries:
- InstallerType: msi
  UpgradeCode: <NestedMsiUpgradeCode>
```

Replace `INSTALLDIR` with the returned `InstallLocationProperty`, or omit the switch if no property is known.

### WiseScript MSI prerequisite wrapper

The parser uses nested MSI identity but returns only `interactive` and no switches for this route. The following shape uses the elevation evidence found on the NavigatorPlus examples. Do not assume that every nested route has the same elevation request.

```yaml
InstallerType: exe
InstallModes:
- interactive
ElevationRequirement: elevationRequired
ProductCode: <NestedMsiProductCode>
AppsAndFeaturesEntries:
- InstallerType: msi
  UpgradeCode: <NestedMsiUpgradeCode>
```

### Pure WiseScript

Use this shape only after confirming `/S` for the artifact:

```yaml
InstallerType: exe
InstallModes:
- interactive
- silent
InstallerSwitches:
  Silent: /S
  SilentWithProgress: /S
```

### Historical NE WiseScript

Do not copy the silent template or invent ARP metadata for a partial state model. The Wise 7.01 fixture has a decoded catalog; the Wise 5 and 6 fixtures do not. Preserve existing evidence and validate the specific media.

<a id="step-6-apply-winget-suggestions-conservatively"></a>

## WinGet defaults and overrides

Generic EXE has no Wise switch defaults. Direct MSI wrappers can suggest `/quiet /norestart`, `/passive /norestart`, and MSI-style log syntax. Do not reuse those switches for a prerequisite wrapper without [verified forwarding](../../workflows/wrapper-installers.md#resolve-the-execution-chain). WiseScript without selected MSI metadata can suggest `/S` in both silent slots even when the script model is unresolved. It does not report a distinct progress mode.

```powershell
$Analysis = Get-WinGetInstallerAnalysis -Path $InstallerFile
$WiseResult = $Analysis.ParserResults | Where-Object { $_.Name -eq 'Wise' -and $_.Success } | Select-Object -First 1
$WiseResult.Result.SuggestedManifestFields
```

<a id="step-3-establish-arp-ownership"></a>

## Apps & Features

For MSI-owned registration, use the validated ProductCode and UpgradeCode and preserve the `msi` ARP type where it differs from the outer `exe`. Apply the [WinGet matching model](../../workflows/installed-state.md#winget-matching-model) to redundant fields. For pure WiseScript, `AppsAndFeaturesEvidence` contains candidates that may not produce visible entries. Even a single row with `Wise.Metadata.ScriptArpConditionsRequireValidation` needs installed-state confirmation. Do not use a Run key, resume token, log path, generated uninstaller filename, or launcher identity as ProductCode.

<a id="step-4-resolve-scope-and-architecture"></a>

## Scope and architecture

For the WiseScript prerequisite route, treat WSE `Requested Execution Level=requireAdministrator` as evidence about the wrapper. It does not settle the selected MSI's scope. Use the selected MSI template for its architecture and follow the [wrapper scope and architecture checks](../../workflows/wrapper-installers.md#resolve-the-execution-chain).

<a id="step-7-validate-dynamically-when-required"></a>

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct installer route before submission. For Wise, verify whether the wrapper forwards `/S`, MSI UI and log switches, or properties. Check whether the outer process propagates nested failure, and inspect conditional WiseScript records or external DLL effects that could change the installed state.

## Known examples

- `TexasInstruments.TIConnect` uses `WiseSection/Msi`. The nested Wise-authored MSI supplies ProductCode, UpgradeCode, machine scope, `INSTALLDIR`, and the visible MSI ARP entry.
- [`FrancotypPostalia.NavigatorPlus` 1.42 x86 and x64](https://www.fpmailing.co.uk/support/navigatorplus-support) use an outer resource launcher, a Wise 9.02 WiseScript prerequisite package, and distinct nested MSI payloads. The parser projects interactive-only behavior and administrator elevation from the supplied packages.
