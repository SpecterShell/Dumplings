# NSIS static analysis

[Back to the NSIS workflow](workflow.md)

## Parse NSIS metadata once

Use [checkout preset loading](../../../../use-dumplings-functions/references/plugin-loading.md#load-a-checkout-preset). Select `Installer.NSIS` for both the public helpers and the `nsis` pipeline contribution. See [NSIS implementation mapping](../../internals/nsis/parser-implementation.md#implementation-mapping).

```powershell
$Info = Get-NSISInfo -Path $InstallerFile -Architecture $TargetArchitecture -Scope $TargetScope
$ProductVersion = $Info.DisplayVersion
$ProductName = $Info.DisplayName
$Publisher = $Info.Publisher
$ProductCode = $Info.ProductCode
$Info.WritesAppsAndFeaturesEntry
$Info.RegistryWrites
$Info.AppsAndFeaturesEntries
$Info.AppsAndFeaturesEntryEvidence
$Info.Diagnostics
$Info.HasLocalizedAppsAndFeaturesEntries
$Info.ExtractedFiles
$Info.ExecutedPayloads
$Info.IsPortable
$Info.PortableEvidence
$Info.IsTauri
$Info.TauriInstallerMode
$Info.RequestedExecutionLevel
$Info.TauriEvidence
$Info.Protocols
$Info.FileExtensions
$Info.ParserVersionInfo
```

`Get-NSISInfo` returns metadata from bounded simulation only; it does not produce a complete trace of installation. Pass the effective manifest architecture and scope when known. Parse once for each distinct scenario and reuse the result; do not call individual `Read-*FromNSIS` helpers. On discovery, omit `-Scope` and inspect `HasScopeRuntimeCheck` and `SupportedScopes` before requesting targeted results. Review `Diagnostics` and `UnresolvedFields` before applying metadata. See [scope and architecture](scope-and-silent.md) for why the same binary can produce several identities.

When authored switches affect the branch, pass the virtual invocation with `-CommandLine`. Use `-FileSystemComplete` only when unlisted paths are known to be absent in the target scenario. Otherwise an unknown file predicate can leave conditional effects in the result.

Treat explicit uninstall registry writes as authoritative. Use `DisplayVersion`, `DisplayName`, `Publisher`, `DefaultInstallLocation`, `UninstallString`, `QuietUninstallString`, `DisplayIcon`, `SystemComponent`, and the uninstall key represented by `ProductCode`. When `AppsAndFeaturesEntries` contains multiple identities, route through the localized ARP manifest shape and author the corresponding locale values; do not discard non-primary languages or copy every identity into the installer manifest. Do not infer a version from arbitrary strings when `DisplayVersion` is absent. Review every parser warning before continuing. Unresolved values must remain unresolved until another static source or VM evidence supplies them.

For a recognized Tauri template, use `TauriInstallerMode` to distinguish `currentUser`, `perMachine`, and `both`. Parse `both` with separate `-Scope user` and `-Scope machine` calls. A custom template may lack [Tauri marker evidence](../../internals/nsis/metadata-model.md#metadata-projection). Analyze it as ordinary NSIS; do not infer mode from the product name.

Continue to [visible ARP ownership](#identify-the-visible-arp-owner). Do not call the switch or electron-builder helpers unless the later analysis requires them.

## Identify the visible ARP owner

Some NSIS installers are only wrappers around another installer. In those cases, the outer NSIS executable may not write the visible Apps & Features entry. The nested MSI/WiX/custom EXE does.

Follow the [shared wrapper workflow](../../workflows/wrapper-installers.md#resolve-the-execution-chain). Inspect these `$Info` properties together:

- `ExtractedFiles` for embedded `.msi`, `.msp`, `.msu`, or setup `.exe` payloads.
- `ExecutedPayloads` for `Exec`, `ExecWait`, or `ShellExec` commands that launch extracted setup files.
- `WritesAppsAndFeaturesEntry` to determine whether the simulated outer NSIS path writes a visible uninstall entry. A `SystemComponent=1` write is hidden and does not count as visible ARP ownership.
- `RegistryWrites` to confirm the uninstall root, key, and values (never rely only on filenames).
- `AppsAndFeaturesEntries` and `AppsAndFeaturesEntryEvidence` to map distinct localized `DisplayName`/`Publisher` values from every compiled NSIS language table to locale manifests.

Route according to the combined evidence:

- `IsPortable` is true: follow the [portable workflow](../portable/workflow.md) and retain the parser warning. The temporary application directory is not a default install location.
- Outer NSIS writes the visible entry and no nested payload supersedes it: retain the direct-installer manifest shape and continue to [metadata and association projection](#record-metadata-and-registry-associations).
- Outer NSIS writes an entry and also launches a nested installer: inspect both entries. Model the entry that remains visible and matches the installed application. Use the canonical [VM validation workflow](../../workflows/vm-validation.md) if ownership cannot be proven statically.
- Outer NSIS does not write a visible entry and launches a nested MSI/WiX: extract or otherwise obtain that payload, call `$MsiInfo = Get-MsiInstallerInfo -Path $NestedMsi`, and use the nested MSI/WiX manifest shape only when `$MsiInfo.AppsAndFeaturesInstallerType` and `$MsiInfo.HidesMsiAppsAndFeaturesEntry` prove its visible ARP behavior.
- Outer NSIS does not write a visible entry and launches a custom EXE: route the payload to its focused installer parser. Do not label the ARP entry as MSI/WiX without MSI evidence.
- No component can be proven to write a visible entry: use the canonical [VM validation workflow](../../workflows/vm-validation.md) for ARP-delta validation.

Use `Expand-NSISInstaller` for a payload referenced by a compiled file command. Select the required entry; do not expand the complete application. Use [MSI/WiX analysis](../msi-wix/workflow.md) for the selected MSI:

```powershell
$NestedMsi = @(Expand-NSISInstaller -Path $InstallerFile -Name 'selected.msi' -CollisionAction Rename)
if ($NestedMsi.Count -ne 1) { throw 'The selected MSI was not uniquely extracted' }
$MsiInfo = Get-MsiInstallerInfo -Path $NestedMsi[0].FullName
```

The facade returns `FileInfo` objects and uses a temporary output directory when `-DestinationPath` is omitted. Use an explicit noninteractive collision policy in scripts. Omit `-Name` only for complete bounded expansion. The result contains compiled file payloads only (never generated script text or patched uninstallers). See [payload extraction](../../internals/nsis/parser-implementation.md#payload-extraction) and [verified routes](../../internals/nsis/coverage.md#fixture-parity).

For external NSISBI media, keep the EXE and required sidecars together. Pass the legacy `.nsisbin`, ordered `setupN.bin` files, or a media directory with `-ExternalDataPath` if needed. A successful parse of the embedded script does not establish that the selected external payload can be extracted. Missing or invalid segments can block extraction.

Existing manifests with `InstallerType: nullsoft` and `AppsAndFeaturesEntries.InstallerType: msi` or `wix` are useful leads, but are not evidence for a new installer version by themselves.

Known wrapper examples:

- `Blueberry.FlashbackExpress.6`: NSIS wrapper with nested WiX/MSI ARP behavior.
- `Apache.OpenOffice`: NSIS wrapper with nested MSI behavior.
- `Mozilla.*`: wrapper installers can differ from MSI packages distributed by Mozilla; model the manifest installer and verify the visible ARP entry.

## Record metadata and registry associations

Build the manifest evidence from the retained `$Info` object:

- `DisplayVersion` supplies the installed version only when explicitly written to the uninstall registry.
- `DisplayName` and `Publisher` supply visible ARP identity.
- `ProductCode` is the NSIS uninstall registry key name (unless [visible ARP analysis](#identify-the-visible-arp-owner) proved that a nested MSI owns the entry, in which case use the MSI product code).
- `DefaultInstallLocation`, `UninstallString`, `QuietUninstallString`, and `DisplayIcon` are supporting ARP evidence.
- `RegistryAssociationInfo`, `Protocols`, and `FileExtensions` contain literal protocol and extension writes recovered during the same parse. Do not call `Read-ProtocolsFromNSIS` or `Read-FileExtensionsFromNSIS` after `$Info` already exists.

An empty static association result does not rule out registration by a plug-in or first run. Follow [installed-state and association evidence](../../workflows/installed-state.md#protocol-and-file-extension-evidence).

## Build Apps & Features and installer fields

Choose the [manifest shape](manifest-shapes.md) for the proven owner and apply the [shared Apps & Features field rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries). Retain `InstallerType: nullsoft` for an NSIS wrapper, even when its visible ARP entry belongs to a nested component. Keep scope-specific `Custom` switches on their respective entries.

## Escalate unresolved behavior to VM validation

Follow [VM validation](../../workflows/vm-validation.md), with extra checks for:

- the outer NSIS and nested payload ARP ownership conflict or cannot be determined;
- electron-builder configuration contains an invalid feed and no deterministic `setFeedURL()` source can be recovered;
- the feed appears to publish an update-only installer distinct from the original installer;
- scope depends on elevation, UAC, or runtime conditions;
- silent mode may show UI, abort, require a license action, or ignore `/S`;
- application architecture cannot be determined from payload evidence;
- protocols or file extensions may be registered only on first run;
- parser warnings identify unsupported or conditional control flow.

Before finishing, verify that every decision can be traced to `$Info`, `$SwitchInfo`, `$ElectronBuilderInfo`, feed and hash evidence, a nested parser result, or recorded VM evidence. Do not infer missing metadata from filenames or arbitrary strings.
