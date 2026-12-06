# Inno static analysis

[Back to the Inno workflow](workflow.md)

## Parse the Inno metadata once

Use [checkout preset loading](../../../../use-dumplings-functions/references/plugin-loading.md#load-a-checkout-preset). Select `Installer.Inno` for both the helpers and the `inno` pipeline contribution. See [Inno implementation mapping](../../internals/inno/parser-implementation.md#implementation-mapping).

```powershell
$Info = Get-InnoInfo -Path $InstallerFile
$Info.DisplayVersion
$Info.DisplayName
$Info.Publisher
$Info.ProductCode
$Info.DefaultInstallLocation
$Info.DefaultScope
$Info.SupportedScopes
$Info.SupportsDualScope
$Info.WritesAppsAndFeaturesEntry
$Info.SupportedArchitectures
$Info.UnsupportedArchitectures
$Info.ArchitectureRequirementEvidence
$Info.ConditionalArchitectureRequirementEvidence
$Info.EncryptionUse
$Info.CompressMethod
$Info.EditionId
$Info.CharacterMode
$Info.RegistryWrites
$Info.FileExtensions
$Info.Protocols
$Info.MetadataRecordCounts
$Info.PascalScriptInfo
$Info.ParserVersionInfo
$Info.Diagnostics
```

`Get-InnoInfo` also returns `AppName`, `AppVerName`, `AppVersion`, `AppId`, `ResolvedAppId`, `UninstallRegKeyBaseName`, `UninstallDisplayName`, raw directive values, unresolved constants/fields, privilege directives, architecture expressions or packed architecture sets, encryption evidence, loader signature, and `ParserVersionInfo`. Reuse these properties throughout the analysis.

Architecture evidence also covers required x64-only path constants and proven startup Pascal Script calls using a 64-bit registry view. For example, CHERRY Utility 3.12 reaches `RegDeleteValue(HKLM64, ...)` through `InitializeWizard` without an x86 guard; the parser excludes x86 even though the loader and `ArchitecturesAllowed` allow it. `RegistryArchitectureRequirement` records the callback, helper, bytecode offset, API, and numeric root. Guarded, unreachable, or unresolved paths do not exclude x86; check `ConditionalArchitectureRequirementEvidence` and validate the affected path in the VM. Pass the authored installer entry's `-Architecture` during analysis; an x64 entry retains this evidence without the redundant architecture notice. These constraints describe Windows compatibility only and do not reflect the payload's CPU architecture.

The pre-install check includes `PrepareToInstall`. Caramba Switcher **Pro** 2026.09.26.2 queries the classic application's 32-bit uninstall key, then queries `HKLM64` if that lookup fails. The latter call raises an exception on x86, including a fresh installation with no classic key. Its success depends on existing registry state, so the parser reports `Inno.Architecture.Conditional64BitRegistry` and retains x86 pending VM validation without declaring every x86 path unsupported. This sample is the Pro edition from [winget-pkgs PR #441630](https://github.com/microsoft/winget-pkgs/pull/441630) (distinct from the free edition). The warning is suppressed for authored x64 entries and when other evidence has already excluded x86.

`PascalScriptInfo` can contain a bounded `[Code]` header or detailed script evidence. Review that object and `Diagnostics` before treating absent detail as absence of code.

Request detailed script evidence in the same top-level parse when header fields contain `{code:...}` constants or script behavior affects scope, silent installation, registry writes, process launches, restart behavior, or downloads:

```powershell
$Info = Get-InnoInfo -Path $InstallerFile -IncludePascalScriptAnalysis
$Info.PascalScriptInfo.StaticReturnValues
$Info.ResolvedPascalCodeConstants
```

Use `Get-InnoPascalScriptInfo -Path $InstallerFile -IncludeDisassembly` for a script-only request, or add `-IncludeDisassembly` to `Get-InnoInfo` when disassembly and metadata are both needed. `MaximumDisassemblyCharacters` bounds either result. `StaticReturnValues` can include functions with branches when bounded analysis proves the same constant on all terminal paths. See the [evaluator's limits](../../internals/inno/parser-implementation.md#runtime-projection).

The disassembly is static evidence only (no decompiled Pascal source or emulator output). Treat unresolved registry writes, process launches, privilege checks, indirect calls, and external DLL effects as VM-validation inputs.

Reuse `$Info`; do not call convenience readers for the same artifact. They invoke `Get-InnoInfo` again.

## Identify the visible ARP owner

Follow the [shared wrapper workflow](../../workflows/wrapper-installers.md#resolve-the-execution-chain). Read `$Info.WritesAppsAndFeaturesEntry` alongside `CreateUninstallRegKey`, `Uninstallable`, and the registry evidence:

- true and metadata matches the product: the outer Inno setup should write its own visible entry; continue with the first or dual-scope shape.
- false: the built-in entry is not written. Check explicit registry writes and nested payloads before concluding that the installer has no visible entry.
- `$null`: the built-in entry is unresolved. Do not infer a ProductCode from `AppId` or the directive defaults. Validate the affected path before replacing verified manifest metadata.

Use file extraction only on this branch or when architecture evidence requires it:

```powershell
$OutputDirectory = Join-Path $env:TEMP ('InnoExtract-' + [guid]::NewGuid())
$NestedFiles = @(Expand-InnoInstaller -Path $InstallerFile -DestinationPath $OutputDirectory -Name 'nested.msi' -CollisionAction Rename)
```

Pass a scratch `-DestinationPath`, since the helper otherwise writes next to the installer. It returns `FileInfo` objects. Select only the required entry with `-Name` and choose a noninteractive collision policy for scripts. For external media, keep the slices beside the installer or supply local files or directories with `-DiskSourcePath`. Metadata can be readable when file extraction is blocked by encryption or missing slices. The parser does not decrypt either header or payload data. See [extraction limits](../../internals/inno/parser-implementation.md#extraction-and-passwords) and [fixture coverage](../../internals/inno/parser-implementation.md#regression-evidence), including verified embedded solid Zstandard extraction.

Inspect embedded `.msi`, `.msp`, `.msu`, setup `.exe`, and `[Run]`-target payloads. Route nested MSI/WiX files through `Get-MsiInstallerInfo`; route custom EXEs through their focused parser. Do not infer ownership merely because a setup-like file is embedded.

Known wrapper example: `Argente.*` uses an Inno wrapper around a custom installer and does not write the outer Inno ARP entry. Use the shared Argente task/package pattern and validate the nested component's visible ARP behavior.

## Record metadata and associations

Use `$Info.DisplayVersion`, `DisplayName`, `Publisher`, `DefaultInstallLocation`, and `ProductCode` as structured evidence. The built-in uninstall key is a derived value (never raw `AppId`); see [ARP projection](../../internals/inno/parser-implementation.md#runtime-projection). Check `UnresolvedFields` and `UnresolvedConstants` before writing an install location or ProductCode. For readable headers, `EncryptionUse: Files` means payload extraction is unsupported even though metadata is available.

`RegistryWrites` contains the bounded literal records from the compiled `[Registry]` table. `FileExtensions` and `Protocols` project deterministic registrations below `HKCR` or `Software\Classes`. They exclude unresolved `{code:...}` paths. Check `MetadataTablesResolved` and `MetadataRecordCounts` before treating an empty collection as evidence that the table was empty.

Conditional registry rows are evidence only and do not prove that the writes execute. Pascal Script, external DLLs, and first run can add associations. Follow [installed-state and association evidence](../../workflows/installed-state.md#protocol-and-file-extension-evidence) for unresolved results.

## Build manifest fields

Choose a [manifest shape](manifest-shapes.md) and apply the [shared Apps & Features field rules](../../../../author-winget-manifest/references/manifest/apps-and-features.md#appsandfeaturesentries). Retain `InstallerType: inno` for the invoked wrapper, and keep scope-specific `Custom` values on their respective entries.

## Escalate unresolved behavior to VM validation

Follow [VM validation](../../workflows/vm-validation.md), with extra checks when:

- outer and nested ARP ownership cannot be proven;
- `ProductCode` is unresolved because `AppId` contains runtime constants or custom ARP behavior;
- a future or malformed header leaves privilege or architecture evidence unresolved;
- payload files are encrypted and required metadata is not available from the header;
- scope changes according to elevation/UAC without command-line overrides;
- custom code may reject or alter silent installation;
- extracted payload architecture conflicts with header expressions;
- protocols or file extensions are conditional, unresolved, or may be registered only by custom code or first run.

Before finishing, trace every decision to `$Info`, extracted payload evidence, a nested parser result, or recorded VM evidence.
