# Inno Setup workflow

## When to use

Use `InstallerType: inno` when WinGet invokes an Inno Setup installer directly. If the Inno installer only wraps another installer, keep `InstallerType: inno` for the invoked EXE but model Apps & Features metadata from the payload that writes the visible ARP entry.

## Detection

Use `Get-WinGetInstallerAnalysis` for an unknown EXE. A loader-table pointer or resource ID alone does not prove that Inno metadata or payloads are readable. Read [Inno detection routes](../../internals/inno/parser-implementation.md#route-selection) for the decisive evidence.

Use `Get-InnoFormatInfo -Path $InstallerFile` for format-only diagnosis. ISX is recognizable but unsupported. `NearestOlderPendingValidation` is provisional and does not establish metadata or extraction support. For ordinary authoring, call `Get-InnoInfo` and reuse the resulting `ParserVersionInfo`.

## Static analysis

Use [Inno Setup internals](../../internals/inno/overview.md) for supported formats, script evaluation, and extraction boundaries.

1. [Select the parser and inspect the installer](analysis.md#parse-the-inno-metadata-once). Use the same result for [visible ARP ownership](analysis.md#identify-the-visible-arp-owner) and [registry associations](analysis.md#record-metadata-and-associations).
2. Select the matching [manifest shape](manifest-shapes.md).
3. Resolve architecture, scope, and silent behavior through [Scope and silent behavior](scope-and-silent.md).

## Manifest shape

Select the [direct, dual-scope, or nested-payload shape](manifest-shapes.md) established by static analysis. Project only fields supported by parser or VM evidence into the installer entry.

## WinGet defaults and overrides

Follow the [canonical defaults, switches, and return-code rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#installerswitches). WinGet uses `/VERYSILENT` for silent and `/SILENT` for silent with progress, with suppression and no-reboot arguments in both. Keep `/NORESTART` or equivalent behavior in a verified custom replacement.

For VS Code-derived installers that expose the standard run-after-install task, suppress launch through:

```yaml
InstallerSwitches:
  Custom: /mergetasks=!runcode
```

Verify the task in the current installer or an accepted current package before retaining it. Package IDs to inspect include `Microsoft.VisualStudioCode`, `Microsoft.VisualStudioCode.Insiders`, `VSCodium.VSCodium`, `VSCodium.VSCodium.Insiders`, `Anysphere.Cursor`, `Codeium.Windsurf`, `Amazon.Kiro`, `ByteDance.Trae`, `ByteDance.Trae.CN`, `ByteDance.TraeWork`, `ByteDance.TraeWork.CN`, `Alibaba.Qoder`, `Alibaba.QoderWork`, `Tencent.CodeBuddy`, `Tencent.WorkBuddy`, `Google.Antigravity`, `Google.AntigravityIDE`, `Baidu.Comate`, `Baidu.SwanIDE`, `Huawei.QuickAppIde`, `ByteDance.DouyinIDE`, `Alibaba.MiniProgramStudio`, `EclipseFoundation.TheiaIDE`, `Alibaba.Lingma`, and `Meituan.CatPaw`.

## Apps & Features

Use [visible ARP analysis](analysis.md#identify-the-visible-arp-owner) to identify the Apps & Features entry. Do not substitute metadata from a hidden or nested payload unless that payload writes the visible uninstall entry.

## Scope and architecture

Use [scope and architecture analysis](scope-and-silent.md) for compiled architecture expressions and privilege-sensitive roots. Preserve existing manifest intent and use VM validation when either value is conditional or unresolved.

## VM validation

Complete [VM validation](../../workflows/vm-validation.md) for every distinct manifest route. Check each authored scope, script-dependent startup and silent behavior, and the actual ARP owner. Use the [focused checks](analysis.md#escalate-unresolved-behavior-to-vm-validation) when static evidence is incomplete.

## Known examples

- `ScooterSoftware.BeyondCompare.5`: dual-scope Inno installer.
- `WinSCP.WinSCP`: dual-scope behavior and explicit uninstall registration.
- `Alibaba.Quark`: architecture and scope conditions.
- `Argente.Utilities`: Inno wrapper whose nested custom payload owns ARP.
