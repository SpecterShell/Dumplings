# Setup Factory workflow

## When to use

Use `InstallerType: exe # Setup Factory` for an Indigo Rose Setup Factory single-file installer. Setup Factory 3.1 multi-file media is a historical static-analysis route only and does not make the 16-bit launcher suitable for a current WinGet entry.

## Detection

Use `Get-WinGetInstallerAnalysis` for an unknown EXE. The later registry probe validates the outer catalog only and does not verify every project table or payload. Version 3.1 also validates the companion project's structure and accepts `IRDATA.IRD` without a launcher when supplied directly. See [detection routes](../../internals/setup-factory/parser-implementation.md#detection-route) and [binary structure](../../internals/setup-factory/binary-format.md#binary-structure). A marker or PE version resource alone is insufficient.

## Static analysis

### Static parsing

Use [checkout preset loading](../../../../use-dumplings-functions/references/plugin-loading.md#load-a-checkout-preset). Select `Installer.SetupFactory` for both the helpers and the `setup-factory` pipeline contribution. See [implementation mapping](../../internals/setup-factory/parser-implementation.md#implementation-mapping).

### 1. Parse the installer once

```powershell
$Info = Get-SetupFactoryInfo -Path C:\Path\To\Setup.exe # SETUP.EXE or IRDATA.IRD for version 3.1
$Info | Select-Object DisplayName, DisplayVersion, Publisher, ProductCode, Scope, DefaultInstallLocation, WritesAppsAndFeaturesEntry, SupportsSilentInstallation, StartsInSilentMode, InstallerSwitches, InstallModes, ParserVersionInfo, Diagnostics, UnresolvedFields
```

Reuse `$Info` for subsequent fields. The public `Test-SetupFactory` calls the same metadata parser and returns false on failure, so it does not distinguish malformed recognized media from a family mismatch. Do not call it immediately before `Get-SetupFactoryInfo`.

### 2. Route by structural profile

Inspect `$Info.ParserVersionInfo` and `EmbeddedRuntimeInfo`. `ProfileId` describes the physical route, while `BuilderVersionSource` identifies the evidence for a release value. Neither is the installed application's version. The `setup-factory-8-plus` descriptor is documented for 8.x-10.x, with fixtures through 10.2.0.0. See [structural routes](../../internals/setup-factory/overview.md#current-structural-routes) and [covered fixtures and gaps](../../internals/setup-factory/parser-implementation.md#coverage).

### 3. Review product metadata

Use resolved `DisplayName`, `DisplayVersion`, `Publisher`, and `DefaultInstallLocation` from `$Info`. SF3.1 has a product name and destination but no separate application version or publisher in the verified record. SF4 global objects do not supply the later version, publisher, or destination fields. Do not fill those fields from the outer PE version. Review `ProductMetadata`, `UnresolvedFields`, and [field-scoped diagnostics](../../internals/setup-factory/parser-implementation.md#diagnostics).

Unknown conditions in `LegacyActionCatalog` and incomplete action tables can leave custom registry or installability evidence unresolved without invalidating independently proven built-in values.

### 4. Establish ARP ownership

Inspect `RegistryArpEntries`, `WritesAppsAndFeaturesEntry`, `ProductCode`, and `AppsAndFeaturesEntries` together. Use `UninstallConfiguration` for the built-in legacy key and check for a proven visible custom uninstall write. If several visible entries remain, do not invent a single primary key. See [generation-specific ARP rules](../../internals/setup-factory/metadata-model.md#uninstaller-and-arp).

### 5. Inspect associations, prerequisites, and payload records

```powershell
$Info.RegistryAssociationInfo
$Info.Protocols
$Info.FileExtensions
$Info.LegacyActionCatalog | Select-Object IsPresent, IsComplete, Error, UnresolvedCount
$Info.LegacyActionCatalog.Entries | Select-Object Offset, Phase, Action, ActionId, ActionName, Category, ProjectionStatus, ConditionState, Details
$Info.ActionEffects
$Info.ExecutionActions | Select-Object Phase, ActionName, Target, Arguments, WorkingDirectory, ConditionState, Conditions, Details
$Info.FileSystemActions | Select-Object Phase, ActionName, Source, Destination, ConfirmWithUser, SuppressErrors, ConditionState, Conditions
$Info.IniActions | Select-Object Phase, ActionName, FileName, Section, Key, Value, ExistingValueActionName, ConditionState, Conditions
$Info.VariableReads | Select-Object VariableName, Root, Key, ValueName, UseKeyExistence, DefaultValue
$Info.VariableAssignments | Select-Object Phase, ConditionState, Details
$Info.ContainerEntries | Select-Object Name, Kind, PackedSize, Crc32
$Info.DependencyPayloads | Select-Object Name, SourcePath, Label, PackedSize, ExpandedSize
$Info.PayloadCatalog | Select-Object Name, DestinationPath, Condition, InstallType, Packages, Policy, IsEmbedded, PackedSize, ExpandedSize, Crc32
$Info.FilePolicySummary
$Info.InstalledFileCatalog | Select-Object IsComplete, CanExtract, CanExtractPartial, ExtractableEntryCount, UnavailableEntryCount, DestinationPolicyLength, HasAppUserModelID

$InstalledPaths = @(Expand-SetupFactoryInstaller -Path $InstallerFile -DestinationPath $Scratch -Name '*.exe' -CollisionAction Rename)
$BootstrapPaths = @(Expand-SetupFactoryInstaller -Path $InstallerFile -DestinationPath $RawScratch -Name 'irsetup.*' -RawEntries -CollisionAction Rename)
# Version 3.1 accepts SETUP.EXE or IRDATA.IRD and resolves payloads from the same directory.
Expand-SetupFactoryInstaller -Path C:\Path\To\SF31\SETUP.EXE -DestinationPath C:\Temp\SetupFactory31 -Name '*.EXE' -CollisionAction Rename
Expand-SetupFactoryInstaller -Path C:\Path\To\SF31\IRDATA.IRD -DestinationPath C:\Temp\SetupFactory31Raw -Name 'IR*.EXE' -RawEntries -CollisionAction Rename
```

`Expand-SetupFactoryInstaller` returns full path strings from the facade. It extracts installed files by default. `-RawEntries` selects bootstrap records and any validated separately framed prerequisites on later media. For installed files, omit `-Name` only when complete expansion is needed and `CanExpand` is true. Inspect `CanExpandPartial` together with `Diagnostics`: SF3.1 can lack companion streams, while `SetupFactory.Payload.Truncated` on later media makes any intact prefix forensic evidence only. Do not author an incomplete artifact. See [extraction safety](../../internals/setup-factory/parser-implementation.md#extraction-safety).

`DependencyPayloads` identifies prerequisite executables physically stored before the application payload. Treat them as installability evidence and do not turn them into automatic WinGet dependencies: inspect the prerequisite identity and compiled conditions, then confirm whether silent installation launches, skips, or refuses them. A catalog-only installed record has no safe physical offset and must not be used as extracted-file evidence.

Review `FilePolicySummary` for overwrite prompts, conditional files, self-registration, and deferred replacements. `PayloadCatalog` is not an unconditional list of installed files. See [installed-file policies](../../internals/setup-factory/metadata-model.md#installed-file-tables) and [association evidence](../../workflows/installed-state.md#protocol-and-file-extension-evidence).

### 6. Determine scope and architecture

Use the [scope and architecture guidance](#scope-and-architecture) for the result and selected payloads.

### 7. Determine switches and installability

Inspect `SupportsSilentInstallation`, `StartsInSilentMode`, and `SilentInstallationEvidence` before applying [the manifest switches](#winget-defaults-and-overrides). Version 6 can accept `/S` but a startup action can override `%SilentMode%`. Later layouts have a separate project gate. A null silent support result means unresolved (never treat it as true or false). See [silent capability and project gates](../../internals/setup-factory/metadata-model.md#silent-installation-capability-and-project-record).

### 8. Compose the manifest

Use the [manifest shape](#manifest-shape) and the [shared Apps & Features rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries). Keep proven scope and dependencies on updates unless new evidence supports a change.

## Manifest shape

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # Setup Factory
  InstallerUrl: https://example.com/Product-1.2.3-x64.exe
  InstallerSha256: <SHA256>
  ProductCode: <ProductCode>
```

## WinGet defaults and overrides

WinGet supplies no Setup Factory defaults for `exe`. When static evidence and the VM run confirm `/S`, use `InstallModes: [interactive, silent]` and put `/S` in both `Silent` and `SilentWithProgress` switch fields. The duplicate switch does not establish a separate progress mode. Setup Factory 3.1, 4, and 5 are interactive-only. A false result for a modern project also rules out the standard `/S` route. An unresolved or disabled silent route is not submission-ready. Apply the [shared switch and mode rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installmodes).

## Apps & Features

<a id="apps-and-features"></a>

Use the proven visible ARP owner. When no outer entry is proven, review nested actions through the [wrapper workflow](../../workflows/wrapper-installers.md#resolve-the-execution-chain) and confirm [visible and hidden ARP](../../workflows/installed-state.md#arp-collection) in the VM. SF3.1 predates Windows Apps & Features. Its uninstall runtime `IRUNIN31.EXE` and program group do not supply a modern ProductCode.

## Scope and architecture

Use the visible uninstall hive before an inferred scope from the destination. Mixed visible hives do not prove one scope. Determine architecture from the installed application binaries (ignore the 32-bit launcher or WOW64 registry view).

## VM validation

### Validation notes

Complete [VM validation](../../workflows/vm-validation.md) for every distinct manifest route. Check visible and hidden ARP, installed paths and architecture, first-run associations, silent exit code, and reboot behavior. When legacy conditions, `%SilentMode%` assignments, external DLLs, prerequisites, or Lua can affect authored fields, verify those effects on the relevant route.

## Known examples

- `BicomSystems.OutCALL`
- `BicomSystems.gloCOM`
- `BicomSystems.Communicator`
- `Locklizard.SafeguardPDFViewer`
- `Locklizard.SafeguardPDFWriter`
- Historical Indigo Rose Setup Factory 3.1 builder media, used as a structural regression only (never a current WinGet package)

### Source references

See the [Setup Factory internals sources](../../internals/setup-factory/overview.md#source-references) and [fixture evidence](../../internals/setup-factory/parser-implementation.md#coverage).

Historical media links: [3.1](https://web.archive.org/web/*/http://www.indigorose.com/files/suf310.zip), [5.0](https://web.archive.org/web/*/http://www.indigorose.com/files/suf50.exe), and [6.0](https://web.archive.org/web/*/http://www.indigorose.com/files/suf60ev.exe). They are research references only and are not current installer sources.
